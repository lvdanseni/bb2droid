# dev17 中国电信 VoLTE 呼入/呼出修复存档（可复现）

> 日期：2026-12-23　设备：BlackBerry Classic SQC100-4（v4 root ROM，SD-only dev17）
> SIM：中国电信 46011，本机号 +8617367160093，USIM（ISIM 无）
> 结论：**呼入、呼出均正常**；VoLTE 用户态 IMS 栈注册成功，RIL IMS 拨号/来电链路打通。

---

## 一、现象与测试结果（修复前）

| 用例 | 前置条件 | 实际结果 | 关键日志 |
|---|---|---|---|
| APN/数据 | 开机默认 APN `ctlte`，`mobile_data=0` | `mDataConnectionState=-1`，`rmnet0` DOWN | `DCT-C-0: trySetupData ... Data disallowed, reasons: DATA_DISABLED` |
| 呼出 | `IN_SERVICE` LTE、Dialer 已装 | 拨号后停在 DIALING，约 5 s 报失败，15 s 后挂断 | `Q20RIL: calls: 1 (id:state 1:4)` → `request svc=9 msg=0x0020 failed rc=-110` → `dial: refused by the modem` |
| 呼入 | 另一部手机拨打 17367160093 | 无来电、无响铃 | 无 `UNSOL_CALL_RING`，无 `Q20RIL: calls: ... dir=2` |

## 二、根因链（实机证据，非推测）

1. **运营商无 CS 语音域**：`qmi-query query -d /dev/smdcntl3 serving` 输出
   `registration=registered cs=detached ps=attached network=3gpp radios=lte`；
   `sysinfo rat=lte status=service domain=ps`。
   电信 46011 在纯 LTE 下必须走 VoLTE(IMS)，QMI VOICE(CS) 路径永远无法完成呼叫。
2. **dev17 镜像缺少 VoLTE 开机自启**：`/vendor/etc/init/ims-up.rc` 不存在（设备树 `device.mk` 的 `Q20_WITH_TELEPHONY` 块只复制了 `init.q20.telephony.rc`），开机不会拉起 `imsd`，`s_ims_reg=0`，`rild` 只能走 CS 路径。
3. **重刷后调制解调器控制通道重编号**：`ims-up.sh` 硬编码 `CTL=/dev/smdcntl3`（DATA8_CNTL），但本机重刷后 IMS PDP 只能在 `/dev/smdcntl1`（DATA6_CNTL）发起；在 smdcntl3 上 `qmi-query data` 一直停在 `STATE=starting`，90 s 超时。
4. **modem 的 IMSS/IMSA QMI 服务不可用**：`imsscfg/imssreg/imsscall/imsa-reg` 均返回 `qmi_failure`（error 65493 / 3 / 31），`imss-set-*` 也失败；但**用户态 imsd 直接走 WDS PDP + SIP REGISTER 不依赖 IMSS/IMSA**，可正常注册。
5. **数据开关触发延迟**：`settings put global mobile_data 1` 后还需 `svc data enable` 才真正触发 `DataEnabledSettings` 建链。
6. **附带坑（BB10 侧）**：重刷 v4 root ROM 后 QNX pathtrust 丢失 setuid-root `/base/bin/__root` 的信任标记（执行报 `Operation not permitted`），`/base/bin/u_root` 仍保有可信 root 执行；因此 Windows SSH 包装器需优先使用 `u_root`。

## 三、可复现的手工恢复步骤（ADB root）

