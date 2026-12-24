# HX5-FM1Pro 定制 OpenWrt 项目

目标：中国移动 ZTE HX5-FM1Pro（ZX279132 / 512 MiB RAM / 256 MiB SPI-NAND）
上游：<https://github.com/czghzh/immortalwrt-wen>
上游基线：`2cc2f5bcb62a09cc2553fb7e6179e06aabec0bbc`（2026-12-23，master）
系统：PonWrt，基于 ImmortalWrt / Linux 6.18，软件包管理器 apk。
设备 profile：`CONFIG_TARGET_zx279132_generic_DEVICE_zte_hx5-fm1pro=y`。
不要把 ZX279133、ZX279131、G7615 其他版本或带独立 BootWeb 适配的通用镜像当作本机固件。

## 当前交付状态

- **已通过 GitHub Actions 云端编译成功**（运行 #3，`042e896`，2026-12-23 15:41 UTC，8 步全绿），产物目录 `hx5-fm1pro-firmware/`，固件名 `immortalwrt-Hyfy`，上游基线 `2cc2f5b`。
- 三个镜像均已生成并核对 SHA256、`profiles.json`、sysupgrade `CONTROL` 与尾部 metadata：`supported_devices=["zte,hx5-fm1pro"]`，`dist=immortalwrt-Hyfy`，`target=zx279132/generic`，内核 `Linux-6.18.66`。
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-sysupgrade.bin`（15,943,951 字节，SHA256 `362617e2f467905a43fbb56d7779f4b31a757101ed0f3ff8f4d9863e02befc9f`）
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-factory-ubi.bin`（16,908,288 字节，SHA256 `050a507cf9a3a443350e3ff42dd38b77a7c12c62da50ecee7d6e77a1a98a8a03`）
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-initramfs-uImage.itb`（18,130,128 字节，SHA256 `9abc322f1659699161b9d533f979bd40a43bf169ef0645d89f01b9cc351bd46a`）
  - 完整校验见 `hx5-fm1pro-firmware/sha256sums`；包含 htop、tcpdump、nano、airoha-pond（PON 守护进程）、kmod-mt7916-firmware、luci-app-pon 与中文界面。
- **第 2 轮固件已编译成功（RUN #7，commit `df573b3`，2026-12-24 03:34 UTC，全部步骤通过，Build 步骤 1h35m）**，产物目录 `hx5-fm1pro-firmware-v2/`：Wi-Fi 供电 GPIO 修复 + 默认开无线 + 猫点饭主题/仪表盘 + htop/tcpdump/nano + 中文 LuCI；PassWall 与 Samba 已按用户要求砍掉（manifest 核对无 `passwall`/`samba`）。内嵌 DTB 实测：`wifi-3v3-gpios`=gpio0 54、`wifi-1v0-gpios`=gpio0 48、旧 37 已消失；rootfs 含 `/sbin/hyfy-wifi-defaults`、`/etc/hotplug.d/ieee80211/20-hyfy-wifi`、`/etc/uci-defaults/99-hx5-cn-defaults`；`sha256sums` 8 项全部 OK，尾部 metadata `supported_devices=["zte,hx5-fm1pro"]`、`dist=immortalwrt-Hyfy`、`target=zx279132/generic`。
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-sysupgrade.bin`（16,128,271 字节，SHA256 `909e34e83346f851a792daa8b7f9572a401cd82a24057ac494f6f0fae3eed0ee`）
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-factory-ubi.bin`（17,039,360 字节，SHA256 `b4fec266ef53ebd1143ace6c7e9c920ce710fbf1158a3b42cd9d53678cb6324f`）
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-initramfs-uImage.itb`（18,323,764 字节，SHA256 `76ee5dacc2d9ba11e5f4c3440a14de1370900713f0c3c183ff8c7afdcbc13c55`）
- RUN #3 固件已由用户刷入并从 `http://192.168.1.1/cgi-bin/luci/` 确认 LuCI 页面时间与新固件一致，但**用户反馈 LuCI 里看不到「无线」菜单**，由此定位到 DTS 供电 GPIO 根因（见下节）。RUN #7 为修复版，**用户实机反馈「无线有了」**，Wi-Fi 修复已确认生效。FTTR：用户确认本机**有下行光口**，但下行 OLT 是 FPGA 方案（G7615 V1 同平台），不是 ZX279201 ASIC，ZWRT 的 `zte-fttrd`/`zte-miniolt` 依赖 `kmod-zte-zx279201` 与 `/dev/peripheral`，本机不可用；`mtd2` 里虽保留工厂共用的 `bob_ux3326.bin`，但 SoC 侧无对应硬件控制器（详见下文）。
- **第 3 轮固件已编译成功（RUN #8，commit `e34b0a7`，2026-12-24 06:43 UTC，全部步骤通过，Build 约 2h04m）**，产物目录 `hx5-fm1pro-firmware-v3/`：在 RUN #7 基础上重新加入 PassWall（`luci-app-passwall`、`luci-i18n-passwall-zh-cn`、`xray-core`、`sing-box`）与 Samba 4.22.7（`samba4-server`、`luci-app-samba4`、`luci-i18n-samba4-zh-cn`，cmocka 补丁生效、越过 RUN #4 失败点），其余与 RUN #7 一致；`sha256sums` 8 项全 OK，内嵌 DTB 仍为 gpio0 54/48，manifest 逐项确认上述包与 `luci-app-maofan`、`luci-app-pon`、`kmod-mt7916-firmware` 均在。
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-sysupgrade.bin`（54,528,271 字节，SHA256 `92c8daac79647f1d90a3bde56ceec40fa089053cd5780af73adce9d2358eac04`）
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-factory-ubi.bin`（56,754,176 字节）
  - `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-initramfs-uImage.itb`（66,602,384 字节）
  - **已实机验证可启动（2026-12-24）**：用户刷入 RUN #8 后设备停在 BootWeb；助手经 BootWeb `POST /api/reboot` 重启（t≈48s 后 22/80 端口恢复），SSH 登录确认 `Linux HX5-FM1Pro 6.18.66 aarch64`，`/proc/mtd` 为 8 个分区（u-boot/others/parameter tags/wlan/usercfg/middle/kernel1/kernel2），root 为空密码（符合设计默认），LuCI `http://192.168.1.1/` 正常。体积明显大于 RUN #7 是 PassWall 的 Xray/Sing-Box 二进制所致，仍远小于 UBI 区约 193 MiB。
