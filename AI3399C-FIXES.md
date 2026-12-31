# AI3399-C 修复说明（fork 自 ophub/amlogic-s9xxx-armbian）

本 fork 只为 Signway **AI3399-C**（RK3399，DTB `rk3399-ai3399-c.dtb`，compatible
`signway,rk3399-ai3399c-lvds`）增加三项板级修复，并通过 GitHub Actions 自动编译、发布镜像。

## 修复内容

| # | 问题 | 修复 | 落点 |
|---|------|------|------|
| 1 | I2C0 在主线 400 kHz 下长时间运行报错、偶发卡死 | `/i2c@ff3c0000` 的 `clock-frequency` 改为 `20000`（与厂商 Android 固件一致），原始 400 kHz DTB 另存为 `rk3399-ai3399-c-400khz.dtb` | rebuild 阶段由 `adjust_kernel_files_cmd()` 调用 `ai3399c-patch-dtb` 原地改写 `/boot/dtb/rockchip/rk3399-ai3399-c.dtb` |
| 2 | 不喂狗时约 300 秒被板载 MCU 复位 | 新增 `ai3399c-mcu-feed.service`：每 10 秒向 I2C0 地址 `0x70` 写入 `0x20 0x01`，写失败由 systemd 自动重启 | `/usr/local/sbin/ai3399c-mcu-feed`、`/etc/systemd/system/ai3399c-mcu-feed.service`（已 enable） |
| 3 | RTC 不同步 / 旧关机时间回拨系统时钟 | `ai3399c-rtc-sync.timer` 开机 1 分钟及之后每 5 分钟把系统 UTC 写入 `/dev/rtc0`（HYM8563）和 `/dev/rtc1`（RK808）；`fake-hwclock-load.service` drop-in 仅在 `/etc/fake-hwclock.data` 比当前系统时间**更新**时才加载 | `/usr/local/sbin/ai3399c-rtc-sync`、`ai3399c-rtc-sync.service/.timer`、`fake-hwclock-load.service.d/20-ai3399c-clock.conf` |

所有文件都在仓库内：

```
build-armbian/armbian-files/different-files/ai3399-c/
├── rootfs/etc/armbian-board-release.conf          # adjust_kernel_files 钩子：改 DTB、设权限、enable 单元
├── rootfs/etc/systemd/system/ai3399c-mcu-feed.service
├── rootfs/etc/systemd/system/ai3399c-rtc-sync.service
├── rootfs/etc/systemd/system/ai3399c-rtc-sync.timer
├── rootfs/etc/systemd/system/fake-hwclock-load.service.d/20-ai3399c-clock.conf
├── rootfs/root/AI3399C-FIX-NOTES.txt              # 板上说明与回退命令
└── rootfs/usr/local/sbin/ai3399c-{mcu-feed,rtc-sync,patch-dtb}
```

`rebuild` 会在 `copy_files` 阶段把 `different-files/ai3399-c/rootfs/` 覆盖进目标 rootfs，
在 `replace_kernel` 阶段解包内核自带 DTB 后调用 `adjust_kernel_files_cmd()` 完成 DTB 改写与单元启用。

## 编译与发布

工作流：`.github/workflows/build-ai3399c-trixie-server.yml`

- 触发方式 1：Actions → *Build AI3399-C patched Armbian (trixie)* → Run workflow
  （可选 `release_tag`、`kernel`、`fstype`、`base_image_url`）。
- 触发方式 2：推送标签 `git tag ai3399c-v1.0 && git push origin ai3399c-v1.0`。

流程：下载上游通用 arm64 底包（`Armbian_27.02.0-trunk_trixie_arm64_6.18.68.img.gz`，
可用 `base_image_url` 覆盖）→ `sudo ./rebuild -b ai3399-c -k 6.18.y -u stable -t ext4`
（内核取自 `ophub/kernel` 最新 stable）→ 挂载成品镜像校验 DTB 与 rootfs 文件 →
生成 `.sha256` → `gh release create/upload` 发布到本 fork 的 Releases（`--latest`）。

## 板上校验

