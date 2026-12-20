# openwrt-iphone-backup

[![CI](https://github.com/huangxiaotian0319/openwrt-iphone-backup/actions/workflows/ci.yml/badge.svg)](https://github.com/huangxiaotian0319/openwrt-iphone-backup/actions/workflows/ci.yml)

把 iPhone / iPad 的整机备份存到 OpenWrt / iStoreOS 路由器（NAS）的硬盘上，带一个 LuCI 管理页面：
看得到连接的设备、备份进度、已有的备份，可以定时备份、开关备份加密、推送通知。
备份格式与电脑上“访达 / iTunes”的本地备份相同，由 [libimobiledevice](https://libimobiledevice.org) 完成。

> **English summary.** Back up iPhones and iPads to a disk attached to an OpenWrt router. A small
> command-line tool written in ucode (`ibackup`) drives libimobiledevice's `idevicebackup2`; a LuCI page
> shows connected devices, live progress, existing backups and history, and offers pairing, incremental
> and full backups, backup encryption, a daily schedule and Bark notifications. Backups over USB work
> with the stock OpenWrt packages; backups over Wi-Fi need [netmuxd](https://github.com/jkcoxson/netmuxd),
> which this repository builds for musl. The page and the documentation are in Chinese.

![LuCI 页面](docs/luci.png)

截图来自测试沙箱：设备和数据都是模拟的，备份目录临时放在内存盘里，所以顶部有两条黄色提示。

## 能做什么

- **设备**：列出用数据线接在路由器上、或在同一 Wi-Fi 下的 iPhone / iPad：名称、型号、系统版本、电量、
  已用空间、是否开启备份加密、上次成功备份的时间。序列号只显示后四位。
- **配对**：在页面上完成“信任此电脑”。配对记录保存在闪存上，路由器重启后不用重新信任。
- **备份**：增量备份（只传有变化的文件）或完整备份，后台运行，关掉页面也不影响。
- **进度**：百分比、阶段、本次已写入的数据量、速度、预计剩余时间和工具的实时输出；可以随时取消，
  已经传完的文件会保留，下次接着传。
- **已有的备份**：设备名、型号、系统版本、备份时间、大小、是否加密、是否完整，可以删除。
  用其他工具（比如电脑上的 `idevicebackup2`）做的备份放进备份目录也能识别。
- **备份加密**：在页面上开启或关闭。密码由设备保管，路由器不保存。
- **定时备份**：每天定点备份所有已配对、当时连得上的设备，跳过最近已经备份过的。
- **通知**：备份开始、完成、失败时通过 [Bark](https://github.com/Finb/Bark) 推送到手机。
- **保护**：第一次备份前检查硬盘空间；设备离开或一直没人确认时自动放弃；同一时间只跑一个任务。

## 需要什么

- OpenWrt 22.03 及以后或 iStoreOS，带 LuCI（页面和命令行都用系统自带的 ucode，不需要 Python、Lua 或 Docker）。
- 软件包 `libimobiledevice-utils` 和 `usbmuxd`（安装包会通过系统软件源安装依赖）。
- 挂载在路由器上的硬盘。一台 iPhone 的备份通常有几十到上百 GB，不能放在路由器自身的闪存里。
- 一根数据线：第一次配对必须用数据线，之后才可以走 Wi-Fi。

## 安装

### 安装包（推荐）

从 [应用 Release](https://github.com/huangxiaotian0319/openwrt-iphone-backup/releases/latest) 下载对应的文件，按同一页 `SHA256SUMS` 核对后传到路由器。**只选一种格式**。以下以 0.2.0 为例：

| 路由器 | 命令 |
|---|---|
| iStoreOS 25.x、OpenWrt 25.12 等使用 apk 的系统 | `apk add --allow-untrusted /tmp/luci-app-iphone-backup-0.2.0.apk` |
| OpenWrt 24.10 等使用 opkg 的系统 | `opkg install /tmp/luci-app-iphone-backup_0.2.0_all.ipk` |

这是 OpenWrt 的软件包，不是手机应用。两个包都含命令行、LuCI 页面、启动脚本和系统升级保留清单。USB 备份工具由路由器软件源提供；可选的 [Wi-Fi 组件](#wi-fi-备份) 需要按 CPU 架构另选。

等当前任务结束再升级。旧脚本版可以直接安装新版包，不需要先卸载。配置、历史、配对、备份和已有的 netmuxd 会保留。若自定义过启动脚本，安装后请检查 `/etc/init.d/iphone-backup.apk-new` 并手动合并。安装完成后重新登录 LuCI，在“服务 → iPhone 备份”设置硬盘目录。

包管理器安装的版本请用 `apk del luci-app-iphone-backup` 或 `opkg remove luci-app-iphone-backup` 卸载。只撤销本程序的计划任务，不删除设置、配对、历史和硬盘备份。

### 从源码安装

在路由器上：

```sh
cd /tmp
wget -O ib.tar.gz https://github.com/huangxiaotian0319/openwrt-iphone-backup/archive/refs/heads/main.tar.gz
tar -xzf ib.tar.gz && cd openwrt-iphone-backup-main
sh install.sh --dir /mnt/你的硬盘/iphone-backup
```

装完后重新登录 LuCI，在“服务 → iPhone 备份”。重复运行 `install.sh` 就是更新，设置、配对记录、历史和备份都会保留。
卸载：`sh uninstall.sh`（加 `--purge` 连设置和历史一起删；硬盘上的备份和配对记录不会被动）。

## 第一次使用

1. 用数据线把 iPhone 接到路由器的 USB 口，解锁屏幕。
2. 手机上弹出“要信任此电脑吗？”，点“信任”并输入锁屏密码。
3. 页面上这台设备的状态变成“可以备份”（没变的话点一下“配对”），点“立即备份”。
4. iOS 16.1 及以后，每次由电脑发起备份时，设备都可能要求再输入一次锁屏密码，输入后备份才真正开始。
   页面在等待期间会提示这一点。

第一次备份要传全部数据，时间取决于数据量和 USB 速度；之后的增量备份快得多。

## Wi-Fi 备份

Wi-Fi 备份需要 netmuxd：它在局域网里发现已配对的设备，让 libimobiledevice 的工具能连上去。
**官方发布的 netmuxd 二进制在大多数 OpenWrt 路由器上无法运行**：它依赖 glibc（OpenWrt 用的是 musl），
x86_64 版还要求 CPU 支持 AVX（赛扬 J/N 系列、凌动都不支持，会直接报 `Illegal instruction`）。
本仓库的 [netmuxd 工作流](.github/workflows/netmuxd.yml)从上游源码原样编译出静态链接 musl 的版本，
放在 [Releases](https://github.com/huangxiaotian0319/openwrt-iphone-backup/releases) 里：

```sh
wget -O /tmp/netmuxd https://github.com/huangxiaotian0319/openwrt-iphone-backup/releases/download/netmuxd-v0.4.4/netmuxd-x86_64-linux-musl
sh install.sh --netmuxd /tmp/netmuxd        # ARM64 路由器用 netmuxd-aarch64-linux-musl
```

另外还要满足两点：

- 设备先用数据线配对过一次（见上）。
- 设备上开启了“无线同步”。libimobiledevice 的工具没有这个开关，需要用电脑打开一次：Mac 的访达里选中这台
  iPhone，勾选“在 Wi-Fi 下显示这台 iPhone”；Windows 用 iTunes 或“Apple 设备”app 里的同名选项。

之后设备和路由器在同一个局域网时会出现在页面上，连接方式显示为 Wi-Fi。同时插着数据线时优先走数据线。

## 备份加密

**从 0.1.x 升级注意**：旧版可能没有把输入的密码正确交给设备。如果曾用旧版开启备份加密，请先用可信工具确认已有备份的恢复凭据，不要急于覆盖唯一备份。升级本身不会改动设备的加密设置或已有备份。

建议开启：加密的备份才包含健康数据、钥匙串（已保存的密码）和 Wi-Fi 密码，而且硬盘上的文件无法被直接读取。
在页面上点“开启加密”，设两遍密码，再到设备上输入锁屏密码确认。

- 密码由设备保管，路由器不保存，也不会出现在命令行参数、日志或历史里。
- **忘记密码就无法恢复这份备份**，而且只能在设备上“还原所有设置”才能重设密码。
- 开启后的第一次备份会重新传输全部数据。

## 定时备份与通知

在页面的“设置”里打开“每天自动备份”并选时间。到点时，所有已配对、连着数据线或在同一 Wi-Fi 下、
且超过“最短间隔”没有成功备份过的设备会依次备份。

由于 iOS 可能要求在设备上输入锁屏密码，定时备份不一定能无人值守地完成：没有人确认时，任务会在“没有进展时放弃”
设定的时间后停止，并记为失败。填了 Bark 地址并打开“备份开始时也通知”的话，开始时手机会收到提醒。

## 命令行

页面上的每个按钮都对应一条命令，输出是 JSON：

```sh
ibackup status                         # 设备、任务、已有备份、历史、设置
ibackup pair <UDID>                    # 配对
ibackup backup <UDID> [--full]         # 开始备份（后台）
ibackup cancel                         # 停止当前任务
BACKUP_PASSWORD=密码 ibackup encryption <UDID> on|off
ibackup size <UDID>                    # 统计备份大小
ibackup delete <UDID> --yes            # 删除备份
ibackup set dir=/mnt/disk/iphone-backup auto=true hour=3 minute=30 bark_url=https://api.day.app/你的Key
ibackup log                            # 当前或上一次任务的完整输出
```

## 恢复备份

页面上没有“恢复”按钮：恢复会覆盖设备上的数据，这里只提供命令，请确认后自己执行。

- 在路由器上（设备用数据线连接）：`idevicebackup2 -u <UDID> restore --system --settings /mnt/你的硬盘/iphone-backup`
- 或者把备份目录里以设备标识命名的那个文件夹拷到 Mac 的 `~/Library/Application Support/MobileSync/Backup/`，
  然后在访达里“恢复备份”。

## 文件位置

| 路径 | 内容 |
|---|---|
| `/opt/iphone-backup/ibackup` | 程序（`/usr/bin/ibackup` 是指向它的链接） |
| `/opt/iphone-backup/config.json`、`history.jsonl` | 设置、历史记录 |
| `/etc/lockdown/` | usbmuxd 的配对记录（相当于设备的访问凭据）；`/var/lib/lockdown` 链接到这里 |
| `<备份目录>/<设备标识>/` | 备份本身，每台设备一份 |
| `<备份目录>/.ibackup/` | 每份备份的统计信息和最近 10 次任务的日志 |
| `/tmp/iphone-backup/` | 运行中的任务状态（内存，重启即清空） |

## 验证情况与已知限制

- **还没有用真实设备完整跑完一次备份。** 真实设备（iPhone 16 Pro Max，iOS 27.3）上已验证：配对、设备信息、
  拔掉数据线后经 netmuxd 在 Wi-Fi 下被发现、备份握手直到设备提示输入锁屏密码。其余已验证的部分：命令行的主要逻辑（用模拟的
  libimobiledevice 工具，按真实工具的输出格式编写）；LuCI 页面在真实路由器上经 rpcd 调用命令行的整条链路
  （同样接模拟工具）；真实路由器上的安装、配对记录持久化和真实工具的调用（没有设备连接时）。
  真实设备上的提示文字和错误信息可能与模拟的不完全一致，欢迎提 issue。
- 每台设备只保留一份备份（与访达 / iTunes 相同），没有历史版本。
- 本仓库编译的 netmuxd 已在一台赛扬 J4125 的 iStoreOS 路由器上验证：能启动（官方二进制在同一台机器上报
  `Illegal instruction`），监听 mDNS 和本地端口，libimobiledevice 的工具能通过它查询设备。它发现真实设备并经
  Wi-Fi 完成备份这一步还没有验证。
- 备份加密的开关依赖设备端的行为，同样没有在真实设备上验证。
- 进度百分比来自设备自己的估计，第一次备份时前期可能长时间停在较小的数字。
- 页面和提示都是中文。

## 排错

| 现象 | 处理 |
|---|---|
| 页面上没有设备 | 换一根能传数据的线；解锁屏幕；路由器上 `idevice_id -l` 应输出设备标识；`/etc/init.d/usbmuxd restart` |
| 一直提示“信任” | 在设备上点“信任”并输入密码后，点页面上的“配对”；点过“不信任”的话重新插拔数据线 |
| 备份一直停在“等待设备开始” | 设备上有密码输入框在等你；锁屏状态下看不到，先解锁 |
| 备份失败，提示空间不足 | 备份目录所在的硬盘满了；删掉不需要的备份或换更大的盘 |
| 重启后要重新信任 | 页面顶部会提示配对记录没有持久化：重新运行 `install.sh` |
| Wi-Fi 下看不到设备 | 是否装了 netmuxd（页面顶部有状态）；设备是否开启了无线同步；设备和路由器是否在同一网段 |

完整输出：`ibackup log`，以及 `<备份目录>/.ibackup/logs/`。

## 开发与测试

```sh
ucode tests/test.uc      # 在 OpenWrt 上运行（或 OpenWrt rootfs 容器里，见 .github/workflows/ci.yml）
sh tests/package.sh      # 在隔离环境中模拟迁移、升级、卸载及重新安装
sh packaging/build.sh ipk
python3 tests/check-ipk.py dist/*.ipk
docker run --rm --network none -v "$PWD:/w" -w /w alpine:3.23 sh packaging/build.sh apk
```

发行版使用 `vX.Y.Z` 标签，版本必须与 `ibackup` 和本项目的 `CHANGELOG.md` 一致。发行工作流会生成两个安装包和 `SHA256SUMS`，不会改动独立的 `netmuxd-v*` 版本。

`tests/fake/` 是 libimobiledevice 工具的替身，由一个目录描述“世界”（连接了哪些设备、是否已信任、下一次备份
成功还是失败）。测试用真实的 `ibackup` 命令跑完整流程，不需要设备。

## 许可

本仓库的代码以 [MIT 许可证](LICENSE)发布。运行时调用的 libimobiledevice、usbmuxd（LGPL / GPL）来自 OpenWrt 软件源；
Releases 里的 netmuxd 是上游项目（LGPL-2.1-only）未经修改的构建，源码见对应的上游标签。
