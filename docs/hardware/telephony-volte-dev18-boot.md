# dev18 VoLTE 开机自启修复（init service 生命周期）

> 日期：2026-12-24　设备：BlackBerry Classic SQC100-4（SD-only dev18）
> SIM：中国电信 46011　上游文档：`telephony-volte-dev17.md`（dev17 的手工修复）
> 结论：**开机自动拉起，呼入呼出均正常**。VoLTE 用户态 IMS 栈在 init 拉起的路径下
> 注册成功，守护进程不再被 init 清理掉。

---

## 一、问题：dev18 刷完电话完全不通

dev18 部署到实机后，**呼入和呼出都失效**。表面上与之前多次遇到的"4455/22 通道抖动"
相似，实际是三个独立缺陷叠在一起。

先确认固化的状态，避免误判方向：

| 检查项 | 结果 |
|---|---|
| `5341592`（imsd tcp_watch 双分支，12-21） | `git merge-base --is-ancestor 5341592 HEAD` → **是 HEAD 的祖先**，在源码里 |
| `6d98311`（dev17 修复固化，12-23 19:44） | 已含 `ims-up.rc` / `ims-up.sh` / 预编译 `imsd`+`qmi-query` / `q20-ril.c` DIAL 兜底 / Dialer dexspeed / 开机开移动数据 |
| 设备端 `/vendor/bin/imsd` sha256 | `2bb2429085638d23966572c673f5e580ec4fae96ba0bf8fdfce2625a91fa9ddd`，与源码树预编译件**逐字节一致** |
| 设备端 `ims-up.rc` / `ims-up.sh` | 都在 vendor.img 里（`debugfs` 确认 `etc/init/ims-up.rc` inode 278） |

**结论：固化和镜像都没有丢东西。** dev17 能用、dev18 不能用的差别在于：
dev17 的修复只**手工在设备上跑过**（`/data/local/tmp/imsd` 等残留即证据），从未由
init 真正拉起；dev18 走 `on property:sys.boot_completed=1` 自动路径，是第一次。

## 二、根因

### 根因 1：init 没有 service 级 stdout/stderr 关键字

Android 11 的 init 已移除 service 级的 `stdout`/`stderr`，只有 `console`
（`system/core/init/service_parser.cpp` 的 `GetParserMap`）。原 `ims-up.rc` 写了这两行：

```
E init : /vendor/etc/init/ims-up.rc: 12: Invalid keyword 'stdout'
E init : /vendor/etc/init/ims-up.rc: 13: Invalid keyword 'stderr'
```

init 丢弃了这两行 → stdout/stderr 的重定向目标**从未被创建** → `ims-up.log` 根本不存在
→ **每一次失败都不可见**。这是前几轮排查毫无进展的直接原因。

> 教训：先确认日志文件存在，再看日志内容。Android 11 的 init 关键字集要查源码，
> 不能凭印象（`stdout`/`stderr`、`out`/`err` 都猜错过）。

### 根因 2：init 清理 service 时按 cgroup 成员身份杀进程，setsid 无效

```
I init : Service 'ims-up' (pid 1225) exited with status 0 oneshot service took 14.493000 seconds
I init : Sending signal 9 to service 'ims-up' (pid 1225) process group...
W init : Killed 2 additional processes from a oneshot process group for service 'ims-up'.
```

`system/core/libprocessgroup/processgroup.cpp` 的 `DoKillProcessGroupOnce` 读的是
service cgroup 的 `cgroup.procs`，**把里面每个 pid 都杀掉**，与进程的 pgid/session 无关
（`kill(-pgid)` 只是其中一条路径，另一条是逐个 `kill(pid)`）。

**所以 `setsid` 救不了**：子进程换了 session 和进程组，仍在同一个 cgroup 里。
`exec` 动作也一样——`do_exec` 内部同样是 `MakeTemporaryOneshotService`，照样被杀。

### 根因 3：脚本第 5 步的注册检查永远失败

