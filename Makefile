include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-batchpkg
PKG_VERSION:=1.0.103
PKG_RELEASE:=1
APP_RELEASE:=1.1.0-beta.3
PKG_LICENSE:=MIT
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-batchpkg
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Batch package manager for APK and OPKG inventory
  DEPENDS:=+luci-base +flock
  PKGARCH:=all
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/luci-app-batchpkg/install
	$(INSTALL_DIR) $(1)/www
	$(CP) ./htdocs/* $(1)/www/
	ln -s batchpkg.js $(1)/www/luci-static/resources/view/batchpkg_v$(subst .,_,$(PKG_VERSION)).js
	$(CP) ./root/* $(1)/
	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/i18n
	sh ./tools/menu.sh > $(1)/usr/lib/lua/luci/i18n/batchpkg.ru.lmo
	$(INSTALL_BIN) ./root/usr/libexec/batchpkg $(1)/usr/libexec/batchpkg
endef

define Package/luci-app-batchpkg/postinst
#!/bin/sh
[ -n "$$IPKG_INSTROOT" ] && exit 0
rm -f /tmp/luci-indexcache*
/etc/init.d/rpcd reload
exit 0
endef

$(eval $(call BuildPackage,luci-app-batchpkg))
