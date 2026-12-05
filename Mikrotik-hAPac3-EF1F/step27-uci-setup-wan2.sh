#!/bin/sh

WAN_DEV=$(uci -q get network.wan.device)
[ -n "$WAN_DEV" ] || WAN_DEV='eth1'

mkdir -p /etc/xray
cat << EOF > /etc/xray/config.json
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "tag": "socks-in",
      "port": 1080,
      "listen": "127.0.0.1",
      "protocol": "socks",
      "settings": {
        "auth": "noauth",
        "udp": true,
        "ip": "127.0.0.1"
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic"
        ]
      }
    }
  ],
  "outbounds": [
    {
      "tag": "vless-out",
      "protocol": "vless",
      "settings": {
        "vnext": [
          {
            "address": "x.x.x.x",
            "port": 443,
            "users": [
              {
                "id": "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
                "encryption": "none",
                "flow": "xtls-rprx-vision"
              }
            ]
          }
        ]
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "fingerprint": "chrome",
          "serverName": "www.googletagmanager.com",
          "publicKey": "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
          "shortId": "xxxxxxxxxxxxxxxx",
          "spiderX": "/"
        },
        "sockopt": {
          "interface": "${WAN_DEV}"
        }
      }
    },
    {
      "tag": "direct",
      "protocol": "freedom",
      "settings": {},
      "streamSettings": {
        "sockopt": {
          "interface": "${WAN_DEV}"
        }
      }
    },
    {
      "tag": "blocked",
      "protocol": "blackhole",
      "settings": {}
    }
  ]
}
EOF

mkdir -p /etc/hev-socks5-tunnel
cat << 'EOF' > /etc/hev-socks5-tunnel/main.yml
tunnel:
  name: tun0
  mtu: 1500
  multi-queue: false
  ipv4: 198.18.0.1

socks5:
  port: 1080
  address: 127.0.0.1
  udp: 'udp'
EOF

touch /etc/config/xray /etc/config/hev-socks5-tunnel
uci -q get hev-socks5-tunnel.@instance[0] >/dev/null || uci add hev-socks5-tunnel instance >/dev/null

uci -q batch << 'EOF'

set xray.enabled=xray
set xray.enabled.enabled='1'
set xray.config=xray
set xray.config.datadir='/usr/share/xray'
delete xray.config.confdir
delete xray.config.conffiles
add_list xray.config.conffiles='/etc/xray/config.json'
set xray.config.format='json'

set hev-socks5-tunnel.@instance[0].enabled='1'
set hev-socks5-tunnel.@instance[0].conffile='/etc/hev-socks5-tunnel/main.yml'

set network.wan2=interface
set network.wan2.device='tun0'
set network.wan2.proto='static'
set network.wan2.ipaddr='198.18.0.1'
set network.wan2.netmask='255.255.255.0'
set network.wan2.ip4table='2'

set network.wan2_default=route
set network.wan2_default.interface='wan2'
set network.wan2_default.target='0.0.0.0/0'

set network.lan2_to_wan2=rule
set network.lan2_to_wan2.in='lan2'
set network.lan2_to_wan2.lookup='2'
set network.lan2_to_wan2.priority='100'

set network.lan2_unreachable.priority='110'

set network.lan2_src_to_wan2=rule
set network.lan2_src_to_wan2.src='192.168.121.0/24'
set network.lan2_src_to_wan2.lookup='2'
set network.lan2_src_to_wan2.priority='120'

set network.lan2_src_unreachable.priority='130'

set network.wan3.auto='0'
set network.wan4.auto='0'
set network.lan2_to_wan3.disabled='1'
set network.lan2_src_to_wan3.disabled='1'
set network.lan2_to_wan4.disabled='1'
set network.lan2_src_to_wan4.disabled='1'

set firewall.wan2=zone
set firewall.wan2.name='wan2'
delete firewall.wan2.network
add_list firewall.wan2.network='wan2'
set firewall.wan2.input='REJECT'
set firewall.wan2.output='ACCEPT'
set firewall.wan2.forward='REJECT'
set firewall.wan2.masq='1'
set firewall.wan2.mtu_fix='1'

set firewall.lan2_wan2=forwarding
set firewall.lan2_wan2.src='lan2'
set firewall.lan2_wan2.dest='wan2'

set firewall.lan2_wan3.enabled='0'
set firewall.lan2_wan4.enabled='0'

set sshtunnel.wan3.enabled='0'
set sshtunnel.wan4.enabled='0'

EOF

