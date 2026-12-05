#!/bin/sh

mkdir -p /root/.ssh
chmod 700 /root/.ssh

SSH_KEYGEN=/usr/libexec/ssh-keygen-openssh
[ -x "$SSH_KEYGEN" ] || SSH_KEYGEN=/usr/bin/ssh-keygen

if [ ! -f /root/.ssh/id_ed25519 ] || [ "$(head -n 1 /root/.ssh/id_ed25519 2>/dev/null)" != "-----BEGIN OPENSSH PRIVATE KEY-----" ]; then
	rm -f /root/.ssh/id_ed25519 /root/.ssh/id_ed25519.pub
	"$SSH_KEYGEN" -t ed25519 -N "" -C "root@Mikrotik-hAPac3-EF1F" -f /root/.ssh/id_ed25519 || exit 1
fi
chmod 600 /root/.ssh/id_ed25519
chmod 644 /root/.ssh/id_ed25519.pub

touch /etc/config/wan2-ssh

uci -q batch << 'EOF'
set wan2-ssh.main=tunnel
set wan2-ssh.main.enabled='1'
set wan2-ssh.main.interface='wan2'
set wan2-ssh.main.server=''
set wan2-ssh.main.port='22'
set wan2-ssh.main.user='root'
set wan2-ssh.main.identity_file='/root/.ssh/id_ed25519'
set wan2-ssh.main.remote_bind_addr='127.0.0.1'
set wan2-ssh.main.remote_port='2211'
set wan2-ssh.main.local_host='127.0.0.1'
set wan2-ssh.main.local_port='22'
set wan2-ssh.main.server_alive_interval='15'
set wan2-ssh.main.server_alive_count_max='3'
set wan2-ssh.main.connect_timeout='10'
set wan2-ssh.main.retry_delay='10'
set wan2-ssh.main.startup_delay='3'
EOF

uci commit wan2-ssh || exit 1

mkdir -p /usr/sbin
cat << 'EOF' > /usr/sbin/wan2-ssh.sh
#!/bin/sh

. /lib/functions.sh

CONF="wan2-ssh"
STOP_REQUESTED=0
SSH_PID=""
SLEEP_PID=""

on_stop() {
	STOP_REQUESTED=1
	if [ -n "$SSH_PID" ]; then
		kill "$SSH_PID" 2>/dev/null
	fi
	if [ -n "$SLEEP_PID" ]; then
		kill "$SLEEP_PID" 2>/dev/null
	fi
}

trap 'on_stop' INT TERM

config_load "$CONF"
config_get IFACE main interface "wan2"
config_get SERVER main server ""
config_get PORT main port "22"
config_get USER main user "root"
config_get IDENTITY_FILE main identity_file "/root/.ssh/id_ed25519"
config_get REMOTE_BIND_ADDR main remote_bind_addr "127.0.0.1"
config_get REMOTE_PORT main remote_port "2211"
config_get LOCAL_HOST main local_host "127.0.0.1"
config_get LOCAL_PORT main local_port "22"
config_get SERVER_ALIVE_INTERVAL main server_alive_interval "15"
config_get SERVER_ALIVE_COUNT_MAX main server_alive_count_max "3"
config_get CONNECT_TIMEOUT main connect_timeout "10"
config_get RETRY_DELAY main retry_delay "10"
config_get STARTUP_DELAY main startup_delay "3"

interruptible_sleep() {
	local secs="$1"
	[ "$STOP_REQUESTED" -eq 0 ] || return 0
	[ "${secs:-0}" -gt 0 ] 2>/dev/null || return 0
	sleep "$secs" &
	SLEEP_PID=$!
	wait "$SLEEP_PID" 2>/dev/null
	if [ "$STOP_REQUESTED" -ne 0 ]; then
		kill "$SLEEP_PID" 2>/dev/null
		wait "$SLEEP_PID" 2>/dev/null
	fi
	SLEEP_PID=""
}

resolve_server() {
	local addr=""
	if [ -n "$SERVER" ]; then
		echo "$SERVER"
		return 0
	fi
	if [ -f /etc/xray/config.json ]; then
		addr=$(jsonfilter -i /etc/xray/config.json -e '@.outbounds[@.protocol="vless"].settings.vnext[0].address' 2>/dev/null)
		if [ -z "$addr" ]; then
			addr=$(jsonfilter -i /etc/xray/config.json -e '@.outbounds[0].settings.vnext[0].address' 2>/dev/null)
		fi
		[ "$addr" = "x.x.x.x" ] && addr=""
	fi
	echo "$addr"
}

wan2_ready() {
	WAN2_DEV=$(uci -q get "network.${IFACE}.device")
	[ -n "$WAN2_DEV" ] || WAN2_DEV="tun0"

	WAN2_BIND_IP=$(uci -q get "network.${IFACE}.ipaddr")
	[ -n "$WAN2_BIND_IP" ] || WAN2_BIND_IP="198.18.0.1"

	WAN2_TABLE=$(uci -q get "network.${IFACE}.ip4table")
	[ -n "$WAN2_TABLE" ] || WAN2_TABLE="2"

	[ "$(uci -q get "network.${IFACE}.auto")" = "0" ] && return 1
	ip link show dev "$WAN2_DEV" >/dev/null 2>&1 || return 1
	ip -4 addr show dev "$WAN2_DEV" 2>/dev/null | grep -Fq "inet ${WAN2_BIND_IP}/" || return 1
	ip route show table "$WAN2_TABLE" 2>/dev/null | grep -q '^default ' || return 1

	return 0
}