```bash
# DTB 20 kHz
od -An -tx1 /proc/device-tree/i2c@ff3c0000/clock-frequency   # 00 00 4e 20
# 喂狗
systemctl status ai3399c-mcu-feed
journalctl -u ai3399c-mcu-feed | tail       # [ai3399c-mcu] feed_ok=N，每 60 s 递增
# RTC 同步 / 防回拨
systemctl list-timers ai3399c-rtc-sync.timer
journalctl -u ai3399c-rtc-sync | tail       # [ai3399c-rtc] rtc0: set ... (was ...)
systemctl status fake-hwclock-load          # 跳过时 Result=exec-condition
uptime                                      # 应稳定超过 300 s
```

## 注意事项与回退

- `armbian-update` 更新内核会替换 `/boot/dtb`，重启前需重新执行
  `ai3399c-patch-dtb /boot/dtb/rockchip/rk3399-ai3399-c.dtb`（或直接把
  `rk3399-ai3399-c-400khz.dtb` 还原为对照）。
- 回退喂狗：`systemctl disable --now ai3399c-mcu-feed`（300 秒复位会回来，仅用于诊断）。
- 回退回拨保护：删除 `fake-hwclock-load.service.d/20-ai3399c-clock.conf` 后
  `systemctl daemon-reload`。
- 完整说明见板内 `/root/AI3399C-FIX-NOTES.txt`。

## 附：命令进入 MaskROM

镜像内提供 `/usr/local/sbin/ai3399c-maskrom`（root 运行）。这台板子有两种进入 BootROM
USB 下载模式的方法，主机侧枚举结果完全一样（`USB\VID_2207&PID_330C`），但只有第一种
能用刷机工具：

```bash
ai3399c-maskrom status       # IDB 状态、备份、0xFF320300、USB-C OTG 状态
ai3399c-maskrom enter        # 【推荐】完整 MaskROM：备份并清零 eMMC IDB(LBA 64, 32KiB)，然后复位
ai3399c-maskrom restore-idb  # 未重启前把备份写回 IDB（撤销）
ai3399c-maskrom enter --reg  # 【受限】按 REC 键 / 写 0xEF08A53C 那条路，仅诊断用
ai3399c-maskrom arm | cancel # 寄存器方式：只写魔术字 / 恢复 BOOT_NORMAL(0x5242C300)
```

- **`enter`（soft，完整 MaskROM）**：等价于短接 SIM 卡座附近那两个测试点（eMMC CLK–GND）。
  清零 eMMC LBA 64 处的 IDB 后，BootROM 下次上电找不到合法引导，遍历完所有启动介质后回落
  到完整 MaskROM —— 此时 RKDevTool 的“下载Boot”/`rkdeveloptool db` 才能成功。
  原 32 KiB 会先备份到 `/boot/ai3399c-idb-backup.bin`（含 `.sha256`）；进入后板子无法再启动
  Linux，正常刷一次镜像（会重写 idbloader/IDB）即可恢复。
- **`enter --reg`（受限 MaskROM）**：写 `0xFF320300=0xEF08A53C`（与长按 REC 键上电效果相同，
  TPL 把控制权交还 BootROM）。能枚举成 2207:330c，但 RKDevTool 会在“下载Boot”的最后
  2 字节 CRC 块超时失败（日志 `Boot_VendorRequest ... Total(N*2048+2), Sended(N*2048)`，
  `err=121/79/31`），只能看设备、不能刷写——已实测并对照历史日志确认。
- 前提：先把 USB-C OTG（J13）接到主机；MaskROM 无串口无网络，退出靠断电重启或主机端
  刷写/复位。插着可启动的 TF 卡时 BootROM 可能优先从 TF 启动，不确定就先拔掉 TF 卡。

## 附：内置 Recovery 控制台（网页刷机）

镜像内置一个小型 initramfs 恢复台，独立于主系统运行：

