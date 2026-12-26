# G7615AV5 Hyfy 固件构建（ZWRT 开源基线）

面向 **ZTE ZXHN G7615AV5（ZX279133，FTTR 主网关，vid=104）** 的 `immortalwrt-Hyfy` 定制固件。基线为开源 ZWRT（`fxfall/ZWRT@next`，固定 commit `13e8d55d`），通过 GitHub Actions 云端编译，仅产出 `squashfs-sysupgrade.bin`，首次刷写使用设备 `middle` 分区内的 **ZX133 BootWeb** 恢复台。

## 为什么不是 QWRT 源码

当前设备运行的是 QWRT `R26.12.26`（OpenWrt 25.12.6，Linux 7.3.11，`arch_mode=zwrt_hybrid`），但 QWRT 没有公开的完整源码仓库；社区常说的 QWRT 是闭源固件/付费 SDK 路线。ZWRT 是公开的 GPL-2.0 项目，`next` 分支原生支持 `zte_g7615av5`（README 标记 🟢 已验证），因此 Hyfy G7615AV5 以 ZWRT 为基线。

## 从 HX5-FM1Pro 移植的内容

- `immortalwrt-Hyfy` 固件命名、主机名、时区/NTP、zram `lzo-rle` 首启默认值。
- 猫点饭 MaoFan 主题/仪表盘（同一 feed 与固定 commit）。
- 首启随机 WPA2 密钥（`Hyfy` / `Hyfy_5G`），写入 `/etc/hyfy-wifi-psk` 与 SSH banner；不再使用固定默认密码。
- ZMesh 的两项关键修复：
  - `sync-local-wifi.uc` 只在 `ieee80211k/v=1` 时写入 `bss_transition`/`wnm_sleep_mode`，否则删除，避免 mt76 无线掉线；
  - `zmeshd.init` 启动前最多等待 25 秒让 `br-lan` UP，并增加 `lan` interface trigger；配合 `/etc/hotplug.d/iface/95-zmesh-l2-recover` 在 `l2_active=false` 时自动重启一次。
- PassWall（Xray + SingBox 核心）、Samba 4.22.7（含 cmocka `uintptr_t` 补丁）、USB 自动挂载/共享、Diskman、ttyd、htop/nano/tcpdump/bash/curl。
- 沿用 vhu231/ZWRT-Mod 的 G7615AV5 硬件修正：CPU OPP（关闭 1400MHz，1100–1300MHz 仅 turbo）、Wi-Fi 1.8V/3.3V/1.0V 供电 GPIO hog、5G 天线开关 GPIO、ZX279201 GPIO 初始化。

## 未移植的 HX5-FM1Pro 内容

- HX5 的 DTS/GPIO/LED 映射、`zx279132-xpon` 的 PON LED activate 补丁、USB3 retrain 控制器地址：与 ZX279133 平台无关。
- HX5 的 ZMesh 固定 commit：ZWRT 自带更新版 `zmesh`，仅在源码上打上述两项补丁。
- `dummy0` 测试接口：不属于 G7615AV5 必需功能。

## BootWeb 与分区

- DTS 把 `0x1700000` 的 OEM kernel1 槽标记为只读 `oem-kernel`，不再暴露 `kernel` MTD；BootWeb 位于 `middle`（只读保留）。
- 当前设备 UBI 已含 `ubi0:kernel`、`ubi0:rootfs`、`ubi0:rootfs_data`（BootWeb 统一 UBI 布局）。首次刷写进入 BootWeb 后上传本固件 `sysupgrade.bin`，由 BootWeb 重建统一 UBI。
- 之后的 LuCI/SSH `sysupgrade` 走 `platform.sh` 的 pure-UBI 分支，写入 UBI 卷，不碰 `middle` 与 `oem-kernel`，BootWeb 保留。

## 构建

```bash
bash build-g7615av5.sh /path/to/empty-linux-build-dir
```

GitHub Actions：手动运行 `G7615AV5 Hyfy Builder`，产物 artifact 名为 `immortalwrt-Hyfy-G7615AV5-<run>`。

## 首启后

- 默认 Wi-Fi：`Hyfy` / `Hyfy_5G`，密钥在 `/etc/hyfy-wifi-psk`，SSH 登录 banner 也会显示。
- 默认管理员：`root`，首次登录请立即设置密码。
- Mesh 默认 `controller` + 有线回程（`backhaul_policy=wired`），使用 ZMesh（`zmeshd`）。CA1 需要重新配对；如只需保留原 QWRT 的 `zte-meshd` 配置，请勿直接覆盖配置。