脚本用 `imsd -X status -u $MOD/imsd.sock` 查注册状态，但 imsd 是以 `-O 1001` 启动的
（让 rild 能以 AID_RADIO 连它），**该模式下 imsd 根本不创建 unix socket**，客户端只会回
`no_daemon`。于是脚本空等 90 秒才退出，正好给 init 清理进程组的时间窗口。

## 三、修复（6 个 commit）

| commit | 改动 |
|---|---|
| `404f3cb` | `stdout`/`stderr` → `out`/`err`；`nohup` → `setsid`；seclabel → su 域（**首版，out/err 仍是错的**） |
| `539e5c0` | 改为"脚本自己重定向"（init 传日志路径作参数）；`pidof` 取真实 pid；按名清理残留进程使其幂等；su 域 |
| `3e5767d` | service → **exec 动作**（不进 service cgroup） |
| `16a98bc` | **uncgroup**：把守护进程移出 service cgroup；第 5 步改读 `imsd.log`；清理 rmnet1 陈旧 IPv6 地址 |
| `78319bf` | **构建侧**：让 Android 11 的设备树（含 telephony/）随构建自动安装，修复从此进入每一个镜像（见第六节） |
| `bb49aaf` `21cf020` | **上游审计**：改用上游 `install-device-tree.sh` 的 `BB2DROID_DEVICE_TREE` 实现（重复造轮子已回退），并恢复上游丢失一半的 GPU 提示语。审计后该文件与上游只剩注释差异 |

最终形态：

```rc
on property:sys.boot_completed=1
    exec /system/bin/sh /vendor/bin/ims-up.sh /data/local/modem/ims-up.log
```

```sh
# runbg: setsid + 真实 pid + 移出 cgroup
setsid "$@" >"$lf" 2>&1 </dev/null &
sp=$!
_name=$(basename "$1")
sleep 1
cpid=$(pidof "$_name" 2>/dev/null | tr " " "\n" | sort -n | tail -1)
[ -n "$cpid" ] || cpid=$sp
echo "$cpid" >"$pf"
uncgroup "$cpid"          # echo $pid > /acct/cgroup.procs

# uncgroup: init 按 cgroup 成员身份杀，setsid 改不了 cgroup，只能自己移出去
uncgroup() {
    for _p in ${1:-}; do
        [ -n "$_p" ] || continue
        for _cg in /acct/cgroup.procs /dev/cpuctl/cgroup.procs /dev/memcg/cgroup.procs; do
            [ -w "$_cg" ] || continue
            if echo "$_p" > "$_cg" 2>/dev/null; then
                echo "   moved pid $_p out of the service cgroup ($_cg)"
                break
            fi
        done
    done
}
```

要点说明：

1. **init 只有 `console`**：Android 11 移除了 service 级 `stdout`/`stderr`。
   init 把日志路径作为**参数**传给脚本，脚本自己 `exec >>"$LOGF" 2>&1`。
   用普通重定向而非 `>(tee)`：`/system/bin/sh` 是 mksh，没有进程替换。
2. **`setsid` 让守护进程独立 session/进程组**，但**必须再移出 cgroup** 才真正安全。
   `setsid` 会 fork，`$!` 是包装进程的 pid；真子进程立刻被 init 收养（PPID 1），
   父子链读不到，因此用 `pidof` 按名取 pid（多个同名取最大，即最新启动的那个）。
3. **脚本必须幂等**：pid 文件可能陈旧（写错的 pid，或重启后被复用），旧 imsd 会占住
   rmnet1 的 IMS PDP，导致下一轮 `FAIL: no control channel brought up the IMS PDP`。
   故增加 `killname`，按名清掉残留的 `imsd`/`qmi-query`。
4. **第 5 步读 `imsd.log`**：`-O 1001` 模式下没有 unix socket，status 客户端连不上。
   `imsd.log` 里有 `registration state=registered`。
5. **清理 rmnet1 上的陈旧 IPv6 地址**：每次向 modem 申请 IMS PDP 都会新增一个 IPv6
   地址，旧地址带着各自的 /64 路由留在接口上，内核可能挑中旧地址作源地址，
   P-CSCF 的应答走错路由 → `answer stage=protected status=none`（32 秒无应答），
   尽管 P-CSCF ping 得通。脚本在注册前删掉非当前地址。