```
build-armbian/armbian-files/different-files/ai3399-c/
├── bootfs/boot.cmd                      # 检测 /boot/recovery.flag → 启动 recovery initrd
├── recovery/init                        # PID 1：喂 MCU 看门狗、配网、启动 httpd
├── recovery/udhcpc.script               # DHCP 钩子（ifconfig ip netmask）
├── recovery/www/                        # 网页 + CGI（flash/status/reboot）
└── rootfs/usr/local/sbin/ai3399c-recovery
```

使用：

```bash
ai3399c-recovery status   # 查看 initrd / boot.cmd / flag 状态
ai3399c-recovery reboot   # 写入 recovery.flag 并立即重启进入恢复台
ai3399c-recovery off      # 移除 flag（下次正常进系统）
```

进入 recovery 后浏览器打开 `http://<板子IP>/`（DHCP，失败时静态 192.168.100.251/24）：
上传整盘 `.img` 或 `.img.gz`（可填 SHA256 流式校验），CGI 直接写入 `/dev/mmcblk0`；
页面按钮可“重启回系统（清 flag）”或“重启回恢复台”。recovery 自身持续喂 MCU 看门狗，
刷 3.7 GB 整盘镜像也不受 300 秒限制；实测上传完整版 892 MB `.img.gz`（sha256 一致，
写入 3,699,376,128 字节），uptime 跨过 588 秒且刷完可正常启动。

安全兜底：recovery 无法获得 IPv4 时会自动清除 `recovery.flag` 并重启回正常系统。
注意：recovery 文件放在 eMMC 的 `/boot` 分区，用 RKDevTool 整盘刷写其它镜像会覆盖它们；
U-Boot 损坏时仍需用 `ai3399c-maskrom`（或短接点）进 MaskROM 兜底。

## 附：TF 恢复卡（`ai3399c-recovery-tfcard.img.gz`）

把 144 MiB 的卡镜像写入 TF 卡（Etcher、`dd` 或板上 `gzip -dc ... | dd of=/dev/mmcblk1 bs=4M`）：

- **插卡上电 → 自动进入 recovery 网页控制台**（U-Boot 的 `boot_targets=mmc1 mmc0 ...` 先扫描 TF 卡，
  `mmc1` 即 TF；卡上 `/boot.scr` 直接加载卡里的 `/Image`、`/initrd.gz`、`/board.dtb` 启动恢复台）。
  eMMC 里是什么系统都不影响，页面显示启动来源“TF 恢复卡”，刷写目标仍是板载 eMMC。
- **拔卡上电 → 正常从 eMMC 启动**。
- 卡布局：`[0,16 MiB)` 为从成品镜像复制的引导区（idbloader/trust/U-Boot 原始偏移，eMMC 引导损坏时
  BootROM 可直接从卡启动）；MBR 分区表；分区 1 为 FAT32（卷标 `AI3399CREC`，16 MiB 起），
  根目录 `boot.scr`、`Image`、`initrd.gz`、`board.dtb`（8.3 文件名、Windows 可直接查看）。
- 恢复台通过 `ai3399c.bootsrc=tf` 内核参数识别 TF 模式。点“重启进入系统”时，`/cgi-bin/reboot?mode=system`
  会在 TF 卡上写 `SKIP` 跳过标记：TF 的 `boot.scr` 检测到 `/SKIP` 后先执行 `fatrm` 把该标记从卡上删除
  （一次性，不残留），再 `run bootcmd_mmc0` 启动 eMMC 系统（eMMC 启动失败则回落到卡上的恢复台）。
  因此即使 eMMC 里是旧镜像（没有清理服务），下次插卡上电仍会进入恢复台；新版 eMMC 系统里的
  `ai3399c-tfcard-unsetskip.service` 仅作为旧卡/旧 `boot.scr` 的兜底清理保留。也可以直接拔卡上电启动 eMMC。
- 限制：eMMC 里的 U-Boot/引导被刷坏时，是否能用卡启动取决于 BootROM 是否优先选择 SD（RK3399 卡上引导区
  已备好，理论可行）；无论如何短接点/`ai3399c-maskrom` 的 MaskROM 兜底仍然有效。

## 附：4G 模组（mini-PCIe，USB 模组 YUGA CLM920）

