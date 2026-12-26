include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-itemized-kindle
PKG_VERSION:=0.3.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=ariwori
LUCI_MAINTAINER:=ariwori

LUCI_TITLE:=LuCI fridge dashboard control for Itemized
LUCI_DESCRIPTION:=Kindle fridge dashboard status, direct API token input, scheduled rendering, port and web-backend control for Itemized
LUCI_DEPENDS:=+luci-base +jq +curl
LUCI_PKGARCH:=all

define Package/$(PKG_NAME)/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
    /usr/share/luci-app-itemized-kindle/setup.sh
    rm -f /tmp/luci-indexcache.*
    rm -rf /tmp/luci-modulecache/
    killall -HUP rpcd 2>/dev/null
    exit 0
}
endef

include $(TOPDIR)/feeds/luci/luci.mk