- **第 4 轮固件（RUN #9，commit `1cbe996`，2026-12-24 11:28 UTC 触发）**：在 RUN #8 基础上加入 `patches/0300-hx5-fm1pro-pon-apd-power.patch`（PON APD 偏压 gpio0.3 修复），其余与 RUN #8 相同。用户报告 LAN1 指示灯不亮后，该 run 在 Build 步骤约 23 分钟处被主动取消（GitHub `cancelled`，无产物），把 LAN1 LED 修复一并合入后重新推送为第 5 轮。
- **第 5 轮固件（RUN #10，commit `2167af7`，2026-12-24 12:01 UTC 触发）编译中**：在 RUN #9 基础上把 `led_lan1` 的 GPIO 从 `gpio0 68` 改为 `gpio0 37`（ACTIVE_LOW，与 G7615 CMCC DTS 及 HX5 2.5G RTL8221B 实际走线一致；原 `gpio0 68` 是 LAN2 的线，导致 LAN1 的 `lan1` netdev 触发灯始终不亮），其余与 RUN #9 相同；产物将下载到 `hx5-fm1pro-firmware-v5/`，编译完成后在此补全校验值与实机验证结果。两个修复都在同一份 `patches/0300-hx5-fm1pro-pon-apd-power.patch` 中（DTS 两个 hunk + BOSA/xPON 驱动），`build.sh` 对 APD 与 LAN1 LED 均做断言。
- **LAN1 指示灯根因（2026-12-24）**：`01_leds` 为 `zte,hx5-fm1pro` 绑定 `ucidef_set_led_netdev "lan1" ... "green:lan-1" "lan1" "link tx rx"`，LED 节点 `led_lan1` 必须用机器实际的 GPIO。上游 HX5 DTS 写 `gpios = <&gpio0 68 GPIO_ACTIVE_LOW>`，但该脚在 HX5 上是 LAN2 的线（LAN2/3/4 共用 69/70/71 的同一组灯复用），HX5 的 2.5G LAN1 灯线是 `gpio0 37`（ZWRT HX5 DTS 注释里也写 LED_LAN2/3/4 = gpio0 69/70/71 / gpio4.5..7，而 G7615 CMCC 的 `led_lan1` 就是 `gpio0 37`）。RUN #8 实测 LAN1 网口 link 正常（`lan1` 有载波、2.5G 协商正常）但 `green:lan-1` 灯不亮，即 LED 绑定到了错的脚。
- **PON 实机诊断（2026-12-24，RUN #8 启动后）**：`ponctl --device pon0 status` 显示 `frontend.calibration=ready`、`error=0`、`temperature=38.7°C`、`voltage=3.43V`；`dmesg` 为 `zx279132-bosa 0-0051: loaded GN28L95 calibration from zte/bob_GN28L95_gpon.bin` 与 `ZTE_XGPON1ASY GN28L95 (rev 1.0, DMT 0x68, cal=1) ready: ... rx_los=1 rx_sd=0`；debugfs `gpio_ben=1 bosa_cal=1`、`rx_pwr_raw=0`、`tx_bias_raw=0`。即**光模块校准与 I2C/DDM 均正常**，`/lib/firmware/zte/bob_GN28L95_gpon.bin`（1028 字节）由 `/lib/preinit/81_zx279132_caldata` 从 `mtd2` 的 JFFS2 中读出。当时 `line.lifecycle=wait-optical-signal`、`optical_signal=false`、`rx_power_dbm=-40`、`rx_los=1`、`red:los` 亮。**最初误判为「上行无光/光纤插错」，随后定位到真正根因（见下条）。**
- **红灯不灭的根因与修复（2026-12-24，已实机验证）**：HX5-FM1Pro 上行 GN28L95 的 **APD 偏压电源是 `PON_POWER_ON` = gpio0.3**（ZWRT 的 HX5 DTS 明确写为 `xgpon-apd-gpios = <&gpio0 3 GPIO_ACTIVE_HIGH>`，注释「PON APD / PON_POWER_ON = gpio 3」，原厂 4.19 内核 per-vid 表把它初始化为高）。而 `immortalwrt-wen` 的 HX5 DTS 的 `pon_bosa` 节点**没有声明这个 GPIO**（只有 `pon-power-gpios = <&gpio0 36>`），`zx279132-bosa.c` 的 probe 也不认识它，因此 gpio0.3 一直为 0（无偏压）：BOSA A2 0x6e bit1（RX_LOS）=1、`rx_pwr_raw=0`、`rx-sd` GPIO=0，驱动 `zx_xpon_update_lifecycle_locked()` 因 `optical_signal==false` 停在 `wait-optical-signal`，既不初始化 PON MAC 也不使能 TX。**手动验证**：设备上 `echo 515 > /sys/class/gpio/export; echo 1 > /sys/class/gpio/gpio515/value`（gpio0.3 全局号 512+3=515）后 6 秒内 `optical_signal=true`、`rx_power_dbm=-13.29`、`rx_pwr_raw=450`、`phy_ready=1`、`xgtc_sync=in-sync`，随后注册到 **O5、onu_id=151**（`lifecycle=operational`、`tx_gate_enabled=true`、`tx_power_dbm≈0.8~0.9`、`tx_bias_ma≈8.6`、`upstream_tx_armed=true`、`rx_power_dbm≈-13.3`、`temperature≈45.4°C`、`voltage=3.4188`），`red:los` 熄灭，`omci_rx/omci_tx` 正常收发。**固件修复**：`patches/0300-hx5-fm1pro-pon-apd-power.patch` 给 HX5 `pon_bosa` 加 `xgpon-apd-gpios`，BOSA 驱动 probe 时以 `GPIOD_OUT_LOW` 申请该 GPIO 并提供 `zx_bosa_set_apd_power()`，xPON 轮询在连续 3 秒 LOS 后懒拉高（与 ZWRT 相同策略，避免早期 gpio-hog 在有光冷启动时卡死），debugfs 状态增加 `gpio_xgpon_apd` 字段；`build.sh` 注入补丁并做三项正向断言。**注意**：手动 sysfs 拉高不持久，重启后会恢复红灯，需刷入包含该补丁的新固件（RUN #10 / 产物目录 `hx5-fm1pro-firmware-v5/`）。RUN #9 因合并 LAN1 LED 修复被取消，APD 修复改随 RUN #10 一起出包。
- **mtd0~mtd5 实机核对（2026-12-24，只读）**：分区未丢失。设备上只读挂载 JFFS2 结果：`mtd2`(parameter tags)= `bob_GN28L95_gpon.bin` 1028 B、`bob_ux3326.bin` 1344 B、`paramtag` 644 B；`mtd3`(wlan)= `caldata` 196608 B、`paramtag` 644 B；`mtd4`(usercfg)= `env_param`、`flag_type`、`cfg/db_user_cfg.xml`、`HLTLog.txt`、`bob_*.bin` 等；`mtd5`= `G7615 BootWeb` uImage；`mtd0` u-boot、`mtd1` others 均正常。BootWeb 导出的 mtd2/mtd4 与 12-18 本地备份字节不同只是 JFFS2 日志式存储被垃圾回收/搬迁到不同偏移（如 mtd2 有效数据从 0x60000 移到 0x140000），内容仍在。
- **原厂固件挖掘（2026-12-24）**：`mtd8/osgi1` 的 UBI vol0 是 ZTE 48 字节块头（`31181006`，块负载=原 squashfs 的 4096 字节稀疏分块，`f[7]&0x1fffffff` 为块号，尾部 0xFF 不存储）封装；按块号用 0xFF 补齐重建得到有效 squashfs（`stock5.sqfs`，34,459,648 B，bytes_used 34,455,846，inode_table 34450404 对齐），解出 161 项，是 Java OSGi 框架（`/bin/java`、`/bundle/*.jar`、`/lib/rt.jar` 等），**不含** Linux 内核/驱动。主 rootfs 与 FPGA OLT 驱动在 `mtd6/kernel1` 的 ZTE 容器内（头 `99999999 44444444 55555555 aaaaaaaa`，版本串 `ZXHN HX5-FM1 UNI V2.0.6P1N6`，构建 `20240723125650`），载荷熵 7.997 且无 gzip/xz/zstd/ELF/FDT/UBI 魔数 → 加密，无密钥无法解包；`mtd10/plugin_data` 同为 48 字节块头封装（未解完）。结论：FPGA OLT 驱动无法从本地备份直接取出，需原厂解密密钥或放弃。
- **本次对设备执行的动作**：BootWeb `POST /api/reboot` 一次（使设备从恢复台进入已刷好的 RUN #8 OpenWrt）；SSH 只读查询；临时切换 `pon.line0.mode` 为 `gpon` 后已改回 `xgpon` 并重启 PON 服务；`ip link set pon0 down/up` 各两次；只读挂载 mtd2/3/4；为验证 APD 电源根因，`export gpio515` 并写入 `1`（gpio0.3，重启后失效）。未刷写、未擦除、未改分区、未改无线/密码。

