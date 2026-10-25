#!/bin/sh

opkg update || exit 1
opkg install kmod-tun xray-core hev-socks5-tunnel unzip || exit 1

TMP_DIR=/tmp/xray-update
mkdir -p "$TMP_DIR"
wget -q -O "$TMP_DIR/xray.zip" https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-arm64-v8a.zip || exit 1
/etc/init.d/xray stop 2>/dev/null
unzip -q -o "$TMP_DIR/xray.zip" xray -d /usr/bin/ || exit 1
chmod +x /usr/bin/xray
rm -rf "$TMP_DIR"
/etc/init.d/xray start 2>/dev/null
