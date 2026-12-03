#
# LuCI app for audioDSP (system-wide ALSA equalizer)
#
include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI app for audioDSP (system-wide EQ)
LUCI_DEPENDS:=+camilladsp +kmod-sound-aloop +alsa-utils
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-audiodsp
PKG_VERSION:=1
PKG_RELEASE:=1

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