## 目录内容

- `device.seed.config`：裸配置种子，不含由依赖求解生成的全量配置。
- `custom.fragment`：覆盖在 `make defconfig` 展开后的设备默认配置之上，保留厂商设备包、Wi-Fi 驱动/固件、PON、NP 卸载与中文 LuCI；本轮追加 PassWall、Samba、猫点饭等选项。
- `patches/0100-hx5-fm1pro-wifi-power.patch`：对上游 HX5-FM1Pro DTS 的 Wi-Fi 供电 GPIO 修复，由 `build.sh` 用 `patch -p1 --forward` 应用并逐项校验。
- `files/etc/uci-defaults/99-hx5-cn-defaults`：**shell 脚本**（`/etc/init.d/boot` 会 source uci-defaults，不能用裸 UCI batch 文件），设置主机名/中国时区/NTP，不写密码、不改桥接或光猫参数。
- `files/sbin/hyfy-wifi-defaults`：生成每台设备独立的 WPA2 密钥，启用两个 radio 并写入 SSID/加密，然后 `wifi reload`。可重复执行。
- `files/etc/hotplug.d/ieee80211/20-hyfy-wifi`：在 `10-wifi-detect` 之后触发上面的脚本，保证 radio 被枚举后立刻套用无线默认配置。
- `patches/0200-samba4-cmocka-uintptr.patch`：修复 Samba 4.22.7 捆绑 cmocka 在 musl/aarch64 上重复定义 `uintptr_t`（RUN #4 唯一失败点），由 `build.sh` 复制到 samba4 feed 的 `patches/999-cmocka-uintptr_t.patch`。
- `patches/0300-hx5-fm1pro-pon-apd-power.patch`：HX5-FM1Pro PON APD 偏压电源修复（DTS 加 `xgpon-apd-gpios = <&gpio0 3 ...>`；BOSA 驱动申请该 GPIO 并提供 `zx_bosa_set_apd_power()`；xPON 轮询 3 秒 LOS 后懒拉高；debugfs 增加 `gpio_xgpon_apd`），由 `build.sh` 用 `patch -p1 --forward` 应用并断言三处改动都在。
- `build.sh`：Linux 构建入口。仅对上游固定链接开启精确 SHA 校验；额外固定猫点饭 feed 提交、把 samba4 源固定到 4.22.7、安装 cmocka 补丁；构建结束后把输出改名为 `immortalwrt-Hyfy-*` 并重建 `sha256sums`。

