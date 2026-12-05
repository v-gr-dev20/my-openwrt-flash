#!/bin/sh

if ! opkg update; then
	sed -i 's|https://downloads\.openwrt\.org/releases/|https://archive.openwrt.org/releases/|g' /etc/opkg/distfeeds.conf
	opkg update || exit 1
fi
opkg install kmod-tun openssh-client openssh-keygen sshtunnel luci-app-sshtunnel || exit 1
