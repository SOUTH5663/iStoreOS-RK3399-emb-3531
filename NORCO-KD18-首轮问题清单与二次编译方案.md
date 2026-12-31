# NORCO KD-18 / iStoreOS 首轮编译问题清单与二次云编译方案

- 设备：华北工控 **NORCO KD-18**（RK3399，与同平台 NORCO EMB-3531 区分）
- 目标主机名：`norco`，目标型号显示：`NORCO KD-18`
- 首轮固件：`SOUTH5663/iStoreOS-RK3399-emb-3531`，iStoreOS 24.10.8 / 内核 6.6.144，LAN `192.168.2.100`
- 清单日期：2026-12-31

---

## 一、已处理（当前 TF 卡运行态 + 已写入 `emb3531-custom.patch` / `emb-3531/diy-part2.sh`）

| # | 问题 | 根因 | 处理 | 状态 |
|---|---|---|---|---|
| 1 | ModemManager 与原生 QMI 冲突，4G 掉线 | 启动 `mmcli -m 0 -e` 会重置 CLM920-NC5（USB 重枚举），打断 `/dev/cdc-wdm0` 上的 proto qmi 拨号 | 保持 ModemManager 禁用；`uci-defaults/99-emb3531-custom` 首次启动自动 `/etc/init.d/modemmanager disable`；保留 `luci-proto-modemmanager` 包仅用于菜单与 ACL | ✅ 已验证 |
| 2 | 自定义 `wwan-qmi.sh` 拨号不稳定 | `uqmi --get-sim-status` 参数不存在、紧凑 JSON 匹配失败、重拨时误删在用链路 | 完全废弃自定义脚本，改用 OpenWrt 原生 `proto qmi`（`/dev/cdc-wdm0`、APN `cmnet`、`pdptype ipv4`、`autoconnect 1`、`delegate 0`、`metric 200`）；已从 patch 与 `changes/` 清除旧脚本 | ✅ 已验证自动重连 |
| 3 | LuCI「蜂窝网络」页面空白 | 原页完全依赖 `mmcli`；首次改写又把 `uqmi` 路径误写为 `/usr/bin/uqmi`（实际 `/sbin/uqmi`），`cgi-exec` 返回 404 | 重写 `status.js` 走 `/sbin/uqmi` 直读 8 项信息（IMEI/数据状态/注册/信号/SIM/IP），rpcd ACL 加 8 条 `/sbin/uqmi` 精确白名单，标题加 `(uqmi)` 标识 | ✅ 已验证正常显示 |
| 4 | 蓝牙不可用 | 缺 `rtl_bt/rtl8723b_fw.bin` 与 `rtl8723b_config.bin` | 从 eMMC Armbian 只读复制到 `/lib/firmware/rtl_bt/`；`hci0` 正常，fw version `0x1e4cc3ff` | ✅ 已验证 |
| 5 | RTC / 中文 / IP / DHCP | 默认配置不符 | `.config` 开 `kmod-rtc-pcf8563=y`，`files/etc/config/*` 固化 CST-8、静态 `192.168.2.100`、关闭 LAN DHCP | ✅ 已验证 |
| 6 | HDMI 黑屏（临时绕过） | 首轮 DTB `/dp@fec00000` 与 Type-C PHY 形成 deferred 依赖环 | 仅改 FIT 内嵌 `fdt-1` 将 `/dp@fec00000` 设 `disabled`，同步重算 crc32/sha1，`boot.scr` 不动；原版备份 `/boot/kernel.img.orig` | ⚠️ 仅绕过，根因见下 |

---

## 二、待二次云编译一并解决

### 1. HDMI 黑屏（根因：内核缺 RK3399 VOP 驱动）