## 四、验证（实机）

**手工跑（模拟 init 的 exec 语义）**：

```
== ims-up.sh started at Thu Dec 24 12:08:56 CST 2026 ==
== 1. probe DMUX control channel and start IMS PDP (rmnet1, profile 2, APN ims)
   moved pid 4060 out of the service cgroup (/acct/cgroup.procs)
   data channel=/dev/smdcntl1, env STATE=up
== 2. pick a different QMI channel for imsd
   imsd control channel=/dev/smdcntl2
== 3. IPv6 routes (table legacy_system and main)
   240e:573:38c0:15ee::/64 via 240e:573:38c0:15ee:1436:6cfb:f26:bb67 on rmnet1
== 4. imsd (IPv6, -O 1001 so rild can connect as AID_RADIO)
   moved pid 4088 out of the service cgroup (/acct/cgroup.procs)
   imsd running, pid 4088
== 5. VoLTE registered (data=/dev/smdcntl1, imsd=/dev/smdcntl2)
```

脚本退出 30 秒后：

```
root  4060  1  qmi-query     cgroup: 2:cpuacct:/     <- 根组，已脱离 init 的 service cgroup
root  4088  1  imsd          cgroup: 2:cpuacct:/
IMSD registration state=registered reason=none
```

**重启后由 init 自动拉起**（12:21:23）：

```
== ims-up.sh started at Thu Dec 24 12:21:23 CST 2026 ==
...
== 5. VoLTE registered (data=/dev/smdcntl1, imsd=/dev/smdcntl2)

I init : Service 'exec 22 (/system/bin/sh /vendor/bin/ims-up.sh ...)' (pid 1147)
         exited with status 0 waiting took 11.875000 seconds
I init : Sending signal 9 to service 'exec 22 (...)' process group...
```

init 仍发了 SIGKILL（它对每个 service/exec 的固定行为），但**不再有
"Killed 2 additional processes"**——守护进程已移出 cgroup，清理打不到它们，
开机后进程仍在（PPID 1）且注册成功。

**用户实测：呼入、呼出均正常。**

## 五、经验

1. **"设备上能跑"不等于"源码里正确"**。固化的价值不在于把脚本搬进仓库，而在于
   **让 init 真正跑一遍**。dev17 的手工验证绕过了 init 的 service 生命周期，
   三个潜伏缺陷就藏到 dev18 才暴露。固化时必须包含**开机自动路径的实机验证**。
2. **故障不可见是最贵的**。日志文件没被创建，前几轮完全看不到 ims-up 的任何输出。
   任何 init service 都要保证日志落地，且验证时**先确认日志文件存在**。
3. **init 的 service 清理按 cgroup，不按进程组**。`setsid` / `exec` 都躲不掉，
   唯一的办法是自己写 `cgroup.procs` 把进程移出去。
4. **"启动失败"要区分"检测失败"**。setsid 之后 pid 记错，脚本报
   `FAILED to start imsd` 而 imsd 实际已注册成功——误报会把排查引向错误方向。
5. **状态查询要走守护进程实际暴露的接口**。`-O 1001` 下没有 unix socket，
   读日志比问客户端可靠。

## 六、构建侧：让修复进入每一个镜像（commit 78319bf）

上面的修复都在 `devices/classic/android-11/device/telephony/` 里。但**镜像不会自动带上
它们**，原因是一条独立于 VoLTE 的构建缺陷：

`android/build/flavour.py` 写着设备树由 `install-device-tree.sh` 安装，"BB2DROID_DEVICE_TREE
of install-device-tree.sh"；而 `android/install-device-tree.sh` 里**根本没有这个变量**，
`TREE_SRC` 硬编码为 `devices/classic/android/device`。本项目构建 Android 11 用的是
`devices/classic/android-11/device`（含 telephony/ 与 VoLTE 栈的那棵树），它**从来没有被
自动安装过**——那些文件一直是手工拷进源码树的。