## 无线问题的根因与修复（本轮重点）

用户反馈「LuCI 没发现有无线」，不是简单的 UCI `disabled=1`：`package/network/config/wifi-scripts/files/etc/hotplug.d/ieee80211/10-wifi-detect` 只在 `/sys/class/ieee80211` 出现 `add` 事件时才生成 `/etc/config/wireless`，驱动没枚举出 radio 就根本不会有无线页面。

对比本机可用的 `immortalwrt-hx5-fm1pro-WIFI-FIXED.bin` 与原版固件的 FIT 内嵌 DTB 后，发现唯一实质差异在 `/soc/pcie@1f000000`：

| 属性 | 原版 / RUN #3 | WIFI-FIXED |
| --- | --- | --- |
| `wifi-3v3-gpios` | 缺失 | `<&gpio0 54 GPIO_ACTIVE_HIGH>` |
| `wifi-1v0-gpios` | `<&gpio0 37 ...>` | `<&gpio0 48 ...>` |

内核 `pcie-zx279132.c` 会读取 `"wifi-3v3"`、`"wifi-1v8"`、`"wifi-1v0"` 三个属性，在 `zx279132_pcie_common_init()` 里按序拉低/拉高供电，注释明确说明 MT7916 不应在缺少 3.3V/1.0V 时启动。上游 `zx279132-hx5-fm1pro.dts` 正好缺 3.3V 且把 1.0V 写成了 GPIO 37。ZWRT 文档也把本机的「Wi-Fi 供电控制」列为已验证项。

本轮按上述差异生成补丁并已在本地对上游原文件做 `patch --dry-run` 和实际应用的双重验证，结果 DTB 属性与 WIFI-FIXED 完全一致。设备树修好后，`wifi-scripts` 会生成 `/etc/config/wireless`，本工程再套用默认配置：

- 2.4G SSID `Hyfy`、5G SSID `Hyfy_5G`，`disabled=0`、国家码 `CN`、加密 `psk2+ccmp`。
- 密钥**首次启动时随机生成**（18 位十六进制），每台机器不同，保存在 `/etc/hyfy-wifi-psk`（600 权限），同时显示在 `/etc/banner`（SSH/串口登录可见）。不使用全局通用默认密码。
- 面板/SSH 里看过密钥后请立即在 LuCI 改成自己的密码；不要把它贴到公开仓库或论坛。

## 本轮功能清单与落地状态

| 需求 | 落地方式 | 状态 |
| --- | --- | --- |
| 无线（LuCI 可见 + 默认开） | DTS 供电 GPIO 补丁 + `wifi-detect` 热插拔脚本 + 随机 WPA2 密钥 | 已写入工程，等云端编译/实机验证 |
| PassWall | `immortalwrt/luci` 的 `luci-app-passwall` + `luci-i18n-passwall-zh-cn`，只保留 `Xray`、`SingBox` 两个核心以控制镜像体积 | 已写入工程 |
| 网络共享 Samba 4.22.7 | `samba4-server` + `luci-app-samba4` + 中文包；`build.sh` 把 feed 的 `PKG_VERSION` 从 4.24.5 固定为 4.22.7，并写入已核对的源码 SHA256 `12195811…497`；13 个 feed 补丁已对 4.22.7 源码逐一 dry-run 通过 | 已写入工程 |
| 猫点饭（MaoFan） | 新增 `maofan` feed（`huladabang/luci-theme-maofan`，固定 `b462e42`），打包 `luci-theme-maofan`、`luci-app-maofan`、`maofan-data`、`maofan-stun` | 已写入工程 |
| FTTR 全光组网中文版 / zmesh | 用户提供的 `D:/zmesh组网` 是 ZWRT 25.12 预编译 `.apk`（`ADBd`/apk v3，含 `luci-app-zmesh`、`luci-i18n-zmesh-zh-cn`、`zmeshd` 及多个 `zmesh-mod-*`）；本工程上游是 `immortalwrt-wen`，没有 ZWRT 的 `TARGET_zte`、`kmod-npu-tun`、`zte-fttrd` 与 `fxfall/luci`，不能把二进制包直接塞进镜像 | **未纳入**，需换基座或移植源码 |
| ZTE NPU 智能流控引擎 | 当前上游已带 NP/WOE 硬件卸载（`&npu` 的 `idm_rsv`/`woe_rsv`）、`luci-app-zx279132-hw` 硬件状态页；ZWRT 的 `luci-app-prism`（NPU 双核分流）、`luci-app-flowproxy`、NPU SQM 依赖 ZWRT 专有内核模块与 `TARGET_zte`，不是加一行 `CONFIG_PACKAGE_` 就能编 | 部分已有；ZWRT 专有插件**未纳入** |
| RTL9617C QoS/DPI 包 | `luci-app-rtl9617c-qos-vvvvv2.tar.gz` 的 `DEPENDS:=@(TARGET_taurus\|\|TARGET_rtl9617c)`，含 `kmod-rtl9617c-dpi` 内核模块，是瑞昱 RTL9617C/Taurus 专用，与 ZX279132 不是同一 SoC、不共享硬件 offload | **未纳入**，跨平台不兼容 |
| `https://github.com/fxfall/ZWRT/actions` | 作为生态/功能来源调研：ZWRT 的 `next` 分支自带 `package/fxfall/{zmesh,luci-app-prism,luci-app-flowproxy,luci-app-lumen}`，并把 `ZXHN HX5-FM1Pro` 列为 `zte_hx5_fm1pro` 设备；其公开 workflows 只有 `Auto-Close Resolved Issues` 与 `ZWRT Patch & Board Gate`，没有可直接复用的固件构建 workflow | 已调研，未改基座 |

