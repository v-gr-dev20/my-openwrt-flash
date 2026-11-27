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
          "shortId": "xxxxxxxxxxxxxxxx"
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

uci -q batch << EOF

set xray.enabled.enabled='1'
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

set firewall.wan2=zone
set firewall.wan2.name='wan2'
delete firewall.wan2.network
add_list firewall.wan2.network='wan2'
set firewall.wan2.input='REJECT'
set firewall.wan2.output='ACCEPT'
set firewall.wan2.forward='REJECT'
set firewall.wan2.masq='1'
set firewall.wan2.mtu_fix='1'

EOF

uci commit xray || exit 1
uci commit hev-socks5-tunnel || exit 1
uci commit network || exit 1
uci commit firewall || exit 1

# Configure init script startup priorities (xray: 95, hev-socks5-tunnel: 96)
sed -i 's/^START=.*/START=95/' /etc/init.d/xray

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

# Hotplug handler to ensure wan2 interface and routing table 2 are up whenever tun0 is added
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
esac
EOF
chmod +x /etc/hotplug.d/net/99-wan2

rm -f /etc/rc.d/*xray* /etc/rc.d/*hev*
/etc/init.d/xray enable
/etc/init.d/hev-socks5-tunnel enable

/etc/init.d/xray restart
/etc/init.d/hev-socks5-tunnel restart
/etc/init.d/network reload
/etc/init.d/firewall reload
sleep 2
ubus call network.interface.wan2 up 2>/dev/null || ifup wan2