手工拷贝撑不过下一次安装：脚本每次都会 `rm -rf "$DEST"` 再重写目标目录，而 telephony 的
文件不在它拷贝的那棵树里，于是**下一次安装就把它们悄悄丢了**。dev18 就是这样丢掉了
VoLTE 开机自启修复的（所以修完还得在设备上再手工来一遍）。

修复：`install-device-tree.sh` 改为认 `BB2DROID_DEVICE_TREE`：

```sh
TREE_SRC="$REPO/${BB2DROID_DEVICE_TREE:-devices/classic/android/device}"
```

Android 11 的构建带上 `BB2DROID_DEVICE_TREE=devices/classic/android-11/device` 后，
telephony 目录随设备树一起从仓库安装：

```
$ cp -R devices/classic/android-11/device/. <dest>/
$ ls <dest>/telephony/
hosttest/  ims-up.rc  ims-up.sh  imsd  init.q20.telephony.rc  qmi-query
ril-dev.prop  sepolicy/  telephony.prop
```

（`ims-up.sh` 9939 字节、含 setsid；`ims-up.rc` 1989 字节、含 exec 动作——都是修复后的版本。）

**结论：此后每次构建都会带上修复，不再需要手工干预。**

## 七、回归验证清单（下次更新后照此跑一遍）

每次出新的镜像后跑这一套，确认 VoLTE 开机自启没退化。全部通过才算合格。

| # | 步骤 | 期望结果 | 判定依据 |
|---|---|---|---|
| V1 | 刷入镜像后重启手机，等待 Android 起来 | `adb devices` 出现 `Q20LINEAGE device` | — |
| V2 | 等待 `sys.boot_completed=1` 后再等 60 秒 | `getprop sys.boot_completed` = 1 | — |
| V3 | 查 init 是否自动拉起 | `ims-up.log` 存在，且首行是 `== ims-up.sh started at ...` | **日志文件必须存在**；不存在说明 init 没解析到 rc 或关键字又写错了 |
| V4 | 查脚本是否跑完全部 5 步 | 日志含 `== 5. VoLTE registered (data=..., imsd=...)` | 停在第 4 步说明注册检查失败 |
| V5 | 查守护进程是否存活 | `ps -A \| grep -E "imsd\|qmi-query"` 两个都在，PPID 为 1 | init 仍会发 SIGKILL（正常），只有 cgroup 移出才活得下来 |
| V6 | 查守护进程的 cgroup | 两个进程的 `/proc/<pid>/cgroup` 都是 `cpuacct:/`（**根组**，不是 `uid_0/pid_<n>`） | 在 `uid_0/pid_*` 里 = 还在 init 的 service cgroup，下次启动会被杀 |
| V7 | 查注册状态 | `imsd.log` 里有 `registration state=registered` | — |
| V8 | **实拨** | 呼出能接通、对方能听到；对方拨入能响铃并接听 | 唯一不可替代的判据，前面全绿也不代表通话可用 |
| V9 | 重启一次再验 V3–V7 | 全部仍然通过 | 排练"手动跑一次"与"开机自动跑"的差异 |

一键采集（V3–V7）：

```sh
adb root
adb shell 'cat /data/local/modem/ims-up.log'          # V3 V4
adb shell 'ps -A | grep -E "imsd|qmi-query"'           # V5
adb shell 'for p in $(pidof imsd qmi-query); do echo -n "pid $p: "; \
          grep cpuacct /proc/$p/cgroup; done'          # V6
adb shell 'grep "registration state=" /data/local/modem/imsd.log | tail -2'   # V7
```

**V6 是本次最关键的一条**：其余各步全绿但守护进程仍在 `uid_0/pid_*` 组里的话，
本次启动仍然能通话，**下一次启动就会死**——dev18 就是这样"看着正常、实际不可用"。

### 上游审计：最终用的是上游的实现

按项目约定（"谁的实现策略更好就用谁的，不搞本地修改优先"），这批改动与
`origin/main` 逐条比对后，发现**上游早已实现了 `BB2DROID_DEVICE_TREE`**：

```
TREE_SRC=${BB2DROID_DEVICE_TREE:-$REPO/devices/classic/android/device}
```

