#!/bin/sh

mkdir -p /root/.ssh
chmod 700 /root/.ssh

SSH_KEYGEN=/usr/libexec/ssh-keygen-openssh
[ -x "$SSH_KEYGEN" ] || SSH_KEYGEN=/usr/bin/ssh-keygen

SSH_BIN=/usr/libexec/ssh-openssh
[ -x "$SSH_BIN" ] || SSH_BIN=/usr/bin/ssh

if [ ! -f /root/.ssh/id_ed25519 ] || [ "$(head -n 1 /root/.ssh/id_ed25519 2>/dev/null)" != "-----BEGIN OPENSSH PRIVATE KEY-----" ]; then
	rm -f /root/.ssh/id_ed25519 /root/.ssh/id_ed25519.pub
	"$SSH_KEYGEN" -t ed25519 -N "" -C "root@Mikrotik-hAPac3-EF1F" -f /root/.ssh/id_ed25519 || exit 1
fi
chmod 600 /root/.ssh/id_ed25519
chmod 644 /root/.ssh/id_ed25519.pub

touch /etc/config/sshtunnel

uci -q batch << 'EOF'

set sshtunnel.wan4_srv=server
set sshtunnel.wan4_srv.hostname='3.76.234.53'
set sshtunnel.wan4_srv.port='22'
set sshtunnel.wan4_srv.user='root'
set sshtunnel.wan4_srv.IdentityFile='/root/.ssh/id_ed25519'
set sshtunnel.wan4_srv.ServerAliveInterval='15'
set sshtunnel.wan4_srv.ServerAliveCountMax='3'
set sshtunnel.wan4_srv.StrictHostKeyChecking='accept-new'
set sshtunnel.wan4_srv.TCPKeepAlive='yes'
set sshtunnel.wan4_srv.retrydelay='15'

set sshtunnel.wan4=tunnelW
set sshtunnel.wan4.server='wan4_srv'
set sshtunnel.wan4.vpntype='point-to-point'
set sshtunnel.wan4.localdev='2'
set sshtunnel.wan4.remotedev='12'
set sshtunnel.wan4.enabled='1'

set network.wan4=interface
set network.wan4.device='tun2'
set network.wan4.proto='static'
set network.wan4.ipaddr='198.18.12.2'
set network.wan4.netmask='255.255.255.252'
set network.wan4.mtu='1400'
set network.wan4.ip4table='4'

set network.wan4_default=route
set network.wan4_default.interface='wan4'
set network.wan4_default.target='0.0.0.0/0'

set network.lan2_to_wan4=rule
set network.lan2_to_wan4.in='lan2'
set network.lan2_to_wan4.lookup='4'
set network.lan2_to_wan4.priority='97'

set network.lan2_to_wan3.priority='95'

set network.lan2_src_to_wan4=rule
set network.lan2_src_to_wan4.src='192.168.121.0/24'
set network.lan2_src_to_wan4.lookup='4'
set network.lan2_src_to_wan4.priority='117'

set network.lan2_src_to_wan3.priority='115'

set firewall.wan4=zone
set firewall.wan4.name='wan4'
delete firewall.wan4.network
add_list firewall.wan4.network='wan4'
set firewall.wan4.input='REJECT'
set firewall.wan4.output='ACCEPT'
set firewall.wan4.forward='REJECT'
set firewall.wan4.masq='1'
set firewall.wan4.mtu_fix='1'

set firewall.lan2_wan4=forwarding
set firewall.lan2_wan4.src='lan2'
set firewall.lan2_wan4.dest='wan4'

EOF

uci commit sshtunnel || exit 1
uci commit network || exit 1
uci commit firewall || exit 1

mkdir -p /etc/hotplug.d/net
cat << 'EOF' > /etc/hotplug.d/net/99-wan4
#!/bin/sh
DEV="${DEVICENAME:-$INTERFACE}"
[ "$DEV" = "tun2" ] || exit 0

case "$ACTION" in
	add|bind)
		logger -t hotplug-tun2 "tun2 $ACTION detected, bringing up wan4"
		ubus call network.interface.wan4 up 2>/dev/null || ifup wan4
		;;
	remove)
		logger -t hotplug-tun2 "tun2 $ACTION detected, bringing down wan4"
		ubus call network.interface.wan4 down 2>/dev/null || ifdown wan4
		;;
esac
EOF
chmod +x /etc/hotplug.d/net/99-wan4

/etc/init.d/sshtunnel enable
/etc/init.d/network reload
/etc/init.d/firewall reload

if "$SSH_BIN" -i /root/.ssh/id_ed25519 -p 22 -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/root/.ssh/known_hosts root@3.76.234.53 true 2>/dev/null; then
	if /etc/init.d/sshtunnel running 2>/dev/null; then
		/etc/init.d/sshtunnel reload
	else
		/etc/init.d/sshtunnel start
	fi
	sleep 2
	ubus call network.interface.wan4 up 2>/dev/null || ifup wan4
else
	echo "WARNING: SSH key auth to root@3.76.234.53 failed; sshtunnel not reloaded so existing tunnels remain undisturbed." >&2
	echo "After configuring 3.76.234.53, run: /etc/init.d/sshtunnel reload" >&2
fi

cat /root/.ssh/id_ed25519.pub