uci commit xray || exit 1
uci commit hev-socks5-tunnel || exit 1
uci commit network || exit 1
uci commit firewall || exit 1
uci commit sshtunnel || exit 1

cat << 'EOF' > /etc/init.d/xray
#!/bin/sh /etc/rc.common

USE_PROCD=1
START=95

CONF="xray"
PROG="/usr/bin/xray"

start_service() {
	config_load "$CONF"

	local enabled
	config_get_bool enabled "enabled" "enabled" "0"
	[ "$enabled" -eq "1" ] || return 1

	local confdir
	local conffiles
	local datadir
	local dialer
	local format

	config_get confdir "config" "confdir"
	config_get conffiles "config" "conffiles"
	config_get datadir "config" "datadir" "/usr/share/xray"
	config_get dialer "config" "dialer"
	config_get format "config" "format" "json"

	procd_open_instance "$CONF"
	procd_set_param command "$PROG" run
	[ -n "$confdir" ] && procd_append_param command -confdir "$confdir"
	[ -n "$conffiles" ] && {
		for i in $conffiles
		do
			procd_append_param command -config "$i"
		done
	}
	[ -n "$format" ] && procd_append_param command -format "$format"
	[ -n "$dialer" ] && procd_set_param env XRAY_BROWSER_DIALER="$dialer"
	procd_set_param env XRAY_LOCATION_ASSET="$datadir"
	procd_set_param file $conffiles

	procd_set_param limits core="unlimited"
	procd_set_param limits nofile="1000000 1000000"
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
chmod +x /etc/init.d/xray

cat << 'EOF' > /etc/init.d/hev-socks5-tunnel
#!/bin/sh /etc/rc.common

USE_PROCD=1
START=96

CONF="hev-socks5-tunnel"
PROG="/usr/bin/hev-socks5-tunnel"

start_instance() {
	local enabled conffile
	config_get_bool enabled "$1" enabled 0
	[ "$enabled" -eq 1 ] || return 0
	config_get conffile "$1" conffile

	if [ ! -f "$conffile" ]; then
		logger -t "$CONF" -p daemon.err "instance '$1' not started, conffile not found: '$conffile'"
		return 1
	fi

	procd_open_instance "$1"
	procd_set_param command "$PROG" "$conffile"
	procd_set_param file "$conffile"
	procd_set_param limits core="unlimited"
	procd_set_param limits nofile="1000000 1000000"
	procd_set_param stdout 1
	procd_set_param stderr 1
	procd_set_param respawn
	procd_close_instance
}

start_service() {
	config_load "$CONF"
	config_foreach start_instance instance
}

service_started() {
	for i in 1 2 3 4 5; do
		if ip link show dev tun0 >/dev/null 2>&1; then
			ubus call network.interface.wan2 up 2>/dev/null || ifup wan2
			break
		fi
		sleep 1
	done
}

service_triggers() {
	procd_add_reload_trigger "$CONF"
}
EOF
chmod +x /etc/init.d/hev-socks5-tunnel

mkdir -p /etc/hotplug.d/net
cat << 'EOF' > /etc/hotplug.d/net/99-wan2
#!/bin/sh
DEV="${DEVICENAME:-$INTERFACE}"
[ "$DEV" = "tun0" ] || exit 0

case "$ACTION" in
	add|bind)
		logger -t hotplug-tun0 "tun0 $ACTION detected, bringing up wan2"
		ubus call network.interface.wan2 up 2>/dev/null || ifup wan2
		;;
	remove)
		logger -t hotplug-tun0 "tun0 $ACTION detected, bringing down wan2"
		ubus call network.interface.wan2 down 2>/dev/null || ifdown wan2
		;;
esac
EOF
chmod +x /etc/hotplug.d/net/99-wan2

/etc/init.d/sshtunnel stop 2>/dev/null
/etc/init.d/sshtunnel disable 2>/dev/null
ubus call network.interface.wan3 down 2>/dev/null || ifdown wan3 2>/dev/null
ubus call network.interface.wan4 down 2>/dev/null || ifdown wan4 2>/dev/null

rm -f /etc/rc.d/*xray* /etc/rc.d/*hev*
/etc/init.d/xray enable
/etc/init.d/hev-socks5-tunnel enable

/etc/init.d/xray restart
/etc/init.d/hev-socks5-tunnel restart
/etc/init.d/network reload
/etc/init.d/firewall reload
sleep 2
ubus call network.interface.wan2 up 2>/dev/null || ifup wan2
