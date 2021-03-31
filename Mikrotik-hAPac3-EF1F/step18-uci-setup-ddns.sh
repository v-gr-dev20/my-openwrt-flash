#!/bin/sh

uci -q batch << EOF

set ddns.myddns_ipv4.lookup_host='starchenko2.mytunnel.org'
set ddns.myddns_ipv4.domain='starchenko2.mytunnel.org'
set ddns.myddns_ipv4.username='starchenko'
set ddns.myddns_ipv4.password='password'\''s changed'
set ddns.myddns_ipv4.interface='wan'
set ddns.myddns_ipv4.ip_source='web'
set ddns.myddns_ipv4.service_name='dynu.com'
set ddns.myddns_ipv4.enabled='1'
set ddns.myddns_ipv4.use_https='0'

set ddns.myddns_ipv6.enabled='0'

EOF

uci commit ddns || exit 1
/etc/init.d/ddns enable
/etc/init.d/ddns restart
