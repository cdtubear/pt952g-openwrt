include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-5gpanel
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=PT952G

LUCI_TITLE:=5G WiFi Management Panel
LUCI_DESCRIPTION:=Manage the USB 5G dongle web UI (ports 80 and 9527) from LuCI.
LUCI_DEPENDS:=+socat
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