- **实测证据**：`rockchipdrm.ko` 内只有 `rockchip-vop2`（RK3566/3568/3576/3588），无 `rockchip,rk3399-vop-lit/big` 兼容串；`/sys/bus/platform/drivers/` 下没有 `rockchip-vop`；`ff8f0000.vop` 与 `ff900000.vop` 无驱动绑定，`display-subsystem` component master 永远等不到 VOP → 无 `/dev/dri` → HDMI 无输出。改 DTB 救不回来。
- **编译改动**（已加入 `emb-3531/diy-part2.sh`）：
  - 上游 `target/linux/rockchip/modules.mk` 中 `kmod-drm-rockchip` 的 `KCONFIG` 显式写了 `CONFIG_ROCKCHIP_VOP=n`、`CONFIG_ROCKCHIP_VOP2=y`；改为 `CONFIG_ROCKCHIP_VOP=y`
  - Linux 6.6 中 `rockchip_vop_reg.o` 直接编入 `rockchipdrm.ko`（无独立 `rockchip_vop.ko`），故无需改 FILES
  - 保留 FIT/DTB 禁用 `/dp@fec00000`（避免 DP 依赖环）
- **验证**：`/dev/dri/card1`、`/sys/class/drm/card1-HDMI-A-1/status = connected`、EDID 可读、显示器 1360x768@60 出画面

### 2. Wi-Fi 不可用（根因：内核缺 `rtl8xxxu`）

- **实测证据**：板载 RTL8723BU USB `0bda:b720`，接口 `1.0/1.1` 已由 `btusb` 绑定（蓝牙正常），Wi-Fi 接口 `1.2` 无驱动；固件 `rtlwifi/rtl8723bu_nic.bin` 已在 `/lib/firmware/rtlwifi/`；`/lib/modules/6.6.144/` 无 `rtl8xxxu.ko`，opkg 源也没有该包；`openwrt_kmods` 源 404（官方 24.10.8 kmods 路径 hash 已变）。
- **编译改动**（已加入 `emb-3531/diy-part2.sh`）：
  - 上游 `package/kernel/mac80211/realtek.mk` 已定义 `KernelPackage/rtl8xxxu`，且已内置 `config-y += RTL8XXXU_UNTESTED`；只需在 `.config` 开启 `CONFIG_PACKAGE_kmod-rtl8xxxu=y`、`CONFIG_PACKAGE_rtl8723bu-firmware=y`、`CONFIG_PACKAGE_luci-proto-qmi=y`
  - **不要**向 `config-6.6` 追加 `CONFIG_RTL8XXXU=m`，也**不要**向 `usb.mk` 追加同名内核包（见第六节，会导致重复定义与构建循环依赖）
- **Wi-Fi AP 已确认**：SSID `norco-kd18`，WPA2 密码 `sw3564991.`，桥接 `lan`（由主路由 192.168.2.1 分配 IP）。由 `files/etc/uci-defaults/99-emb3531-custom` 首次启动执行 `wifi detect` 自动探测 `rtl8xxxu` 的 USB path（不写死总线号），再写入 `radio0` 与 `default_radio0` 并 `wifi up`
- **验证**：`iw dev` 出现 `wlan0`、`wifi status` 正常、手机能连 `norco-kd18` 并拿到 192.168.2.x 地址

### 3. 设备型号与主机名改为 NORCO KD-18 / norco

- **编译改动**（已加入 `emb-3531/diy-part2.sh` 与 `files/etc/config/system`）：
  - `target/linux/rockchip/image/armv8.mk`：`DEVICE_VENDOR := NORCO`、`DEVICE_MODEL := KD-18`（原 `EMB` / `EMB-3531`）
  - `990-rockchip-rk3399-emb-3531-kernel.patch` 内 DTS `model = "..."` → `model = "NORCO KD-18"`（**不改 compatible**，避免驱动匹配失效）
  - `files/etc/config/system`：`option hostname 'norco'`、`option description 'NORCO KD-18 (Rockchip RK3399)'`
  - `uci-defaults/99-emb3531-custom` 首次启动兜底设置 `system.@system[0].hostname='norco'`