```sh
# 0. 前置：Android 已 root（adb root），移动数据已开
adb root
adb shell 'settings put global mobile_data 1; svc data enable'
adb shell 'dumpsys telephony.registry | grep mDataConnectionState'   # 期望 2
adb shell 'ip addr show rmnet0'                                      # 期望 UP + IPv4

# 1. 在 /dev/smdcntl1 上发起 IMS PDP（rmnet1，IPv6，APN ims，profile 2）
#    注意：qmi-query data 必须常驻，不要 kill，否则数据面转发中断
adb shell 'for p in $(ps -A | awk "/qmi-query|imsd/ {print \$2}"); do kill -9 \$p 2>/dev/null; done'
adb shell 'rm -f /data/local/modem/qmi-ims.env /data/local/modem/qmi-ims.env.stop'
adb shell '( /data/local/tmp/qmi-query data -d /dev/smdcntl1 -p 2 -K -i rmnet1 -o /data/local/modem/qmi-ims.env -H 600 > /data/local/modem/qmi-ims.log 2>&1 & )'
sleep 20
adb shell 'cat /data/local/modem/qmi-ims.env'                        # 期望 STATE=up, PCSCF6=...

# 2. 清理旧 IPsec 策略与路由（imsd 重启残留会导致 errno=17）
adb shell '
  ip -6 xfrm state flush 2>/dev/null; ip -6 xfrm policy flush 2>/dev/null
  ip -6 route flush table 9050 2>/dev/null
  while ip -6 rule del pref 9050 2>/dev/null; do :; done
  GATEWAY6=$(sed -n "s/^GATEWAY6=//p" /data/local/modem/qmi-ims.env)
  ADDR6=$(sed -n "s/^IPV6=//p" /data/local/modem/qmi-ims.env)
  SUBNET6=$(echo "$ADDR6" | cut -d: -f1-4)::
  ip -6 route replace "$SUBNET6/64" dev rmnet1 table legacy_system
  ip -6 route replace default via "$GATEWAY6" dev rmnet1 table legacy_system
  ip -6 route replace "$SUBNET6/64" dev rmnet1
  ip -6 route replace default via "$GATEWAY6" dev rmnet1
'

# 3. 启动用户态 imsd（-O 1001 让 rild 以 AID_RADIO 连接 imsd.sock）
adb shell '( /data/local/tmp/imsd -6 -d /dev/smdcntl2 -e /data/local/modem/qmi-ims.env -i rmnet1 -u /data/local/modem/imsd.sock -O 1001 > /data/local/modem/imsd.log 2>&1 & )'
sleep 12
adb shell '/data/local/tmp/imsd -X status -W 8 -u /data/local/modem/imsd.sock'
# 期望：IMSD < registration state=registered reason=none / datacall state=up
adb shell 'logcat -d -b radio | grep -i "ims bridge"'   # 期望 connected to /data/local/modem/imsd.sock
```

**通道探测方法**（重刷/调制解调器重启后编号可能变化）：
```sh
for n in 1 2 3 4 5; do
  echo "=== smdcntl$n ==="
  /data/local/tmp/qmi-query query -d /dev/smdcntl$n -t 2000 version 2>&1 | tail -3
done
# 选一个响应 QMI 的通道做 qmi-query data（本例 smdcntl1），
# 另选一个不同通道给 imsd（本例 smdcntl2）。
```

## 四、验证结果（修复后，2026-12-23 15:53–15:57）

**VoLTE 注册**
```
IMSD answer stage=initial status=401 word=unauthorized ms=497
IMSD aka app=usim context=3g outcome=ok res_bytes=8
IMSD xfrm outcome=ok states=4 policies=4 mode=transport auth=hmac-md5-96
IMSD answer stage=protected status=200 word=ok ms=326
IMSD registration state=registered reason=none
Q20RIL: ims bridge: connected to /data/local/modem/imsd.sock
```

**呼出（SIP INVITE 成功）**
```
Q20RIL: dial: ims call 4 started (11 digits)
RILJ: [0273]< DIAL  (成功)
IMSD invite transport=tcp bytes=2080 sdp_bytes=696
IMSD call provisional=100 word=trying ms=297
IMSD call provisional=180 word=ringing ms=1102
IMSD call_state id=4 state=alerting direction=mo
IMSD sdp answer=ok codec=amr-wb payload_type=104 ...
```
**呼入（SIP INVITE 到达并响铃）**
```
IMSD incoming id=2 over=tcp offer=sdp preconditions=yes
IMSD incoming answered=180 sdp=no sent=yes
IMSD call_state id=2 state=incoming direction=mt
RILJ: [UNSL]< UNSOL_CALL_RING [PHONE0]
Phone: Event EVENT_CALL_RING Received state=RINGING
```
用户确认：**呼入呼出均正常**。

