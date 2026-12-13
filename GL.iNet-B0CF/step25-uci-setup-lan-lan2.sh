#!/bin/sh

uci -q batch << 'EOF'

set network.lan_local=rule
set network.lan_local.dest='192.168.40.0/24'
set network.lan_local.lookup='main'
set network.lan_local.priority='91'

set firewall.lan_lan2=forwarding
set firewall.lan_lan2.src='lan'
set firewall.lan_lan2.dest='lan2'

set firewall.lan2_lan=forwarding
set firewall.lan2_lan.src='lan2'
set firewall.lan2_lan.dest='lan'

EOF

uci commit network || exit 1
uci commit firewall || exit 1

/etc/init.d/network reload
/etc/init.d/firewall reload