- **验证**：`cat /proc/sys/kernel/hostname` = `norco`，`cat /proc/device-tree/model` = `NORCO KD-18`，LuCI 首页标题显示 `norco`

### 4. 顺带清理 / 建议

- `openwrt_kmods` 源 404：内核模块已随固件内置在 `/lib/modules/6.6.144/`，影响很小；如需消除 `opkg update` 报错，可在 `files/etc/opkg/customfeeds.conf` 中覆盖或直接移除该行（待确认是否影响后续在线装包）。
- 废弃的 `files/usr/local/sbin/wwan-qmi.sh`、`files/etc/init.d/wwan-qmi` 已从 `emb3531-custom.patch` 与 `changes/` 移除，避免二次编译再次引入冲突。

---

## 三、用户已确认

- Wi-Fi 做 **AP 热点**：SSID `norco-kd18`，WPA2 密码 `sw3564991.`，桥接 LAN（由主路由分配 IP）
- 已执行云编译：2026-12-31 13:27 触发 `SOUTH5663/iStoreOS-RK3399-emb-3531` 的 `Build iStore OS`（board `emb-3531`）

---

## 四、二次编译后逐项验收清单

- [ ] LAN `192.168.2.100`、时区 CST-8、DHCP 关闭、RTC `rtc0` 正常
- [ ] 主机名 `norco`、设备型号 `NORCO KD-18`
- [ ] 4G `wwan0` 自动拨号、公网可达、默认路由 metric 200
- [ ] ModemManager 保持禁用；LuCI「蜂窝网络」页正常显示 IMEI/运营商/信号/SIM/IP
- [ ] 蓝牙 `hci0` + `rtl8723b_fw.bin` 正常
- [ ] HDMI `/dev/dri/card1` + EDID + 1360x768@60 正常输出
- [ ] Wi-Fi `wlan0` 存在且按确认模式工作
- [ ] 重启一次后以上全部保持（含 4G 自动重连）

---

## 五、回退方式

- 当前 TF 卡运行固件：`/boot/kernel.img` 为 nodp 版（仅禁用 DP），原版备份 `/boot/kernel.img.orig`，HDMI 之外一切正常；如需恢复原 FIT 直接覆盖即可。
- 二次编译固件先写 TF 卡测试，不动 eMMC Armbian 与原始 DTB（SHA256 `501d2840…`）。

---

## 六、二次云编译失败复盘（2026-12-31，run 52908882423）

两条失败均由此前覆盖 `emb-3531/diy-part2.sh` 时引入：

1. **U-Boot 补丁路径写错**：本地脚本沿用了旧名 `990-rk3399-emb-3531-uboot.patch`，而仓库实际文件为 `990-rockchip-rk3399-emb-3531-uboot.patch`（首轮成功构建 `f1a3b7d` 已修正过）。`cp: cannot stat ...` 导致 U-Boot 补丁未应用，`package/boot/uboot-rockchip` 编译失败。
   - 修复：恢复正确文件名（源文件与目标文件一致）。
2. **`kmod-rt2800-lib` 缺 `crc-ccitt.ko`**：向 `package/kernel/linux/modules/usb.mk` 重复追加了 `KernelPackage/rtl8xxxu`，而上游 `package/kernel/mac80211/realtek.mk` 本就有同名定义；造成 `package/kernel/linux` 与 `package/kernel/mac80211` 循环依赖（日志出现 `Circular ... dependency dropped`），`kmod-lib-crc-ccitt` 未正常安装，`crc-ccitt.ko` 缺失，mac80211 打包失败。
   - 修复：删除追加的 `KernelPackage/rtl8xxxu` 与 `config-6.6` 中的 `CONFIG_RTL8XXXU=m` / `CONFIG_RTL8XXXU_UNTESTED=y`，仅保留 `.config` 中启用上游现成的 `kmod-rtl8xxxu` 包。

已通过 GitHub API 删除两条错误运行记录（`52908882423` failure、`52908673852` cancelled），仅保留首轮成功运行 `52724306531`。