## 五、固化到源码的改动

1. `devices/classic/android-11/device/ril/q20-ril.c`：`dial()` 的 QMI VOICE DIAL 超时由 5 s 放宽到 8 s，超时时用 `call_list()` 检查是否存在进行中的 MO 呼叫；若有则视为成功并让 telephony 继续跟踪，避免误判失败挂断（CS 路径兜底）。
2. `devices/classic/android-11/device/telephony/ims-up.rc`：新增 init 服务，`on property:sys.boot_completed=1` 自动 `start ims-up`。
3. `devices/classic/android-11/device/telephony/ims-up.sh`：重写为**自动探测 DMUX 控制通道**、qmi-query 常驻不 kill、清理残留 IPsec 策略、配置 IPv6 路由、等待 `registration state=registered`。
4. `devices/classic/android-11/device/telephony/{imsd,qmi-query}`：纳入已验证的静态 ARMv7 预编译二进制，随 `PRODUCT_COPY_FILES` 安装到 `/vendor/bin/`（不再依赖 `/data/local/tmp` 残留）。
5. `devices/classic/android-11/device/device.mk`：在 `Q20_WITH_TELEPHONY=true` 块中增加以上 rc / 脚本 / 二进制的拷贝规则；`ims-up.sh` 启动时自行执行 `settings put global mobile_data 1; svc data enable`（比只改 `ro.com.android.mobiledata` 更可靠，因为该属性不会写入 build.prop）。
6. 构建验证（2026-12-23）：`sync-tree.sh` 后单目标增量编译 `mka libril-q20`（rc=0，48448 B）、`mka vendorimage`（rc=0，含 `etc/init/ims-up.rc`、`bin/ims-up.sh`、`bin/imsd`、`bin/qmi-query`）、`mka systemimage`（rc=0）。注意：全量 `mka systemimage vendorimage ramdisk` 会周期出现 ninja FIFO 死锁，单目标逐个编译可绕过。
6. `E:\BB2Droid\.workbuddy\tmp\win-ssh-override.py`：BB10 root SSH 包装器优先使用 `/base/bin/u_root`，`__root` 作回退（规避 pathtrust）。

## 六、经验教训 / 坑位清单

- **电信 46011 = CS detached，只能 VoLTE**：看到 `IN_SERVICE` 不等于能打电话，必须查 `QMIQ serving ... cs=`。
- **dmux 控制通道不是固定编号**：`ims-up.sh` 绝不能硬编码 `/dev/smdcntlN`；必须逐个探测。
- **qmi-query data 是常驻进程**：不能像旧脚本那样在 env 写好后 kill 它，否则 rmnet1 数据面没有收发（`/proc/q20_modem` 的 `dmux: rmnet1 rx/tx` 可作为判据）。
- **imsd 重启前必须清残留**：`ip -6 xfrm state/policy flush`、`ip -6 route flush table 9050`、`ip -6 rule del pref 9050`，否则 `errno=17` 导致注册失败。
- **imsd 必须带 `-O 1001`**：否则 socket 属主不对，rild（AID_RADIO）连不上，IMS 桥接静默失败。
- **IMSS/IMSA QMI 服务不可用不是死路**：用户态 imsd 走 WDS + SIP 仍能完成REGISTER/呼叫。
- **BB10 侧 pathtrust**：重刷 v4 root 后 `__root` 可能失效，`/base/bin/u_root` 是当前可信 root shell。
- **验证判据**：`imsd -X status` 出现 `registration state=registered` + `logcat -b radio` 出现 `ims bridge: connected` + `Q20RIL: dial: ims call ... started` + `UNSOL_CALL_RING`。
