#!/bin/sh

opkg update || exit 1
opkg install kmod-tun openssh-client openssh-keygen sshtunnel luci-app-sshtunnel || exit 1