本 fork 的副本是硬编码的，于是 Android 11 那棵树（含 telephony/）从来没被自动安装，
文件一直靠手工 cp，而脚本每次 `rm -rf` 目标目录再重写——**手工拷贝撑不过下一次安装**，
这就是 dev18 丢掉修复的机制。

第一次提交（`78319bf`）是自己写了一份等价实现，属于重复造轮子；审计后改为直接采用上游
的写法（`bb49aaf`），代码逻辑与上游完全一致，本 fork 只在注释里说明这个变量对自己的意义
（Android 11 的树带 VoLTE 栈，缺了这个变量镜像就会丢掉开机自启修复）。

审计还发现本 fork 的副本**丢了上游 GPU 提示语的一半信息**：上游说"An Android 11 image then
uses the GPU only when the installer put the driver into the phone's firmware area"，
少了这半句，提示对 Android 11 镜像就是错的。已恢复（`21cf020`）。

审计后 `android/install-device-tree.sh` 与上游的差异**只剩注释**。

### 附：BB10（QNX）侧的同类坑 —— 刷机与切换时踩到的

刷 dev19 时在 BB10 侧遇到的问题，与 Android 侧那批是同一类（**某个环境里你以为存在的命令，
其实不存在**）：

| 坑 | 现象 | 正解 |
|---|---|---|
| QNX 没有 `printf` | `printf: cannot execute`（rc=126），而 `command -v printf` 会返回成功 | 用 ksh 内建 `print -r -- "..."` |
| QNX 的 `date -t` 返回空 | nonce 变成 `7777702.` → serve 报 `malformed nonce` | epoch 取**主机**的时间；serve 只拒绝超过 120 秒或早于自身启动的请求 |
| PPS request 对象会累积 | 每次发请求，serve 先收到上一次的残留（旧 nonce）→ 一条 `malformed nonce` 噪声 | 判定成功要看 `Start Android confirmed in the app`，**不要把 malformed 当失败** |
| request 文件权限 | `root:dev16 0620`，devuser 的 shell 用 `>` 写不进去 | 经 `/base/bin/__root` 写（wrapper 本来就走它） |
| app 路径要求手机解锁 | `go stopped: the phone is locked (screenLocked)`，请求被安全检查拒掉 | 这是设备端的设计，不是 bug；发请求前确认 `lock: notLocked` |
| 排练后 serve 会退出 | serve.pid 变成陈旧的，`pidin` 里没有进程 → 请求写进去没人读 | `sh -c 'sh boot-chooser.sh serve >> boot.log 2>&1 &'` 重新拉起（QNX 无 nohup，`&` 在 `sh -c` 里可用） |
| QNX 的 ksh 不接受某些 `&` 位置 | `syntax error: ';' unexpected` | 后台任务一律包在 `sh -c '... &'` 里 |

**教训（与 Android 侧同源）**：`command -v` 返回成功不代表命令能执行（QNX 与 Android 都有这个
陷阱）；在一个环境里手工跑通，不代表脚本在另一个环境里能跑——**每个环境都要单独验证它真正
需要的那几个命令**。

## 八、遗留

| 事项 | 说明 |
|---|---|
| `ro.com.android.mobiledata=true` 未落进 system.img | `PRODUCT_SYSTEM_PROPERTIES` 里声明了，但产物 build.prop 里没有。`ims-up.sh` 不依赖它（脚本自己 `settings put global mobile_data 1` + `svc data enable`），只影响 framework 侧"移动数据"开关的显示默认值 |
| `IMS subscribe status=403 forbidden` | IMS 事件订阅被拒，注册本身成功。与呼入呼出无关（电信 IMS 的 SUBSCRIBE 权限），待查 |
| 本地 main 领先 origin 199 个提交 | 本轮 4 个 commit 未推送到上游，按项目约定（谁的实现好就用谁的）待审计后同步 |
| vendor.img | dev18 的 vendor.img 是修复前的版本；用修复版重新编译后，设备树由仓库自动安装（见第六节），镜像里带修复 |
