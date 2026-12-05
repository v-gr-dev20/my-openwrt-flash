#!/bin/sh

if ! opkg update; then
	sed -i 's|https://downloads\.openwrt\.org/releases/|https://archive.openwrt.org/releases/|g' /etc/opkg/distfeeds.conf
	opkg update || exit 1
fi
opkg install kmod-tun xray-core unzip || exit 1

TMP_DIR=/tmp/xray-update
mkdir -p "$TMP_DIR"
curl -fsSL -o "$TMP_DIR/xray.zip" https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-arm32-v7a.zip || exit 1
/etc/init.d/xray stop 2>/dev/null
unzip -q -o "$TMP_DIR/xray.zip" xray -d /usr/bin/ || exit 1
chmod +x /usr/bin/xray
rm -rf "$TMP_DIR"

curl -fsSL -o /tmp/hev-socks5-tunnel https://github.com/heiher/hev-socks5-tunnel/releases/latest/download/hev-socks5-tunnel-linux-arm32v7 || exit 1
/etc/init.d/hev-socks5-tunnel stop 2>/dev/null
mv -f /tmp/hev-socks5-tunnel /usr/bin/hev-socks5-tunnel || exit 1
chmod +x /usr/bin/hev-socks5-tunnel
