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
cp -f $GITHUB_WORKSPACE/emb-3531/uboot-rockchip/patches/990-rockchip-rk3399-emb-3531-uboot.patch package/boot/uboot-rockchip/patches/990-rockchip-rk3399-emb-3531-uboot.patch

cp -f $GITHUB_WORKSPACE/emb-3531/kernel-rockchip/patches/990-rockchip-rk3399-emb-3531-kernel.patch target/linux/rockchip/patches-6.6/990-rockchip-rk3399-emb-3531-kernel.patch

#===============================================
# NORCO KD-18 二次编译修复（首轮实测问题汇总）
#===============================================

# 1. 设备树 model 改为 NORCO KD-18（仅改显示字符串，不改 compatible，避免驱动匹配失效）
sed -i 's/model = "[^"]*EMB-3531[^"]*"/model = "NORCO KD-18"/g' \
  target/linux/rockchip/patches-6.6/990-rockchip-rk3399-emb-3531-kernel.patch

# 1b. DTS 中禁用 Type-C DP (&cdn_dp)，消除 /dp@fec00000 与 VOP 的 dependency cycle，
#     与已验证的 nodp DTB 一致，避免 display-subsystem 一直 deferred
sed -i '/^+&cdn_dp {/,/^+};/ s/+[[:space:]]*status = "okay";/+\tstatus = "disabled";/' \
  target/linux/rockchip/patches-6.6/990-rockchip-rk3399-emb-3531-kernel.patch

# 2. HDMI: 上游 target/linux/rockchip/modules.mk 显式 CONFIG_ROCKCHIP_VOP=n，
#    导致 rockchipdrm.ko 只含 vop2(RK356x/3588)、缺 RK3399 VOP。
#    同时改 modules.mk 的 KCONFIG 覆盖和内核配置片段，确保 VOP 一定编入 rockchipdrm.ko。
sed -i 's/CONFIG_ROCKCHIP_VOP=n/CONFIG_ROCKCHIP_VOP=y/' target/linux/rockchip/modules.mk
grep -q '^CONFIG_ROCKCHIP_VOP=' target/linux/rockchip/armv8/config-6.6 && \
  sed -i 's/^CONFIG_ROCKCHIP_VOP=.*/CONFIG_ROCKCHIP_VOP=y/' target/linux/rockchip/armv8/config-6.6 || \
  echo 'CONFIG_ROCKCHIP_VOP=y' >> target/linux/rockchip/armv8/config-6.6

# 3. Wi-Fi: 板载 RTL8723BU (USB 0bda:b720) 依赖 rtl8xxxu。
#    上游 package/kernel/mac80211/realtek.mk 已定义 KernelPackage/rtl8xxxu，
#    且已内置 config-y += RTL8XXXU_UNTESTED，只需在 .config 启用对应包即可，
#    不要再往 usb.mk 追加同名包（会造成 kmod-rtl8xxxu 重复定义与构建循环依赖）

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

# 5. NORCO KD-18 内核补丁（HDMI 1360x768@60 + rtl8xxxu AP 速率反馈）
cp -f "$GITHUB_WORKSPACE/emb-3531/991-norco-hdmi-1360x768.patch" \
  target/linux/rockchip/patches-6.6/991-norco-hdmi-1360x768.patch
cp -f "$GITHUB_WORKSPACE/emb-3531/992-norco-rtl8xxxu-ap-rate.patch" \
  target/linux/rockchip/patches-6.6/992-norco-rtl8xxxu-ap-rate.patch