SSH_BIN="/usr/libexec/ssh-openssh"
[ -x "$SSH_BIN" ] || SSH_BIN="/usr/bin/ssh"

logger -t wan2-ssh -p daemon.notice "Started (iface=$IFACE remote=${REMOTE_BIND_ADDR}:${REMOTE_PORT} local=${LOCAL_HOST}:${LOCAL_PORT})"

interruptible_sleep "$STARTUP_DELAY"

while [ "$STOP_REQUESTED" -eq 0 ]; do
	if ! wan2_ready; then
		interruptible_sleep "$RETRY_DELAY"
		continue
	fi

	target_server=$(resolve_server)
	if [ -z "$target_server" ]; then
		logger -t wan2-ssh -p daemon.warning "Target server address is not resolved; retrying in ${RETRY_DELAY}s"
		interruptible_sleep "$RETRY_DELAY"
		continue
	fi

	if [ ! -x "$SSH_BIN" ] || [ ! -f "$IDENTITY_FILE" ]; then
		logger -t wan2-ssh -p daemon.err "Missing ssh binary ($SSH_BIN) or identity file ($IDENTITY_FILE); retrying in ${RETRY_DELAY}s"
		interruptible_sleep "$RETRY_DELAY"
		continue
	fi

	logger -t wan2-ssh -p daemon.notice "Connecting reverse SSH tunnel via $IFACE ($WAN2_BIND_IP) to ${USER}@${target_server}:${PORT} (${REMOTE_BIND_ADDR}:${REMOTE_PORT} -> ${LOCAL_HOST}:${LOCAL_PORT})"

	"$SSH_BIN" -N -T \
		-b "$WAN2_BIND_IP" \
		-i "$IDENTITY_FILE" \
		-p "$PORT" \
		-o BatchMode=yes \
		-o ConnectTimeout="$CONNECT_TIMEOUT" \
		-o ExitOnForwardFailure=yes \
		-o ServerAliveInterval="$SERVER_ALIVE_INTERVAL" \
		-o ServerAliveCountMax="$SERVER_ALIVE_COUNT_MAX" \
		-o TCPKeepAlive=yes \
		-o StrictHostKeyChecking=accept-new \
		-o UserKnownHostsFile=/root/.ssh/known_hosts \
		-R "${REMOTE_BIND_ADDR}:${REMOTE_PORT}:${LOCAL_HOST}:${LOCAL_PORT}" \
		"${USER}@${target_server}" </dev/null &
	SSH_PID=$!

	wait "$SSH_PID"
	rc=$?
	if [ "$STOP_REQUESTED" -ne 0 ]; then
		kill "$SSH_PID" 2>/dev/null
		wait "$SSH_PID" 2>/dev/null
		SSH_PID=""
		break
	fi
	SSH_PID=""

	logger -t wan2-ssh -p daemon.warning "Reverse SSH tunnel exited (rc=$rc); retrying in ${RETRY_DELAY}s"
	interruptible_sleep "$RETRY_DELAY"
done

logger -t wan2-ssh -p daemon.notice "Stopped"
EOF
chmod +x /usr/sbin/wan2-ssh.sh

cat << 'EOF' > /etc/init.d/wan2-ssh
#!/bin/sh /etc/rc.common

USE_PROCD=1
START=98
STOP=10

CONF="wan2-ssh"
PROG="/usr/sbin/wan2-ssh.sh"

start_service() {
	config_load "$CONF"

	local enabled
	config_get_bool enabled "main" "enabled" "0"
	[ "$enabled" -eq 1 ] || return 0

	procd_open_instance "$CONF"
	procd_set_param command "$PROG"
	procd_set_param file "/etc/config/$CONF"
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_set_param respawn 3600 10 0
	procd_close_instance
}

reload_service() {
	stop
	start
}

service_triggers() {
	procd_add_reload_trigger "$CONF"
}
EOF
chmod +x /etc/init.d/wan2-ssh

mkdir -p /etc/hotplug.d/iface
cat << 'EOF' > /etc/hotplug.d/iface/99-wan2-ssh
#!/bin/sh
[ "$INTERFACE" = "wan2" ] || exit 0

case "$ACTION" in
	ifup)
		[ "$(uci -q get network.wan2.auto)" = "0" ] && exit 0
		if [ -x /etc/init.d/wan2-ssh ] && /etc/init.d/wan2-ssh enabled 2>/dev/null; then
			logger -t hotplug-wan2-ssh "wan2 ifup detected, restarting wan2-ssh"
			/etc/init.d/wan2-ssh restart 2>/dev/null
		fi
		;;
	ifdown)
		if [ -x /etc/init.d/wan2-ssh ]; then
			logger -t hotplug-wan2-ssh "wan2 ifdown detected, stopping wan2-ssh"
			/etc/init.d/wan2-ssh stop 2>/dev/null
		fi
		;;
esac
EOF
chmod +x /etc/hotplug.d/iface/99-wan2-ssh

rm -f /etc/rc.d/*wan2-ssh*
/etc/init.d/wan2-ssh enable
/etc/init.d/wan2-ssh restart
