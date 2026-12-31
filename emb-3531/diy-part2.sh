#!/bin/bash
#===============================================
# Description: DIY script
# File name: diy-script.sh
# Lisence: MIT
# Author: P3TERX
# Blog: https://p3terx.com
#===============================================


#移植设备
# linux/rockchip/image/armv8.mk添加emb-3531设备型号
echo -e "\ndefine Device/emb-3531
  DEVICE_VENDOR := NORCO
  DEVICE_MODEL := KD-18
  SOC := rk3399
  UBOOT_DEVICE_NAME := emb-3531-rk3399
  IMAGE/sysupgrade.img.gz := boot-common | boot-script | pine64-img | gzip | append-metadata
  DEVICE_PACKAGES := kmod-r8169 kmod-rtl8188eu firmware-rtl8188eu kmod-sound-soc-rockchip \
  kmod-sound-soc-es8316 kmod-drm-rockchip kmod-drm-panfrost rockchip-cdn-dp-firmware \
  kmod-usb-dwc3 kmod-pcie-rockchip kmod-rockchip-wdt kmod-rtc-generic wpad-mbedtls \
  kmod-gpio-button-hotplug kmod-usb-net-rtl8152 -urngd
endef
TARGET_DEVICES += emb-3531" >> target/linux/rockchip/image/armv8.mk

# 复制修改好的uboot/Makefile到对应目录
cp -f $GITHUB_WORKSPACE/emb-3531/uboot-rockchip/Makefile package/boot/uboot-rockchip/Makefile

# 复制patch到对应的目录
cp -f $GITHUB_WORKSPACE/emb-3531/uboot-rockchip/patches/990-rk3399-emb-3531-uboot.patch package/boot/uboot-rockchip/patches/990-rk3399-emb-3531-uboot.patch

cp -f $GITHUB_WORKSPACE/emb-3531/kernel-rockchip/patches/990-rockchip-rk3399-emb-3531-kernel.patch target/linux/rockchip/patches-6.6/990-rockchip-rk3399-emb-3531-kernel.patch

#===============================================
# NORCO KD-18 二次编译修复（首轮实测问题汇总）
#===============================================

# 1. 设备树 model 改为 NORCO KD-18（仅改显示字符串，不改 compatible，避免驱动匹配失效）
sed -i 's/model = "[^"]*EMB-3531[^"]*"/model = "NORCO KD-18"/g' \
  target/linux/rockchip/patches-6.6/990-rockchip-rk3399-emb-3531-kernel.patch

# 2. HDMI: 首轮 rockchipdrm.ko 只有 vop2(RK356x/3588)，缺 RK3399 VOP
#    启用 CONFIG_DRM_ROCKCHIP_VOP 并确保 rockchip_vop.ko 随 kmod-drm-rockchip 打包
cat >> target/linux/rockchip/armv8/config-6.6 <<'EOF'
CONFIG_DRM_ROCKCHIP_VOP=m
EOF
for f in $(grep -rl 'rockchipdrm.ko' package/kernel/linux/modules/ 2>/dev/null); do
  if ! grep -q 'rockchip_vop.ko' "$f"; then
    sed -i 's|$(LINUX_DIR)/drivers/gpu/drm/rockchip/rockchipdrm.ko|$(LINUX_DIR)/drivers/gpu/drm/rockchip/rockchipdrm.ko \\\n\t\t$(LINUX_DIR)/drivers/gpu/drm/rockchip/rockchip_vop.ko|' "$f"
  fi
done

# 3. Wi-Fi: 板载 RTL8723BU (USB 0bda:b720) 依赖 rtl8xxxu，需 RTL8XXXU_UNTESTED
cat >> target/linux/rockchip/armv8/config-6.6 <<'EOF'
CONFIG_RTL8XXXU=m
CONFIG_RTL8XXXU_UNTESTED=y
EOF
if ! grep -rq 'KernelPackage/rtl8xxxu' package/kernel/linux/modules/; then
  cat >> package/kernel/linux/modules/usb.mk <<'EOF'

define KernelPackage/rtl8xxxu
  SUBMENU:=$(WIRELESS_MENU)
  TITLE:=Realtek RTL8XXXU USB wireless support
  DEPENDS:=+kmod-mac80211 +kmod-usb-core +rtl8723bu-firmware
  FILES:=$(LINUX_DIR)/drivers/net/wireless/realtek/rtl8xxxu/rtl8xxxu.ko
  AUTOLOAD:=$(call AutoProbe,rtl8xxxu)
endef

define KernelPackage/rtl8xxxu/description
  Kernel support for Realtek RTL8723AU/RTL8723BU/RTL8188EU USB Wi-Fi chips.
endef

$(eval $(call KernelPackage,rtl8xxxu))
EOF
fi

# 4. 在 .config 中启用 Wi-Fi 内核包与固件
#    注意：保留 luci-proto-modemmanager 包（提供「蜂窝网络」菜单与 ACL），
#    但由 files/etc/uci-defaults/99-emb3531-custom 禁用 ModemManager 守护进程，
#    4G 走原生 proto qmi，状态页用 /sbin/uqmi 直读（见 files/www/.../modemmanager/status.js）
for sym in CONFIG_PACKAGE_kmod-rtl8xxxu CONFIG_PACKAGE_rtl8723bu-firmware CONFIG_PACKAGE_luci-proto-qmi; do
  if grep -q "^# $sym is not set" .config; then
    sed -i "s/^# $sym is not set$/$sym=y/" .config
  elif ! grep -q "^$sym=" .config; then
    echo "$sym=y" >> .config
  fi
done