结论：用户列出的功能里，属于 **ZWRT 生态**的那几项（FTTR 组网/zmesh、Prism NPU 分流、NPU SQM）不是 `immortalwrt-wen` 上的可勾选软件包，而是另一套 target/内核/feed 体系。若一定要全部具备，正确做法是把构建基座换成 `fxfall/ZWRT` 的 `next` 分支 `zte_hx5_fm1pro` profile，再单独加 猫点饭 / PassWall / Samba 4.22.7 与 `immortalwrt-Hyfy` 命名；那是另一条 workflow，不能和当前 `zx279132/generic` 产物混刷。

## 固件名称与产物

- `custom.fragment` 设置 `CONFIG_IMAGEOPT=y`、`CONFIG_VERSIONOPT=y`、`CONFIG_VERSION_DIST="immortalwrt-Hyfy"`，并关闭文件名里的版本号/修订号段（`VERSION_FILENAMES`、`VERSION_CODE_FILENAMES` 未启用）。系统内 `/etc/openwrt_release` 与 LuCI 固件版本显示为 `immortalwrt-Hyfy SNAPSHOT`。
- OpenWrt 的 `sanitize` 会把发行名转成小写，构建系统原始文件名是 `immortalwrt-hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-sysupgrade.bin`。`build.sh` 在最后把 `immortalwrt-hyfy-*` 改名为 `immortalwrt-Hyfy-*`，同步 `profiles.json` 并重建 `sha256sums`，最终产物为 `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-squashfs-sysupgrade.bin`（另有 `-factory-ubi.bin`、initramfs 等）。改名只影响文件名，不改变包内 `CONTROL`、FIT 和 rootfs。
- 命名逻辑已由云端编译验证：`profiles.json` 的 `image_prefix` 与 sysupgrade 尾部 metadata 的 `dist` 均为 `immortalwrt-Hyfy`。若 `make defconfig` 丢弃 `CONFIG_VERSION_DIST`，`build.sh` 会直接报错停止。

## 本地参考固件（ZWRT，仅作对照，不是本工程产物）

`D:\ZTE HX5-FM1Pro\BootWeb-zwrt-zte-zx279133-zte_hx5_fm1pro-squashfs-sysupgrade-2026-12-20_131048.bin`（30,259,461 字节，SHA256 `38c6f14d95ff7515baa7f6da40b723f8e1549699c47b7f611426f40852d086f5`）只读解析结果：

- sysupgrade tar：`sysupgrade-zte_hx5_fm1pro/CONTROL` 为 `BOARD=zte_hx5_fm1pro`，kernel 7,569,620 字节，root 22,681,600 字节 squashfs；尾部 metadata 为 `dist=ZWRT`、`version=25.12-SNAPSHOT`、`revision=r0-4c991df`、`target=zte/zx279133`、`supported_devices=["zte,hx5-fm1pro"]`。
- FIT：`ARM64 OpenWrt Linux-7.3.9`，load/entry `0x80200000`（64 位），唯一配置 `conf@132SG`，FDT 22,995 字节。
- 它是 ZWRT（<https://github.com/fxfall/ZWRT>，基于 ImmortalWrt 25.12）的固件，不是 `immortalwrt-wen` 的产物，两边的内核/软件包不能混用。本工程不修改或重打包该文件，只把它作为本机可用性的对照。

### squashfs 拆解结论（功能来源对照）

对该 rootfs 做 sqfs 4.0 / xz 解析后列出 2361 个文件，并从 `/lib/apk/db/installed` 读出 **364 个已安装包**。它是本工程功能清单的主要参照来源：

