#!/bin/sh

uci -q batch << 'EOF'

set network.wan3_srv_no_vpn=rule
set network.wan3_srv_no_vpn.in='loopback'
set network.wan3_srv_no_vpn.dest='100.51.181.146/32'
set network.wan3_srv_no_vpn.action='unreachable'
set network.wan3_srv_no_vpn.priority='40000'

set network.wan4_srv_no_vpn=rule
set network.wan4_srv_no_vpn.in='loopback'
set network.wan4_srv_no_vpn.dest='3.76.234.53/32'
set network.wan4_srv_no_vpn.action='unreachable'
set network.wan4_srv_no_vpn.priority='40000'

EOF

uci commit network || exit 1

mkdir -p /etc/hotplug.d/iface
cat << 'EOF' > /etc/hotplug.d/iface/99-sshtunnel-wan
#!/bin/sh

[ "$ACTION" = "ifup" ] || exit 0

case "$INTERFACE" in
	wan|smartphone|lte) ;;
	*) exit 0 ;;
esac

/etc/init.d/sshtunnel enabled || exit 0

NEED_RESTART=""

if netstat -tnp 2>/dev/null | awk '$4 ~ /^198\.18\./ && $7 ~ /\/ssh$/ {found=1; exit} END {exit !found}'; then
	NEED_RESTART="ssh-on-vpn-ip"
fi

if [ -z "$NEED_RESTART" ]; then
	for sec in $(uci -q show sshtunnel | sed -n 's/^sshtunnel\.\([^.=]*\)=tunnelW$/\1/p'); do
		[ "$(uci -q get "sshtunnel.${sec}.enabled")" = "0" ] && continue
		DEV_NUM="$(uci -q get "sshtunnel.${sec}.localdev")"
		case "$DEV_NUM" in
			''|*[!0-9]*) continue ;;
		esac
		if ! ip link show dev "tun${DEV_NUM}" >/dev/null 2>&1; then
			NEED_RESTART="tun${DEV_NUM}-down"
			break
		fi
	done
fi

[ -n "$NEED_RESTART" ] || exit 0

logger -t hotplug-sshtunnel "WAN $INTERFACE ($DEVICE) ifup: restarting sshtunnel ($NEED_RESTART)"
if /etc/init.d/sshtunnel running 2>/dev/null; then
	/etc/init.d/sshtunnel restart
else
	/etc/init.d/sshtunnel start
fi
EOF
chmod +x /etc/hotplug.d/iface/99-sshtunnel-wan

/etc/init.d/network reload
