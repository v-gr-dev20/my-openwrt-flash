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

set sshtunnel.wan3_srv=server
set sshtunnel.wan3_srv.hostname='100.51.181.146'
set sshtunnel.wan3_srv.port='22'
set sshtunnel.wan3_srv.user='root'
set sshtunnel.wan3_srv.IdentityFile='/root/.ssh/id_ed25519'
set sshtunnel.wan3_srv.ServerAliveInterval='15'
set sshtunnel.wan3_srv.ServerAliveCountMax='3'
set sshtunnel.wan3_srv.StrictHostKeyChecking='accept-new'
set sshtunnel.wan3_srv.TCPKeepAlive='yes'
set sshtunnel.wan3_srv.retrydelay='15'

set sshtunnel.wan3=tunnelW
set sshtunnel.wan3.server='wan3_srv'
set sshtunnel.wan3.vpntype='point-to-point'
set sshtunnel.wan3.localdev='1'
set sshtunnel.wan3.remotedev='11'
set sshtunnel.wan3.enabled='1'

set network.wan3=interface
set network.wan3.device='tun1'
set network.wan3.proto='static'
set network.wan3.ipaddr='198.18.11.2'
set network.wan3.netmask='255.255.255.252'
set network.wan3.mtu='1400'
set network.wan3.ip4table='3'

set network.wan3_default=route
set network.wan3_default.interface='wan3'
set network.wan3_default.target='0.0.0.0/0'

set network.lan2_to_wan3=rule
set network.lan2_to_wan3.in='lan2'
set network.lan2_to_wan3.lookup='3'
set network.lan2_to_wan3.priority='95'

set network.lan2_unreachable.priority='110'

set network.lan2_src_to_wan3=rule
set network.lan2_src_to_wan3.src='192.168.121.0/24'
set network.lan2_src_to_wan3.lookup='3'
set network.lan2_src_to_wan3.priority='115'

set network.lan2_src_unreachable.priority='130'

set firewall.wan3=zone
set firewall.wan3.name='wan3'
delete firewall.wan3.network
add_list firewall.wan3.network='wan3'
set firewall.wan3.input='REJECT'
set firewall.wan3.output='ACCEPT'
set firewall.wan3.forward='REJECT'
set firewall.wan3.masq='1'
set firewall.wan3.mtu_fix='1'

set firewall.lan2_wan3=forwarding
set firewall.lan2_wan3.src='lan2'
set firewall.lan2_wan3.dest='wan3'

EOF

uci commit sshtunnel || exit 1
uci commit network || exit 1
uci commit firewall || exit 1

mkdir -p /etc/hotplug.d/net
cat << 'EOF' > /etc/hotplug.d/net/99-wan3
#!/bin/sh
DEV="${DEVICENAME:-$INTERFACE}"
[ "$DEV" = "tun1" ] || exit 0

case "$ACTION" in
	add|bind)
		logger -t hotplug-tun1 "tun1 $ACTION detected, bringing up wan3"
		ubus call network.interface.wan3 up 2>/dev/null || ifup wan3
		;;
	remove)
		logger -t hotplug-tun1 "tun1 $ACTION detected, bringing down wan3"
		ubus call network.interface.wan3 down 2>/dev/null || ifdown wan3
		;;
esac
EOF
chmod +x /etc/hotplug.d/net/99-wan3

/etc/init.d/sshtunnel enable
/etc/init.d/network reload
/etc/init.d/firewall reload

if "$SSH_BIN" -i /root/.ssh/id_ed25519 -p 22 -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/root/.ssh/known_hosts root@100.51.181.146 true 2>/dev/null; then
	if /etc/init.d/sshtunnel running 2>/dev/null; then
		/etc/init.d/sshtunnel reload
	else
		/etc/init.d/sshtunnel start
	fi
	sleep 2
	ubus call network.interface.wan3 up 2>/dev/null || ifup wan3
else
	echo "WARNING: SSH key auth to root@100.51.181.146 failed; sshtunnel not started." >&2
	echo "After configuring 100.51.181.146, run: /etc/init.d/sshtunnel restart" >&2
fi

cat /root/.ssh/id_ed25519.pub