- `samba4-server 4.22.7-r3`（用户要求的 Samba 4.22.7 即出自这里）、`luci-app-samba4`、`luci-i18n-samba4-zh-cn`、`autosamba`、`wsdd2`。
- `luci-app-zte-mesh 3.0.0-r12` + `zte-meshd 3.0.0-r19`：LuCI 中文菜单「**Mesh 组网**」（网络拓扑 / 无线与组网 / 节点管理 / 高级设置）。
- NPU 智能流控：`luci-app-zte-sqm`、`sqm-npu-policy`、`npu-qos`、`kmod-zte-npu`、`kmod-npu-tun`，配置 `/etc/config/sqm-npu`（默认 `enabled=0`）。
- 策略分流：`luci-app-prism 2.0.0-r17`、`luci-app-flowproxy 2.0.0-r7`、`luci-app-lumen`；主题是 `luci-theme-design` / `aerowrt` / `bootstrap`，**没有**猫点饭、PassWall、zmesh。

**FTTR 结论**：软件层面装了 FTTR 集成（`/usr/share/zte-mesh/backends/fttr-omci.uc` 调 `ubus call zte.fttr status`、读 `/sys/class/net/fttr0`；`luci.zte_mesh` 读写 `zte_fttr` UCI；ACL 含 `zte_fttr`；LuCI 显示 `FTTR` 标签、`FTTR 光回程`、ONU 光功率；`npu.ko` 内含 `zte,companion-fttr`/`fttr0`/`zfp-fttr` 支持），但**没有独立的 `zte-fttrd` 包或 `/etc/config/zte_fttr`**，`/etc/board.d/02_network` 只在 `$NPPT_DT/zte,companion-fttr` 存在时才把 `fttr0` 加进 LAN。实测该固件 DTB 根 `compatible = "zte,hx5-fm1pro","zte,zx279132"`，NPPT 节点只有 `pon` + `ge-ports`，**没有 `zte,companion-fttr`**，且 `/etc/config/zte_mesh` 默认 `enabled=0`。所以这份 HX5-FM1Pro 构建里的下行 FTTR 从光猫能力属于条件启用/预留，不是开箱即用。ZWRT 文档同样把 `zte_hx5_fm1pro` 标为「部分可用」，而把 `zte-fttrd` 写在 G7615AV5（FTTR 主网关 vid=104）上。

