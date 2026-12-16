include $(TOPDIR)/rules.mk

PKG_NAME:=snapcast
PKG_VERSION:=0.23.0
PKG_RELEASE:=1
PKG_SOURCE:=snapcast-$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://github.com/badaix/snapcast/archive/refs/tags/v$(PKG_VERSION).tar.gz
PKG_HASH:=70efdeea60021f493f77ba1f3d00784911463cad11c6df214ecb19d74899b611
PKG_BUILD_DIR:=$(BUILD_DIR)/snapcast-$(PKG_VERSION)
PKG_USE_MIPS16:=0
PKG_BUILD_PARALLEL:=1

include $(INCLUDE_DIR)/package.mk
include $(INCLUDE_DIR)/cmake.mk

CMAKE_OPTIONS += -DBUILD_TESTS=OFF -DBUILD_WITH_AVAHI=OFF -DBUILD_WITH_SSL=OFF

define Package/snapserver
  SECTION:=sound
  CATEGORY:=Sound
  TITLE:=Snapcast server
  DEPENDS:=+alsa-lib +libstdcpp +libatomic +libogg +libflac +libopus +boost +libsoxr +libvorbis +libvorbisidec +libexpat
endef

define Package/snapserver/description
  Snapcast server for synchronized multiroom audio
endef

define Package/snapserver/conffiles
/etc/snapserver.conf
endef

define Package/snapserver/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/bin/snapserver $(1)/usr/bin/
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/snapserver.init $(1)/etc/init.d/snapserver
	$(INSTALL_CONF) $(PKG_BUILD_DIR)/server/etc/snapserver.conf $(1)/etc/snapserver.conf
	$(SED) 's|^source = .*|source = alsa://?name=camilla\&device=hw:Loopback,0,0|' $(1)/etc/snapserver.conf
	$(SED) 's|^#sampleformat = .*|sampleformat = 48000:16:2|' $(1)/etc/snapserver.conf
	$(INSTALL_DIR) $(1)/usr/share/snapserver/snapweb
	$(INSTALL_DATA) ./files/snapweb/index.html $(1)/usr/share/snapserver/snapweb/index.html
	$(SED) 's|^#doc_root.*|doc_root = /usr/share/snapserver/snapweb/|' $(1)/etc/snapserver.conf
endef

define Package/snapclient
  SECTION:=sound
  CATEGORY:=Sound
  TITLE:=Snapcast client
  DEPENDS:=+alsa-lib +libstdcpp +libatomic +libsoxr +libvorbisidec
endef

define Package/snapclient/description
  Snapcast client for synchronized multiroom audio
endef

define Package/snapclient/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/bin/snapclient $(1)/usr/bin/
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/snapclient.init $(1)/etc/init.d/snapclient
	$(INSTALL_DIR) $(1)/etc/default
	$(INSTALL_CONF) ./files/snapclient.default $(1)/etc/default/snapclient
endef

$(eval $(call BuildPackage,snapserver))
$(eval $(call BuildPackage,snapclient))
