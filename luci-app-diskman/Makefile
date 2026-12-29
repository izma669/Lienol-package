include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-diskman
LUCI_NAME:=luci-app-diskman
PKG_VERSION:=0.2.13
PKG_RELEASE:=1
PKG_MAINTAINER:=lisaac <https://github.com/lisaac/luci-app-diskman>
PKG_LICENSE:=AGPL-3.0

LUCI_TITLE:=Disk Manager interface for LuCI

LUCI_DEPENDS:=+luci-compat +luci-lib-ipkg +e2fsprogs +parted +smartmontools +blkid \
	+kmod-fs-ext4 +kmod-nls-base +kmod-nls-utf8 +kmod-nls-cp936 \
	+PACKAGE_$(PKG_NAME)_INCLUDE_blockd:blockd \
	+PACKAGE_$(PKG_NAME)_INCLUDE_exfat:kmod-fs-exfat \
	+PACKAGE_$(PKG_NAME)_INCLUDE_exfat:exfat-mkfs \
	+PACKAGE_$(PKG_NAME)_INCLUDE_exfat:exfat-fsck \
	+PACKAGE_$(PKG_NAME)_INCLUDE_btrfs_progs:btrfs-progs \
	+PACKAGE_$(PKG_NAME)_INCLUDE_btrfs_progs:kmod-fs-btrfs \
	+PACKAGE_$(PKG_NAME)_INCLUDE_lsblk:lsblk \
	+PACKAGE_$(PKG_NAME)_INCLUDE_mdadm:mdadm \
	+PACKAGE_$(PKG_NAME)_INCLUDE_kmod_md_raid456:mdadm \
	+PACKAGE_$(PKG_NAME)_INCLUDE_kmod_md_raid456:kmod-md-raid456 \
	+PACKAGE_$(PKG_NAME)_INCLUDE_kmod_md_linears:mdadm \
	+PACKAGE_$(PKG_NAME)_INCLUDE_kmod_md_linears:kmod-md-linear

LUCI_DESCRIPTION:=Disk Manager interface for LuCI

define Package/$(PKG_NAME)/config
config PACKAGE_$(PKG_NAME)_INCLUDE_blockd
	depends on PACKAGE_$(PKG_NAME)
	bool "Include blockd-automonut"
	default y
config PACKAGE_$(PKG_NAME)_INCLUDE_exfat
	depends on PACKAGE_$(PKG_NAME)
	bool "Include exFAT support (kmod-fs-exfat + exfat-mkfs/fsck)"
	default n
config PACKAGE_$(PKG_NAME)_INCLUDE_btrfs_progs
	depends on PACKAGE_$(PKG_NAME)
	bool "Include btrfs-progs & kmod-fs-btrfs"
	default n
config PACKAGE_$(PKG_NAME)_INCLUDE_lsblk
	depends on PACKAGE_$(PKG_NAME)
	bool "Include lsblk"
	default n
config PACKAGE_$(PKG_NAME)_INCLUDE_mdadm
	depends on PACKAGE_$(PKG_NAME)
	bool "Include mdadm"
	default n
config PACKAGE_$(PKG_NAME)_INCLUDE_kmod_md_raid456
	depends on PACKAGE_$(PKG_NAME)_INCLUDE_mdadm
	bool "Include kmod-md-raid456"
	default n
config PACKAGE_$(PKG_NAME)_INCLUDE_kmod_md_linears
	depends on PACKAGE_$(PKG_NAME)_INCLUDE_mdadm
	bool "Include kmod-md-linear"
	default n
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