对照结论：BootWeb 源码中的 bootcmd 为 `mw.l 0x8c000000 0; nand read 0x8e000000 0x1100000 0x40000; bootm 0x8e000000; setenv bootargs; bootm 0x8c000000; run bootcmd_orig`，即 BootWeb 把 UBI 中的 FIT 载入内存后 `bootm`，不带配置名；`conf@132SG` 只出现在原厂 `bootcmd_orig` 回退命令（`bootm 0x88000240#conf@132SG`）中。因此 `immortalwrt-wen` 默认的 `config-1` 配置名对 BootWeb 引导不是阻断项。本地 `IMMORTALWRT\` 下的 ImmortalWrt 6.18.66 固件使用的就是 `config-1`，其内核大小与设备 `/api/info` 报告的 `kernel_bytes` 一致。若以后脱离 BootWeb、由原厂 U-Boot 直接引导 OpenWrt FIT，才需要另行验证配置名和引导命令（本地 `conf132sg-FIXED` 等文件属于这类实验，本工程不采用）。

## 构建（需要 Ubuntu 22.04/24.04 或 Debian 12，64 位、ARM64/x86-64）

请用原生 Linux 的**非 root** 用户在一个大小写敏感的 ext4 等文件系统上工作。至少预留 40 GiB 空闲空间，建议 12 GiB 以上内存，部分 OpenWrt 目标仍需准备好交换空间。不要在 NTFS 盘或 /mnt/c 直接编译。执行脚本前由管理员安装编译依赖，可用仓库 README 中的 apt 清单（或 `apt-get install` 时改为 `sudo apt-get install`）。

```sh
bash hx5-fm1pro/build.sh "$HOME/hx5-fm1pro-build"
```
脚本会把下载标准输入接到空设备，并启用详细输出，避免哈希确认等待键盘输入。它不会格式化磁盘，不会自动安装任何系统包，不会对 192.168.1.1 执行任何操作。下载失败时保留上一步已经校验的 `.config`，进入已有的 `immortalwrt-wen` 目录，执行 `make download -j$(nproc) V=sc </dev/null`，再执行 `make -j$(nproc) V=sc`。脚本重跑时复用该目录的源码和配置，不覆盖已有的本地 `files` 文件。不要提交私有签名密钥或包含凭据的配置。

正式产物位于 `immortalwrt-wen/bin/targets/zx279132/generic/`，文件名以 `immortalwrt-Hyfy-zx279132-generic-zte_hx5-fm1pro-` 开头。已产出 `factory-ubi.bin`、`sysupgrade.bin` 和 `-initramfs-uImage.itb` 内存镜像，并已核对尾部 metadata 的 `supported_devices=["zte,hx5-fm1pro"]`、预期平台与 `sha256sums`。不要仅凭后缀认定文件可以刷写；刷入前仍须按下面前提确认 BootWeb/UBI 状态并备份原厂分区。

## GitHub Actions 云端构建（无本地 Linux 环境时）

本目录已包含 `.github/workflows/build-hx5-fm1pro.yml`，可在 GitHub 托管 runner（`ubuntu-24.04`，4 核、16 GiB 内存，流程内释放磁盘并增加 8 GiB swap）上编译。**这条 workflow 已实际跑通**：RUN #1 修了托管 runner 已有 `/swapfile` 冲突（改用 `/mnt/hx5-swapfile`），RUN #2 修了上游迁移到 `tools/rust` 后 `rust/host` 消失导致的 `cargo: No such file or directory`，RUN #3 全绿出包。本轮新增包后构建时间会明显变长（PassWall 的 Go 组件 + Samba waf 编译），仍受 355 分钟上限约束。

**PassWall 与 Samba 的取舍**：RUN #7 曾按用户要求暂时砍掉 Samba / PassWall 以缩短编译，RUN #8 已按用户后续要求重新加回（`luci-app-passwall`、`xray-core`、`sing-box`、`samba4-server` 4.22.7、`luci-app-samba4`），因此 `custom.fragment` 与 `build.sh` 中的相关配置、Samba 4.22.7 版本固定、cmocka 补丁注入与正向断言均已恢复。保留：Wi-Fi 供电 GPIO 修复、默认开无线（随机 WPA2 密钥）、猫点饭主题/仪表盘、htop/tcpdump/nano、固件名 `immortalwrt-Hyfy`。

**构建缓存（已写入工程）**：`custom.fragment` 打开 `CONFIG_CCACHE=y`，`build.sh` 在提供 `HX5_CACHE_DIR` 时把 `$SRC/dl` 与 `$SRC/.ccache` 软链到该目录，workflow 用 `actions/cache@v4` 缓存 `runner.temp/hx5-cache/{dl,ccache}` 并把 ccache 上限设为 3 GiB。缓存键含 `build.sh`/`custom.fragment`/`device.seed.config`/`patches/**` 的哈希与运行号，用 `restore-keys` 做前缀回退。注意：缓存对**首次冷编**没有加速，只在后续改配置/补丁重编时复用已编译对象（toolchain、内核、未变动的 C/C++ 包），Go（Xray/SingBox）、Rust（airoha-pon-daemons）、Samba waf 不走 ccache，收益有限；因此本轮 RUN #5 不会因缓存变快，缓存从启用后的下一次运行开始积累。

RUN #4（commit `7db1a44`，Wi-Fi 修复 + PassWall + 猫点饭 + Samba 4.22.7）耗时约 2 小时 45 分后**仅 Samba 编译失败**：`third_party/cmocka/cmocka.h:127:28: error: conflicting types for 'uintptr_t'; have 'unsigned int'`。原因是 Samba 4.22.7 捆绑的 cmocka 在 musl/aarch64 上误判为 ILP32，自定义 `typedef unsigned int uintptr_t` 与工具链 `bits/alltypes.h` 的 `unsigned long` 冲突；PassWall（`luci-app-passwall`、`luci-i18n-passwall-zh-cn`）、猫点饭（`luci-app-maofan`、`luci-theme-maofan`）、DTS 供电补丁与其余包均已编译通过。修复见 `patches/0200-samba4-cmocka-uintptr.patch`（改为包含 `<stdint.h>` 并在 `UINTPTR_MAX` 已定义时跳过自定义 typedef），`build.sh` 在 feed 安装后把它复制为 `feeds/packages/net/samba4/patches/999-cmocka-uintptr_t.patch` 以便由 OpenWrt 的补丁流程最后应用；已对 4.22.7 源码用 `patch -F0 --dry-run` 零模糊验证。

注意：账号下现有的 `Actions-OpenWrt-RTL9617C` 仓库及其 workflow 面向 Realtek RTL9617C/Taurus，与 ZTE ZX279132 的 HX5-FM1Pro 平台不同，不能直接套用，也不要把本 workflow 塞进那个仓库。`ponwrt` 只是 `pbs05/ponwrt` 的 fork，同样不是本机专用构建。

使用方法：

1. 在 GitHub 新建一个空仓库（例如 `Actions-OpenWrt-HX5-FM1Pro`），把本 `hx5-fm1pro/` 目录下的全部文件（含隐藏的 `.github/`）推到仓库根目录。
2. 打开仓库 Actions 页面，如提示需启用 workflow 则启用；选择 **HX5-FM1Pro OpenWrt Builder** → **Run workflow**（默认分支即可）。也可以修改 `custom.fragment` 或 `files/` 后 push 触发。
3. 流程固定克隆上游 `czghzh/immortalwrt-wen` 的 `2cc2f5bcb62a09cc2553fb7e6179e06aabec0bbc`，依次执行 `build.sh`、校验 `sha256sums`，并把 `bin/targets/zx279132/generic/` 上传为 artifact `immortalwrt-Hyfy-<运行编号>`（保留 30 天）。
4. 下载 artifact 后核对 `hx5-fm1pro-sha256.txt` 与 `sha256sums`；固件名应以 `immortalwrt-Hyfy-` 开头并包含 `zte_hx5-fm1pro`。免费托管 runner 单任务上限 6 小时，流程设为 355 分钟；若超时，需要减少包或改用更大/自托管 runner。仓库公开时构建日志和固件对所有人可见，不要加入私有密钥或凭据。
5. 云端编译只生成固件，不会访问 `192.168.1.1`。拿到产物后仍须按下面“刷写前提”核对现有 BootWeb 与 UBI 状态再操作。

## 刷写前提（尚未在设备上执行）

1. 实测恢复台识别为 `HX5-FM1Pro (256MB)`，其 HX5-FM1Pro / ZX279132 设备身份和后续分区边界与上游设备表及本机 DTS 的偏移吻合。但这只是恢复台上报的信息，不等于已独立验证芯片、U-Boot 构建版本、OpenWrt 驱动或镜像兼容性。该页面实际提供 `factory-ubi.bin`、`sysupgrade.bin` 上传入口，没有单独的 `.itb` 上传入口；未用固件试刷。进入恢复台不表示以后每次重启都会停在这里。不要用“更新 BootWeb”栏上传系统固件。
2. 刷机前在 BootWeb 页面用“全部分区备份下载”保存全部原始分区，并核对每个文件大小与 `/api/info` 的 `parts` 一致。当前设备 API 实际返回 11 个分区（idx 0–10）：`u-boot` 3 MiB、`others` 2 MiB、`parameter_tags` 2 MiB、`wlan` 2 MiB、`usercfg` 8 MiB、`middle` 6 MiB、`kernel1` 40 MiB、`kernel2` 40 MiB、`osgi1` 50 MiB、`osgi2` 50 MiB、`plugin_data` 53 MiB。页面 HTML 源码里静态的 `bootrom (128K)` 等标签是占位文本，会被 JS 用 `/api/info` 返回值替换，以 API 和实际按钮为准。敏感数据不要上传公共论坛或仓库；不要擦除引导、设备身份参数及光模块/Wi-Fi 校准区。
3. 上游的 HX5-FM1Pro、G7615 移动版等设备使用 64-bit FIT；本工程依赖 `image/Makefile` 的地址转换和设备定义。当前页面识别的是本工程目标的 BootWeb 恢复台，**不是需要额外安装或更新 BootWeb 的依据**。该页面提示重建 UBI 会重写 kernel2 后的原厂数据，未确认完整备份可读且校验正常前，不点击“重建 UBI”、刷写、重启或还原。
4. 已确认本机通过 BootWeb 提供恢复台，不默认安装、升级、卸载或重新写引导。上游说明：<https://github.com/czghzh/BootWeb>。BootWeb 的 `/api/info` 中 `parts` 是静态原厂分区表（用于备份/还原）；`ubi_ready=true` 表示扫描到 UBI 结构，`fw_ok=true` 表示 FIT 头校验通过，`kernel_bytes` 为 FIT 总大小。设备当前已经处于“UBI 已建立且存在 ImmortalWrt 固件”的状态，说明此前执行过重建/刷写；kernel2 起的原厂后端分区已被 UBI 覆盖。按 BootWeb 说明，这种情况下回原厂必须用备份还原被覆盖的原厂分区（API idx 7–10：`kernel2`、`osgi1`、`osgi2`、`plugin_data`），不能只靠保留的 `kernel1`。因此再次刷写前必须先完成并校验全分区离线备份，且新固件尚未验证可启动。
5. BootWeb `/api/info` 实际返回的原厂分区表（idx / 名称 / 大小 / 偏移）：0 `u-boot` 3 MiB @0x0；1 `others` 2 MiB @0x300000；2 `parameter_tags` 2 MiB @0x500000；3 `wlan` 2 MiB @0x700000；4 `usercfg` 8 MiB @0x900000；5 `middle` 6 MiB @0x1100000；6 `kernel1` 40 MiB @0x1700000；7 `kernel2` 40 MiB @0x3f00000；8 `osgi1` 50 MiB @0x6700000；9 `osgi2` 50 MiB @0x9900000；10 `plugin_data` 53 MiB @0xcb00000（结束于 0x10000000）。重建后 `0x3f00000..0x10000000` 是 193 MiB 的单一 UBI 区，与 DTS 一致。这些是 BootWeb 备份/还原界面使用的原厂表，不是 OpenWrt 运行时的 `/proc/mtd`；后者以 DTS 为准（例如只读 `kernel1` 槽在 0x1700000、6 MiB `middle` 在 0x1100000），两套编号不要混用。

## 上机验收（待实际刷入后执行）

设计默认：LuCI `http://192.168.1.1`、用户 `root`、首次无密码；首次登录立即在 LuCI 设置强密码并启用 WPA2/WPA3 无线加密，关闭不必要的广域管理。不要把默认 Wi-Fi 密码或管理密码设成全局通用值。

- 用新内核确认引导日志、平台、系统版本；确认持久化目录和重启后主机名 `HX5-FM1Pro`。
- `ip -br link` / `ip -br addr`、`iw dev`、`iwinfo`：2.5G 口、三个千兆口及 2.4/5G Wi-Fi；上游标记 LAN1 为 2500base-x。
- `cat /proc/mtd`、`ubinfo -a`：校准区只读、UBI 卷挂载正常；不得将闪存中保护分区的“可写属性”当作授权。
- `luci-app-pon`：光功率、模式和运营商注册。若宽带注册失败，不可修改其他用户的设备身份、校准和 SN。需要确认 GPON（按厂商/自用线路），工程 README 把 HX5 列为 GPON 设备。
- 用 `zcat /proc/config.gz` 或 `apk list --installed`、`ethtool` 和上游硬件状态页检查 NP/WOE 及丢包情况；待验证 NAT、PPPoE、IPv6、5G 满速、双 USB、冷启动、掉电恢复。
- 不包含 VoLTE/POTS 语音功能；不自动承诺光猫下行 FTTR、特定运营商 OMCI 配置或 Web 登录行为可用。不兼容跨 SoC 或未确认的 BootWeb 镜像。
- 遇到连网失败或只有 192.168.1.1 恢复台，先保留日志，从隔离环境读取系统状态，再恢复原厂备份/进入已确认的恢复引导；不要盲目重复刷写。

## 后续可定制方向

如升级自定义软件包，检查 `make defconfig` 展开后的配置是否仍开启本机 Wi-Fi、xPON 与卸载；额外内核模块必须使用同一次构建的签名包。要加桥接 PON 与路由的软件包不改变原厂登录，需要另行设计接入拓扑与认证；只替换系统不能自动迁入运营商的 LOID、SN、PPPoE 等配置。
