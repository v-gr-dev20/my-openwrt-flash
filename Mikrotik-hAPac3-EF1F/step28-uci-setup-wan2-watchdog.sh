#!/bin/sh

touch /etc/config/wan2-watchdog

uci -q batch << 'EOF'
set wan2-watchdog.main=watchdog
set wan2-watchdog.main.enabled='1'
set wan2-watchdog.main.interface='wan2'
set wan2-watchdog.main.src_interface='lan2'
set wan2-watchdog.main.interval='30'
set wan2-watchdog.main.timeout='6'
set wan2-watchdog.main.fail_threshold='3'
set wan2-watchdog.main.cooldown='30'
set wan2-watchdog.main.startup_delay='15'
EOF

uci commit wan2-watchdog || exit 1

mkdir -p /usr/sbin
cat << 'EOF' > /usr/sbin/wan2-watchdog.sh
#!/bin/sh

. /lib/functions.sh

CONF="wan2-watchdog"
STOP_REQUESTED=0

trap 'STOP_REQUESTED=1' INT TERM

config_load "$CONF"
config_get IFACE main interface "wan2"
config_get SRC_INTERFACE main src_interface "lan2"
config_get INTERVAL main interval "30"
config_get TIMEOUT main timeout "6"
config_get FAIL_THRESHOLD main fail_threshold "3"
config_get COOLDOWN main cooldown "30"
config_get STARTUP_DELAY main startup_delay "15"

interruptible_sleep() {
	local secs="$1"
	local pid
	[ "$STOP_REQUESTED" -eq 0 ] || return 0
	[ "${secs:-0}" -gt 0 ] 2>/dev/null || return 0
	sleep "$secs" &
	pid=$!
	wait "$pid" 2>/dev/null
	if [ "$STOP_REQUESTED" -ne 0 ]; then
		kill "$pid" 2>/dev/null
		wait "$pid" 2>/dev/null
	fi
}

probe_wan2() {
	local src_ip connect_timeout code

	src_ip=$(uci -q get "network.${SRC_INTERFACE}.ipaddr")
	[ -n "$src_ip" ] || src_ip="192.168.121.1"

	ip link show dev tun0 >/dev/null 2>&1 || return 1
	ip route show table 2 2>/dev/null | grep -q '^default ' || return 1

	connect_timeout="$TIMEOUT"
	if [ "$connect_timeout" -gt 5 ] 2>/dev/null; then
		connect_timeout=5
	fi

	code=$(curl -4 --interface "$src_ip" -sS --connect-timeout "$connect_timeout" --max-time "$TIMEOUT" \
		--resolve cp.cloudflare.com:80:1.1.1.1 -o /dev/null -w '%{http_code}' \
		http://cp.cloudflare.com/generate_204 2>/dev/null)
	[ "$code" = "204" ] && return 0

	code=$(curl -4 --interface "$src_ip" -sS --connect-timeout "$connect_timeout" --max-time "$TIMEOUT" \
		--resolve cp.cloudflare.com:80:1.0.0.1 -o /dev/null -w '%{http_code}' \
		http://cp.cloudflare.com/generate_204 2>/dev/null)
	[ "$code" = "204" ] && return 0

	code=$(curl -4 --interface "$src_ip" -sS --connect-timeout "$connect_timeout" --max-time "$TIMEOUT" \
		-o /dev/null -w '%{http_code}' \
		http://connectivitycheck.gstatic.com/generate_204 2>/dev/null)
	[ "$code" = "204" ] && return 0

	return 1
}

reinit_wan2() {
	local i

	logger -t wan2-watchdog -p daemon.warning "Internet check via $IFACE failed ($FAIL_COUNT/$FAIL_THRESHOLD); reinitializing $IFACE only"

	ubus call "network.interface.${IFACE}" down 2>/dev/null || ifdown "$IFACE" 2>/dev/null
	/etc/init.d/hev-socks5-tunnel stop 2>/dev/null

	i=0
	while [ "$i" -lt 5 ]; do
		ip link show dev tun0 >/dev/null 2>&1 || break
		sleep 1
		i=$((i + 1))
	done

	/etc/init.d/xray restart 2>/dev/null

	i=0
	while [ "$i" -lt 5 ]; do
		/etc/init.d/xray running 2>/dev/null && break
		sleep 1
		i=$((i + 1))
	done

	/etc/init.d/hev-socks5-tunnel start 2>/dev/null

	i=0
	while [ "$i" -lt 10 ]; do
		ip link show dev tun0 >/dev/null 2>&1 && break
		sleep 1
		i=$((i + 1))
	done

	ubus call "network.interface.${IFACE}" up 2>/dev/null || ifup "$IFACE" 2>/dev/null
	logger -t wan2-watchdog -p daemon.notice "$IFACE reinitialization finished"
}

logger -t wan2-watchdog -p daemon.notice "Started (iface=$IFACE src_iface=$SRC_INTERFACE interval=${INTERVAL}s timeout=${TIMEOUT}s threshold=$FAIL_THRESHOLD cooldown=${COOLDOWN}s startup_delay=${STARTUP_DELAY}s)"

interruptible_sleep "$STARTUP_DELAY"

FAIL_COUNT=0
WAS_DOWN=0

while [ "$STOP_REQUESTED" -eq 0 ]; do
	if [ "$(uci -q get "network.${IFACE}.auto")" = "0" ]; then
		interruptible_sleep "$INTERVAL"
		continue
	fi

	if probe_wan2; then
		if [ "$FAIL_COUNT" -gt 0 ] || [ "$WAS_DOWN" -eq 1 ]; then
			logger -t wan2-watchdog -p daemon.notice "Internet connectivity via $IFACE restored"
			FAIL_COUNT=0
			WAS_DOWN=0
		fi
		interruptible_sleep "$INTERVAL"
	else
		FAIL_COUNT=$((FAIL_COUNT + 1))
		if [ "$FAIL_COUNT" -ge "$FAIL_THRESHOLD" ]; then
			WAS_DOWN=1
			reinit_wan2
			FAIL_COUNT=0
			interruptible_sleep "$COOLDOWN"
		else
			logger -t wan2-watchdog -p daemon.warning "Internet check via $IFACE failed ($FAIL_COUNT/$FAIL_THRESHOLD)"
			interruptible_sleep "$INTERVAL"
		fi
	fi
done

logger -t wan2-watchdog -p daemon.notice "Stopped"
EOF
chmod +x /usr/sbin/wan2-watchdog.sh

cat << 'EOF' > /etc/init.d/wan2-watchdog
#!/bin/sh /etc/rc.common

USE_PROCD=1
START=97
STOP=10

CONF="wan2-watchdog"
PROG="/usr/sbin/wan2-watchdog.sh"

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
	procd_set_param respawn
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
chmod +x /etc/init.d/wan2-watchdog

rm -f /etc/rc.d/*wan2-watchdog*
/etc/init.d/wan2-watchdog enable
/etc/init.d/wan2-watchdog restart
