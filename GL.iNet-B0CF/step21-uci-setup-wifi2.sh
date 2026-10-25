#!/bin/sh

WIFI_DEV=$(uci -q get wireless.default_radio0.device)
WIFI_MODE=$(uci -q get wireless.default_radio0.mode)
WIFI_ENC=$(uci -q get wireless.default_radio0.encryption)
WIFI_KEY=$(uci -q get wireless.default_radio0.key)
WIFI_OCV=$(uci -q get wireless.default_radio0.ocv)

[ -n "$WIFI_DEV" ] || WIFI_DEV='radio0'
[ -n "$WIFI_MODE" ] || WIFI_MODE='ap'
[ -n "$WIFI_ENC" ] || WIFI_ENC='psk2'

uci -q batch << EOF

set network.br_lan2=device
set network.br_lan2.name='br-lan2'
set network.br_lan2.type='bridge'
set network.br_lan2.bridge_empty='1'

set network.lan2=interface
set network.lan2.device='br-lan2'
set network.lan2.proto='static'
set network.lan2.ipaddr='192.168.41.1'
set network.lan2.netmask='255.255.255.0'

set network.lan2_local=rule
set network.lan2_local.dest='192.168.41.0/24'
set network.lan2_local.lookup='main'
set network.lan2_local.priority='90'

set network.lan2_to_wan2=rule
set network.lan2_to_wan2.in='lan2'
set network.lan2_to_wan2.lookup='2'
set network.lan2_to_wan2.priority='100'

set network.lan2_unreachable=rule
set network.lan2_unreachable.in='lan2'
set network.lan2_unreachable.action='unreachable'
set network.lan2_unreachable.priority='101'

set network.lan2_src_to_wan2=rule
set network.lan2_src_to_wan2.src='192.168.41.0/24'
set network.lan2_src_to_wan2.lookup='2'
set network.lan2_src_to_wan2.priority='102'

set network.lan2_src_unreachable=rule
set network.lan2_src_unreachable.src='192.168.41.0/24'
set network.lan2_src_unreachable.action='unreachable'
set network.lan2_src_unreachable.priority='103'

set dhcp.lan2=dhcp
set dhcp.lan2.interface='lan2'
set dhcp.lan2.start='100'
set dhcp.lan2.limit='150'
set dhcp.lan2.leasetime='12h'
set dhcp.lan2.dhcpv4='server'
delete dhcp.lan2.dhcp_option
add_list dhcp.lan2.dhcp_option='6,8.8.8.8,1.1.1.1'

set firewall.lan2=zone
set firewall.lan2.name='lan2'
delete firewall.lan2.network
add_list firewall.lan2.network='lan2'
set firewall.lan2.input='ACCEPT'
set firewall.lan2.output='ACCEPT'
set firewall.lan2.forward='ACCEPT'

set firewall.lan2_wan2=forwarding
set firewall.lan2_wan2.src='lan2'
set firewall.lan2_wan2.dest='wan2'

set wireless.wifinet2=wifi-iface
set wireless.wifinet2.device='${WIFI_DEV}'
set wireless.wifinet2.network='lan2'
set wireless.wifinet2.mode='${WIFI_MODE}'
set wireless.wifinet2.ssid='GL.iNet2'
set wireless.wifinet2.encryption='${WIFI_ENC}'
set wireless.wifinet2.key='${WIFI_KEY}'

EOF

if [ -n "$WIFI_OCV" ]; then
	uci set wireless.wifinet2.ocv="$WIFI_OCV"
else
	uci -q delete wireless.wifinet2.ocv
fi

uci commit network || exit 1
uci commit dhcp || exit 1
uci commit firewall || exit 1
uci commit wireless || exit 1

/etc/init.d/network reload
/etc/init.d/dnsmasq restart
/etc/init.d/firewall reload
wifi reload
