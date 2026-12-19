# dev14 部署与回退操作手册（SOP）

**版本**：0.1.0-dev14 · **适用设备**：BlackBerry Classic（SQC100-1）· **适用系统**：BB10 10.3.3.3216（已 AutoRoot）· **更新**：2026-12-19

## 1. 目的

记录刷机后把 bb2droid 0.1.0-dev14 重新部署到设备的标准操作，覆盖前置检查、安装、启动、日常切换与回退，供现场照做与版本存档使用。

## 2. 适用范围

- 手机已刷回官方 autoload 或需要重装 dev14。
- Android 运行在 microSD 卡上，通过手机写入，卡留在机内。
- 安装器在电脑上以 USB 连接手机操作。

## 3. 前置条件（逐项确认）

| 项 | 要求 | 不满足时 |
|---|---|---|
| 机型/系统 | BlackBerry Classic SQC100-1，BB10 10.3.3.3216 | 本流程不适用 |
| root | 已 AutoRoot | 刷官方包后 root 丢失，须重新 AutoRoot |
| 连接 | USB 连接电脑，BB10 已启动、已解锁 | 重新插线、解锁 |
| 开发模式 | 打开 | 打开 Development Mode |
| SSH key | 配到 `~/.config/bb2droid/config`：`login_user=devuser`、`root_helper=/base/bin/__root` | 用 `bb2droid guided` 引导配置 |
| 存储 | microSD 卡在手机内 | 插回卡 |
| 产物 | `release-dev14/`（由 `release-dev14.tar.gz` 解压，含 `release.json`、`boot.bundle`、`boot-chooser.sh`、`system.img`、`vendor.img`） | 从 GitHub Release 下载 |

> 说明：开发模式的 sshd 禁止 root 直连，安装器以 `devuser` 登录并经 `/base/bin/__root` 取 root shell。

## 4. 流程图

```mermaid
flowchart TD
    A[前置检查: BB10 + root + USB + 解锁] --> B[准备产物: 解压 tar.gz]
    B --> C{安装方式}
    C -->|推荐: 一步到位| D["bb2droid go --release release-dev14 --flavour dev"]
    C -->|分步可审计| E["bb2droid install --release release-dev14 --flavour dev"]
    D --> F[输入两个短语确认]
    E --> F
    F --> G[演练 rehearsal]
    G --> H[武装 armed 0 到 1]
    H --> I[启动 Android: 重启倒计时 10s / app 点 start]
```

## 5. 操作步骤

### 5.1 一步到位（推荐）

```bash
cd <工程目录>
python installer/bb2droid go --release release-dev14 --flavour dev
```

`go` 依次完成：安装 → 等待重启 → 演练一次 → 演练通过后自动武装 → 启动 Android 并等待。途中按屏幕提示**原样**输入两个确认短语：

- dev 短语：`open to anyone with a cable`
- 卡片短语：`erase card <N> MiB`（N 按屏幕实际显示）

中断后重跑同一命令会从手机当前状态继续，不会重头开始。

### 5.2 分步安装（可审计，与 dev14 实测相同）

```bash
python installer/bb2droid install --release release-dev14 --flavour dev
```

安装器先校验 `release.json` 清单、只读检查手机，再放置 boot chooser 与工具、写卡、安装 Boot Chooser app。装完 chooser 回到演练模式（`armed=0`），随后：

1. 在 BB10 主屏打开 **Boot Chooser** app，执行一次演练（rehearse）。
2. 演练通过后武装：
   ```sh
   sh /var/addons/bb2droid/data/boot-chooser.sh set armed 1
   ```
3. 重启后有 10 秒倒计时自动进 Android；或在 app 内点 start。

### 5.3 从 fix3 升级 / 只更新 boot

安装器自动增量：从 fix3 升 dev14 实际只更新 `boot.bundle` + `boot-chooser.sh`，卡上 system/vendor 分区不变（dev14 实测约 2 分钟）。若卡被格式化过，`install` 会重写整张卡。

## 6. 判定标准（验收检查点）

| 检查点 | 通过标准 |
|---|---|
| 安装退出码 | `exit code=0`，日志出现 `Installed release 0.1.0-dev14 (dev)` |
| 蜂窝注册 | SIM READY · 中国电信 46011 · LTE |
| 数据上网 | rmnet0 开机自动建链，`ping 223.5.5.5` 零丢包 |
| 启动方式 | 重启 10 秒倒计时进入 Android，或 app 可正常 start |
| 日志 | `~/.config/bb2droid/logs/install-<时间>.log` 留存 |

## 7. 日常切换与回退

```bash
# 留在 BB10（取消武装）
sh /var/addons/bb2droid/data/boot-chooser.sh set armed 0
# 或 disable
sh /var/addons/bb2droid/data/boot-chooser.sh disable

# 完全卸载（按手机上的 manifest 删除，不动其它文件）
python installer/bb2droid uninstall

# 查看手机当前状态 / 收集日志
python installer/bb2droid status
python installer/bb2droid logs --collect
```

## 8. 关键陷阱

- Android 首启弹「格式化 SD 卡」→ **一律拒绝**，否则卡上分区被清。
- `armed=1` 时 chooser 的 `go` 是**真实发射**（真的移交进 Android），不是演练；只有 `armed=0` 才是 rehearsal。
- 安装器只认 `release-dev14` 目录内的 `release.json` 清单，产物不要改文件名。
- 刷回官方 autoload 后 root 丢失，必须先重新 AutoRoot，否则安装器连不上 root shell。
- 开发模式 sshd `DenyUsers=root`，root SSH 直连不可用，必须走 `devuser` + root helper。

## 9. 记录表单

- 安装成功日志样例：`C:\Users\pc\.config\bb2droid\logs\install-20261219-192209.log`（dev14 2026-12-19 实测）。
- 每次安装保留 `install-<时间>.log`；复现问题时另存 `bb2droid logs --collect` 输出。
- 版本与实测指标见 `release-notes-dev14.md`。
