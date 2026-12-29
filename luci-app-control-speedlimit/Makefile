#
# Copyright (C) 2026
# Licensed under the GPL-3.0-only
#

include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI Precision Speed/Connection/UDP-PPS Control (Hi-Spider Style)
LUCI_DEPENDS:=+tc +kmod-sched-core +iptables-mod-conntrack-extra +iptables-mod-iprange +iptables-mod-hashlimit
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-control-speedlimit
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