板子的 mini-PCIe 插槽只走 USB 2.0，4G 模组是 **USB 模组 YUGA CLM920（05c6:9025）**，
与 PCIe 控制器无关（PCIe PHY 在该板上不工作，官方 Android DTB 亦为 disabled）。接口分布：
interface 0=DIAG、1=ADB、2=Modem(PPP)、3=AT、4=RMNET/QMI。主线 Armbian 没有厂商 `rk-modem`
驱动，供电/复位脚默认无人驱动，模组默认不上电、`lsusb` 看不到。

参照官方 Android DTB 的 `rk-modem` 节点：

```
4G,vbat-gpio  = <&gpio1 3 GPIO_ACTIVE_HIGH>   # GPIO1_A3：模组供电
4G,reset-gpio = <&gpio1 2 GPIO_ACTIVE_HIGH>   # GPIO1_A2：复位（高有效）
```

镜像里新增：

| 内容 | 说明 |
|---|---|
| `/usr/local/sbin/ai3399c-4g-power` + `ai3399c-4g-power.service`（enabled） | 开机通过 GPIO sysfs 定位 `gpio1` 芯片基址，导出 line 3（vbat）与 line 2（reset）：reset 低 → vbat 高 → 1s 后 reset 高脉冲 1s → 拉低；随后最多等 20s 确认 USB 出现 `05c6`（未出现再补一次复位）。排在 `network-pre.target` 之前。 |
| `/etc/udev/rules.d/90-ai3399c-4g.rules` + `/usr/local/sbin/ai3399c-4g-bind` | 对 05c6:9025 的 USB 事件：① 设 `ID_MM_DEVICE_IGNORE=1` 让 ModemManager 不碰该模组（**实测 ModemManager 1.24 的 QMI 探测会让 CLM920 旧固件约 5–25 秒后 USB 复位掉线反复循环**，模组停用 MM 后长期稳定）；② 调 `option` 驱动 `new_id` 绑定接口 0–3 → `/dev/ttyUSB*`（Modem/PPP 口 + AT 口），接口 4 仍由 `qmi_wwan` 管（`wwan0`，PPP 路径不用它）。 |
| `/etc/ppp/peers/ai3399c-4g` + `/etc/chatscripts/ai3399c-4g-connect` + `/usr/local/sbin/ai3399c-4g` | 按域格官方 Linux 文档的 option + pppd 拨号路径：`ai3399c-4g status`（GPIO/USB/AT/PPP 状态，附带 ATI/CPIN/CSQ）、`ai3399c-4g power`（手动重新上电复位）、`ai3399c-4g at 'AT+CSQ'`（发 AT 指令）、`ai3399c-4g connect [APN]`（写 chat 脚本 `AT+CGDCONT=1,"IP","<APN>"` 后 `ATD*99***1#` 拨号，APN 保存到 `/etc/ai3399c-4g.conf`；移动 cmnet / 联通 3gnet / 电信 ctnet 等）、`ai3399c-4g disconnect`。日志 `/var/log/ai3399c-4g-ppp.log`。 |
| 预装软件包（工作流 chroot apt 安装进 rootfs） | `ppp`（pppd/chat）、`modemmanager` + `libqmi-utils`（`mmcli`/`qmicli` 诊断；MM 对该模组由 udev 规则忽略）。 |

实测（6.18.71）：服务执行后约 15–20 秒模组枚举；option 绑定后 `ttyUSB6`=Modem/PPP、`ttyUSB7`=AT；
`ATI` 返回 `Manufacturer: Yuga Co.,Ltd. / Model: CLM920_NC5 / Revision: CLM920_NC5-V1.4`，
`AT+CPIN?` 返回 `+CPIN: READY`；ModemManager 忽略该设备后模组不再周期性 USB 复位；
`ai3399c-4g connect` 能完成 ATE0 → `AT+CGDCONT` → `ATD*99***1#` 流程（本测试台无天线/未注册，
`AT+CSQ` 为 99，因此拨号在 ATD 处返回 ERROR，属预期；插好 SIM 及天线并填对 APN 后即可 ppp0 上网）。
