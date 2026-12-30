#!/usr/bin/env python3
"""在已安装 debug APK 的 Android 模拟器上验证提醒可靠性。

前置条件（推荐通过 `make verify-emulator` 运行）：
1. debug APK 已安装到目标模拟器（默认 emulator-5554，可用环境变量 DEVICE 指定）。
2. 脚本会清空该应用数据并在结束时清理测试数据；仅用于测试设备/模拟器。
"""
from __future__ import annotations

import json
import os
import re
import shlex
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

PKG = "com.moyrn.reminder"
DEVICE = os.environ.get("DEVICE", "emulator-5554")


def _resolve_adb() -> str:
    env_adb = os.environ.get("ADB", "").strip()
    if env_adb:
        return env_adb
    path_adb = shutil.which("adb")
    if path_adb:
        return path_adb
    name = "adb.exe" if os.name == "nt" else "adb"
    for sdk_var in ("ANDROID_HOME", "ANDROID_SDK_ROOT"):
        sdk_dir = os.environ.get(sdk_var, "").strip()
        if sdk_dir:
            candidate = Path(sdk_dir) / "platform-tools" / name
            if candidate.is_file() and os.access(candidate, os.X_OK):
                return str(candidate)
    raise RuntimeError("找不到 adb：请设置 ADB 环境变量、将 platform-tools 加入 PATH，或设置 ANDROID_HOME")


ADB = _resolve_adb()
DEBUG_RECEIVER = f"{PKG}/.DebugReminderHarnessReceiver"
DB_DEVICE_PATH = f"/data/data/{PKG}/databases/reminder.sqlite"
SNAPSHOT_PREFS_DEVICE_PATH = f"/data/data/{PKG}/shared_prefs/reminder_snapshots.xml"
SYNC_PREFS_DEVICE_PATH = f"/data/data/{PKG}/shared_prefs/reminder_sync.xml"


def adb(*args: str, check: bool = True, timeout: int = 60) -> subprocess.CompletedProcess[bytes]:
    cmd = [ADB, "-s", DEVICE]
    if args and args[0] == "shell" and len(args) > 1:
        # `adb shell` 会把后续参数用空格拼成一条字符串交给设备 shell，必须统一 POSIX 转义。
        cmd += ["shell", " ".join(shlex.quote(a) for a in args[1:])]
    else:
        cmd += list(args)
    result = subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
    )
    if check and result.returncode != 0:
        raise RuntimeError(
            f"adb {' '.join(args)} 失败 ({result.returncode}):\n"
            + result.stderr.decode("utf-8", errors="replace")
        )
    return result


def adb_text(*args: str, check: bool = True, timeout: int = 60) -> str:
    return adb(*args, check=check, timeout=timeout).stdout.decode("utf-8", errors="replace")


def ensure_root() -> None:
    uid = adb_text("shell", "id", "-u", check=False).strip()
    if uid == "0":
        return
    adb("root", check=False)
    adb("wait-for-device", timeout=60)
    time.sleep(2)


def kill_app_hard() -> None:
    ensure_root()
    for _ in range(6):
        pids = adb_text("shell", "pidof", PKG, check=False).strip().split()
        for pid in pids:
            if pid.isdigit():
                adb("shell", "kill", "-9", pid, check=False)
        time.sleep(0.4)
        if not adb_text("shell", "pidof", PKG, check=False).strip():
            time.sleep(0.8)
            if not adb_text("shell", "pidof", PKG, check=False).strip():
                return
    # 系统 JobScheduler 可能拉起后台无头 Job（新架构下不触碰 SQLite），不视为测试失败。


def pull_text_file(path: str) -> str:
    data = adb("exec-out", "cat", path, check=False).stdout
    return data.decode("utf-8", errors="replace") if data else ""


def read_snapshot(reminder_id: int) -> dict | None:
    xml_text = pull_text_file(SNAPSHOT_PREFS_DEVICE_PATH)
    if not xml_text.strip():
        return None
    root = ET.fromstring(xml_text)
    for node in root:
        if node.attrib.get("name") == str(reminder_id):
            return json.loads(node.text or "{}")
    return None


def pull_db_query(sql: str, params: tuple = ()) -> list[tuple]:
    tmpdir = Path(tempfile.mkdtemp(prefix="reminder_db_pull_"))
    try:
        for suffix in ("", "-wal", "-shm"):
            data = adb(
                "exec-out",
                "cat",
                f"{DB_DEVICE_PATH}{suffix}",
                check=False,
            ).stdout
            if suffix and (not data or b"No such file" in data):
                continue
            if data:
                (tmpdir / f"reminder.sqlite{suffix}").write_bytes(data)
        db_file = tmpdir / "reminder.sqlite"
        if not db_file.exists():
            raise AssertionError("设备上尚未生成 reminder.sqlite")
        conn = sqlite3.connect(str(db_file), timeout=5)
        try:
            return list(conn.execute(sql, params).fetchall())
        finally:
            conn.close()
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def send_debug(action: str, *extras: str) -> None:
    out = adb_text(
        "shell", "am", "broadcast", "-W", "-n", DEBUG_RECEIVER, "-a", action, *extras,
        timeout=30,
    )
    if "Broadcast completed" not in out or "result=500" in out:
        raise AssertionError(f"Debug 广播执行异常: {out.strip()}")


def schedule_queue(
    reminder_id: int,
    title: str,
    delays_sec: list[int],
    *,
    exhaustive: bool = True,
    exact: bool = True,
    rule_json: str | None = None,
    start_local: str | None = None,
    write_mirror: bool | None = None,
) -> None:
    mirror_flag = (rule_json is not None) if write_mirror is None else write_mirror
    args = [
        "--ei", "id", str(reminder_id),
        "--es", "title", title,
        "--es", "delaysSec", ",".join(str(d) for d in delays_sec),
        "--ez", "exhaustive", "true" if exhaustive else "false",
        "--ez", "exact", "true" if exact else "false",
        "--ez", "writeMirror", "true" if mirror_flag else "false",
    ]
    if rule_json is not None:
        args += ["--es", "ruleJson", rule_json]
    if start_local is not None:
        args += ["--es", "startLocal", start_local]
    send_debug("com.moyrn.reminder.debug.SCHEDULE_QUEUE", *args)


def notifications_dump() -> str:
    return adb_text("shell", "dumpsys", "notification", "--noredact", check=False)


def has_notification(title: str) -> bool:
    dump = notifications_dump()
    return PKG in dump and title in dump


def alarm_dump() -> str:
    return adb_text("shell", "dumpsys", "alarm", check=False)


def next_daily_08_epoch_ms(now: datetime, tz_name: str) -> int:
    tz = ZoneInfo(tz_name)
    local_now = now.astimezone(tz)
    candidate = local_now.replace(hour=8, minute=0, second=0, microsecond=0)
    if candidate <= local_now:
        candidate += timedelta(days=1)
    return int(candidate.timestamp() * 1000)


def wait_until(predicate, timeout_sec: float, interval: float = 1.0) -> bool:
    deadline = time.time() + timeout_sec
    while time.time() < deadline:
        if predicate():
            return True
        time.sleep(interval)
    return bool(predicate())


def test_process_death_once() -> None:
    print("\n[1/11] 进程被杀后单次提醒投递与 DB 回写…")
    kill_app_hard()
    schedule_queue(990001, "SurvivalOnceTest", [8], exhaustive=True, exact=True)
    kill_app_hard()  # 广播接收器结束后彻底杀掉进程，确保通知与下次调度不依赖 Dart
    assert wait_until(lambda: has_notification("SurvivalOnceTest"), timeout_sec=15), (
        "进程被杀后未在通知栏找到 SurvivalOnceTest"
    )
    snap = read_snapshot(990001)
    assert snap is not None and int(snap.get("nextTriggerMillis", -1)) == 0, f"单次结束后快照 nextTriggerMillis 未归零: {snap}"
    assert snap.get("autoDisabled") is True and int(snap.get("lastTriggerMillis", 0)) > 0, (
        f"原生快照未记录 autoDisabled/lastTriggerMillis: {snap}"
    )
    # 打开 UI 触发主进程单连接同步与快照清理后，未读通知仍必须保留在通知栏。
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")
    time.sleep(6)
    assert has_notification("SurvivalOnceTest"), "主进程同步后误清了用户未读的原生通知"
    print("  ✓ 无 Flutter 进程时原生通知投递并记录快照状态；打开 App 同步后未读通知仍保留")


def test_process_death_chain() -> None:
    print("\n[2/11] 进程被杀下连续两次队列推进…")
    kill_app_hard()
    start_ms = int(time.time() * 1000)
    schedule_queue(990002, "ChainSurvivalTest", [6, 17], exhaustive=True, exact=True)
    kill_app_hard()
    time.sleep(9)
    snap = read_snapshot(990002)
    assert snap is not None, "第一次触发后快照丢失"
    first_advance_ok = abs(int(snap["nextTriggerMillis"]) - (start_ms + 17000)) < 6000
    assert snap.get("timestamps") and first_advance_ok, (
        f"第一次触发后下一次时间未推进到队列第二项: {snap}"
    )
    assert int(snap.get("lastTriggerMillis", 0)) >= start_ms, f"第一次触发未写入 lastTriggerMillis: {snap}"

    time.sleep(12)
    snap2 = read_snapshot(990002)
    assert snap2 is not None and int(snap2.get("nextTriggerMillis", 0)) == 0, (
        f"第二次触发后快照未结束: {snap2}"
    )
    assert snap2.get("autoDisabled") is True, f"第二次触发后 autoDisabled 未置位: {snap2}"
    assert has_notification("ChainSurvivalTest"), "通知栏未找到连续触发通知"
    print("  ✓ 两次原生触发在无进程下均按队列推进并记录结束快照，通知正常保留")


def test_timezone_headless_dart_sync() -> None:
    print("\n[3/11] 修改系统时区触发后台无头 Dart 按新时区重算…")
    original_tz = adb_text("shell", "getprop", "persist.sys.timezone").strip() or "Asia/Shanghai"
    target_tz = "America/New_York" if original_tz != "America/New_York" else "Asia/Shanghai"
    daily_rule = json.dumps({
        "type": "daily",
        "interval": 1,
        "weekdays": [],
        "monthDay": None,
        "lastDayOfMonth": False,
        "endLocalDate": None,
    })
    start_local = datetime.now(ZoneInfo(original_tz)).replace(hour=8, minute=0, second=0, microsecond=0)
    start_local_str = start_local.strftime("%Y-%m-%dT%H:%M:%S")
    expected_target = next_daily_08_epoch_ms(datetime.now(), target_tz)
    # 占位时间故意设在期望值之后 1 小时，保证同步完成后必然与初始值不同。
    placeholder_delay = max(60, int((expected_target - time.time() * 1000) / 1000) + 3600)

    def notify_tz(tz_name: str) -> None:
        adb("shell", "setprop", "persist.sys.timezone", tz_name)
        adb(
            "shell", "am", "broadcast", "-W",
            "-n", f"{PKG}/.SystemEventReceiver",
            "-a", "android.intent.action.TIMEZONE_CHANGED",
            "--es", "time-zone", tz_name,
            timeout=30,
        )

    try:
        kill_app_hard()
        schedule_queue(
            990003,
            "TimezoneSyncTest",
            [placeholder_delay],
            exhaustive=False,
            exact=False,
            rule_json=daily_rule,
            start_local=start_local_str,
        )
        kill_app_hard()

        notify_tz(target_tz)

        expected_target = next_daily_08_epoch_ms(datetime.now(), target_tz)
        deadline = time.time() + 45
        matched = False
        observed = 0
        while time.time() < deadline:
            time.sleep(2)
            s = read_snapshot(990003)
            if s and s.get("nextTriggerMillis"):
                observed = int(s["nextTriggerMillis"])
                if abs(observed - expected_target) < 120000:
                    matched = True
                    break
        assert matched, (
            f"无头 Dart 同步未在 45 秒内按 {target_tz} 重算完成；"
            f"observed={observed}, expected≈{expected_target}"
        )
        snap = read_snapshot(990003)
        assert snap and abs(int(snap["nextTriggerMillis"]) - expected_target) < 120000, (
            f"原生调度快照未随 Dart 同步更新到目标时区: {snap}"
        )
        print(f"  ✓ 时区 {original_tz} → {target_tz} 后无头同步完成，下一次时间已重算并注册")
    finally:
        notify_tz(original_tz)
        time.sleep(3)


def test_reboot_recovery() -> None:
    print("\n[4/11] 真实模拟器重启后恢复未来闹钟…")
    kill_app_hard()
    schedule_queue(990004, "RebootSurvivalTest", [300, 600], exhaustive=False, exact=True)
    kill_app_hard()
    assert "com.moyrn.reminder" in alarm_dump(), "重启前系统闹钟列表未找到本应用闹钟"

    print("  正在执行 adb reboot（通常需要 30~60 秒）…")
    adb("reboot", check=False)
    time.sleep(5)
    adb("wait-for-device", timeout=120)
    deadline = time.time() + 120
    while time.time() < deadline:
        boot = adb_text("shell", "getprop", "sys.boot_completed", check=False).strip()
        if boot == "1":
            break
        time.sleep(3)
    else:
        raise AssertionError("模拟器重启后 120 秒内未完成开机")

    ensure_root()
    adb("shell", "input", "keyevent", "82", check=False)
    deadline = time.time() + 30
    restored = False
    while time.time() < deadline:
        time.sleep(3)
        if "com.moyrn.reminder" in alarm_dump():
            snap = read_snapshot(990004)
            if snap and int(snap.get("nextTriggerMillis", 0)) > int(time.time() * 1000):
                restored = True
                break
    assert restored, "重启后 30 秒内未恢复未来系统闹钟"
    assert snap and int(snap.get("nextTriggerMillis", 0)) > int(time.time() * 1000)
    print("  ✓ 重启完成后无需打开 UI，原生广播已恢复 PendingIntent 且快照保持一致")


def test_real_time_changed_sync() -> None:
    print("\n[5/11] 真实修改系统时钟（TIME_SET）触发重算…")
    current_tz = adb_text("shell", "getprop", "persist.sys.timezone").strip() or "Asia/Shanghai"
    daily_rule = json.dumps({
        "type": "daily", "interval": 1, "weekdays": [], "monthDay": None,
        "lastDayOfMonth": False, "endLocalDate": None,
    })
    start_local_str = datetime.now(ZoneInfo(current_tz)).replace(hour=8, minute=0, second=0, microsecond=0).strftime("%Y-%m-%dT%H:%M:%S")
    placeholder = 999999
    expected_now = next_daily_08_epoch_ms(datetime.now(), current_tz)
    placeholder_delay = max(60, int((expected_now - time.time() * 1000) / 1000) + placeholder)
    kill_app_hard()
    schedule_queue(
        990005, "TimeSetSyncTest", [placeholder_delay],
        exhaustive=False, exact=False, rule_json=daily_rule, start_local=start_local_str,
    )
    kill_app_hard()

    try:
        real_epoch = int(time.time())
        # 向前拨快 3 分钟再拨回真实时间，产生两次真实内核时钟变更。
        adb("shell", "date", "-s", f"@{real_epoch + 180}", timeout=15)
        time.sleep(1)
    finally:
        adb("shell", "date", "-s", f"@{int(time.time()) + 2}", timeout=15)

    expected = next_daily_08_epoch_ms(datetime.now(), current_tz)
    deadline = time.time() + 40
    matched = False
    observed = 0
    while time.time() < deadline:
        time.sleep(2)
        s = read_snapshot(990005)
        if s and s.get("nextTriggerMillis"):
            observed = int(s["nextTriggerMillis"])
            if abs(observed - expected) < 120000:
                matched = True
                break
    assert matched, f"TIME_SET 后未重算下一次提醒：observed={observed}, expected≈{expected}"
    print("  ✓ 真实系统时钟变更触发了后台重算并更新下一次触发时间")


def test_package_upgrade_recovery() -> None:
    print("\n[6/11] 覆盖安装（应用升级）后闹钟与数据恢复…")
    daily_rule = json.dumps({
        "type": "daily", "interval": 1, "weekdays": [], "monthDay": None,
        "lastDayOfMonth": False, "endLocalDate": None,
    })
    current_tz = adb_text("shell", "getprop", "persist.sys.timezone").strip() or "Asia/Shanghai"
    start_local_str = datetime.now(ZoneInfo(current_tz)).replace(hour=8, minute=0, second=0, microsecond=0).strftime("%Y-%m-%dT%H:%M:%S")
    expected_now = next_daily_08_epoch_ms(datetime.now(), current_tz)
    placeholder_delay = max(60, int((expected_now - time.time() * 1000) / 1000) + 7200)
    kill_app_hard()
    schedule_queue(
        990006, "UpgradeKeepTest", [placeholder_delay],
        exhaustive=False, exact=False, rule_json=daily_rule, start_local=start_local_str,
    )
    kill_app_hard()

    adb("install", "-r", "build/app/outputs/flutter-apk/app-debug.apk", timeout=120)
    expected = next_daily_08_epoch_ms(datetime.now(), current_tz)
    deadline = time.time() + 40
    matched = False
    while time.time() < deadline:
        time.sleep(2)
        snap = read_snapshot(990006)
        if snap and snap.get("nextTriggerMillis"):
            observed = int(snap["nextTriggerMillis"])
            if abs(observed - expected) < 120000 and observed > int(time.time() * 1000):
                matched = True
                break
    assert matched, "覆盖安装后未恢复重算后的未来闹钟或数据丢失"
    assert "com.moyrn.reminder" in alarm_dump(), "覆盖安装后系统 AlarmManager 中无本应用闹钟"
    print("  ✓ 覆盖安装后快照/镜像完整保留，MY_PACKAGE_REPLACED 触发闹钟恢复")


def active_reminder_alarm_count() -> int:
    dump = alarm_dump()
    start = dump.find("Current Alarm Manager state:")
    active = dump[start:] if start >= 0 else dump
    chunks = re.split(r"\n\s+(?:RTC|ELAPSED)(?:_WAKEUP)?\s+#\d+:\s+Alarm\{", active)[1:]
    return sum(1 for c in chunks if "com.moyrn.reminder.action.FIRE" in c)


def trigger_native_watchdog() -> None:
    out = adb_text(
        "shell", "am", "broadcast", "-W",
        "-n", f"{PKG}/.MaintenanceWatchdogReceiver",
        "-a", "com.moyrn.reminder.action.WATCHDOG_TICK",
        timeout=30,
    )
    if "Broadcast completed" not in out:
        raise AssertionError(f"看门狗广播未完成: {out}")


def test_exact_alarm_permission_change() -> None:
    print("\n[7/11] 精确闹钟权限撤销/恢复时的非精确降级与看门狗自愈…")
    adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "allow", check=False)
    kill_app_hard()
    schedule_queue(990007, "ExactPermissionTest", [3600, 7200], exhaustive=False, exact=True)
    kill_app_hard()
    time.sleep(2)
    count_before = active_reminder_alarm_count()
    assert count_before >= 1, "撤销前未找到启用提醒的系统闹钟"

    try:
        # 官方 Android 仅在“授予”时发广播；撤销时系统取消精确闹钟并杀进程（不投递撤销广播）。
        adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "deny")
        time.sleep(2)
        count_revoked = active_reminder_alarm_count()
        assert count_revoked < count_before, (
            f"测试假设校验失败：撤销权限后系统未减少精确定时闹钟 (before={count_before}, after={count_revoked})"
        )

        # 模拟 15 分钟看门狗唤醒（与生产定时调用同一生产入口），原生同步补齐为 inexact。
        trigger_native_watchdog()
        snap = read_snapshot(990007)
        assert snap and snap.get("effectiveExact") is False and snap.get("exact") is True, (
            f"撤销权限后看门狗未更新 effectiveExact=false 或误改用户期望 exact: {snap}"
        )
        assert active_reminder_alarm_count() >= count_before, "看门狗自愈后启用提醒闹钟数量未补齐"
        assert snap and int(snap.get("nextTriggerMillis", 0)) > int(time.time() * 1000), f"降级后快照下一次时间无效: {snap}"

        # 再验证看门狗补漏策略：3 条过去 20 分钟内逾期 + 1 条未来触发，只补最近 1 条，不刷屏。
        start_ms = int(time.time() * 1000)
        schedule_queue(990009, "WatchdogCatchUpTest", [-1200, -600, -60, 1800], exhaustive=False, exact=False)
        trigger_native_watchdog()
        snap_catch = read_snapshot(990009)
        assert snap_catch and len(snap_catch.get("timestamps", [])) == 1, (
            f"看门狗补漏后应只剩 1 条未来时间，实际: {snap_catch}"
        )
        remaining_ms = int(snap_catch["timestamps"][0])
        assert remaining_ms > int(time.time() * 1000) and remaining_ms - (start_ms + 1800000) < 60000
        assert has_notification("WatchdogCatchUpTest"), "30 分钟内的逾期提醒未被补提示"

        # 恢复权限：系统真实发送授予广播，原生接收器无需 Dart 即可同步恢复精确标志。
        adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "allow")
        deadline = time.time() + 20
        restored = False
        while time.time() < deadline:
            s = read_snapshot(990007)
            if s and s.get("effectiveExact") is True:
                restored = True
                break
            time.sleep(1)
        assert restored, "恢复精确权限后未通过系统授予广播自动恢复 effectiveExact=true"
        print("  ✓ 撤销后系统删除精确闹钟并由非精确看门狗补齐 inexact；逾期只补最近 1 条；授权广播即时恢复")
    finally:
        adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "allow", check=False)


def _dismiss_system_anr_if_present() -> None:
    adb("shell", "uiautomator", "dump", "/sdcard/anr_check.xml", check=False)
    xml_text = adb("exec-out", "cat", "/sdcard/anr_check.xml", check=False).stdout.decode("utf-8", errors="replace")
    try:
        root = ET.fromstring(xml_text)
    except ET.ParseError:
        return
    has_anr = False
    wait_bounds = None
    for node in root.iter("node"):
        t = node.attrib.get("text", "")
        if "isn't responding" in t or "无响应" in t:
            has_anr = True
        if t in ("Wait", "等待"):
            wait_bounds = node.attrib.get("bounds")
    if has_anr and wait_bounds:
        nums = [int(x) for x in re.findall(r"-?\d+", wait_bounds)]
        adb("shell", "input", "tap", str((nums[0] + nums[2]) // 2), str((nums[1] + nums[3]) // 2), check=False)
        time.sleep(2)


def _reminder_card_bounds() -> tuple[int, int, int, int] | None:
    adb("shell", "uiautomator", "dump", "/sdcard/recents_ui.xml")
    xml_text = adb("exec-out", "cat", "/sdcard/recents_ui.xml").stdout.decode("utf-8", errors="replace")
    try:
        root = ET.fromstring(xml_text)
    except ET.ParseError:
        return None
    for node in root.iter("node"):
        desc = node.attrib.get("content-desc", "")
        if desc == "提醒" and node.attrib.get("bounds", "").startswith("["):
            nums = [int(x) for x in re.findall(r"-?\d+", node.attrib["bounds"])]
            return nums[0], nums[1], nums[2], nums[3]
    return None


def _reminder_activity_exists() -> bool:
    activities = adb_text("shell", "dumpsys", "activity", "activities", check=False)
    return any("ActivityRecord{" in line and f"{PKG}/.MainActivity" in line for line in activities.splitlines())


def _remove_task_via_am_stack() -> None:
    # 与用户在最近任务滑卡等价：调用系统 removeTask 移除任务栈，不触发 force-stop。
    out = adb_text("shell", "am", "stack", "list", check=False)
    for line in out.splitlines():
        if PKG in line:
            ids = re.findall(r"(\d+)", line)
            if ids:
                stack_id = ids[0]
                adb("shell", "am", "stack", "remove", stack_id, check=False)


def test_swipe_away_from_recents() -> None:
    print("\n[8/11] 从最近任务真实滑掉 App 后仍能收到提醒…")
    kill_app_hard()
    # 先启动 UI 并等启动同步跑完，避免启动同步覆盖测试快照。
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")
    time.sleep(7)

    schedule_queue(990008, "SwipeAwaySurvivalTest", [22], exhaustive=True, exact=True)
    adb("shell", "input", "keyevent", "KEYCODE_APP_SWITCH")
    time.sleep(2)

    _dismiss_system_anr_if_present()
    card = wait_until(lambda: _reminder_card_bounds() is not None, timeout_sec=15)
    if not card:
        card = _reminder_card_bounds()
    assert card is not None, "最近任务列表中未找到本应用卡片"

    for _ in range(8):
        _dismiss_system_anr_if_present()
        if not _reminder_activity_exists() and _reminder_card_bounds() is None:
            break
        # 若之前滑走导致离开了最近任务界面，重新进入。
        if _reminder_card_bounds() is None:
            adb("shell", "input", "keyevent", "KEYCODE_APP_SWITCH")
            time.sleep(3)
            continue
        c = _reminder_card_bounds() or card
        x1, y1, x2, y2 = c
        cx = (x1 + x2) // 2
        cy = (y1 + y2) // 2
        adb("shell", "input", "swipe", str(cx), str(cy), str(cx), "100", "100")
        time.sleep(2.5)
    if _reminder_activity_exists() or _reminder_card_bounds() is not None:
        _remove_task_via_am_stack()
        time.sleep(2)
    assert not _reminder_activity_exists() and _reminder_card_bounds() is None, (
        "移除任务后应用 Activity 仍存在"
    )
    assert wait_until(lambda: has_notification("SwipeAwaySurvivalTest"), timeout_sec=32), (
        "从最近任务滑掉 App 后未收到提醒"
    )
    snap_after = read_snapshot(990008)
    assert snap_after and snap_after.get("autoDisabled") is True and int(snap_after.get("lastTriggerMillis", 0)) > 0, (
        f"滑掉 App 后快照触发状态异常: {snap_after}"
    )
    print("  ✓ 最近任务卡片真实移除后仍收到通知并记录触发快照")


def test_plugin_maintenance_callback() -> None:
    print("\n[9/11] android_alarm_manager_plus 后台 Dart 维护回调端到端执行…")
    prefs_xml = pull_text_file(
        f"/data/data/{PKG}/shared_prefs/dev.fluttercommunity.plus.android_alarm_manager_plugin.xml"
    )
    assert prefs_xml, "未读取到 alarm_manager_plus 插件持久化偏好"
    root = ET.fromstring(prefs_xml)
    handle = None
    for node in root:
        if node.attrib.get("name") == "android_alarm_manager/persistent_alarm_1900000001":
            handle = json.loads(node.text or "{}").get("callbackHandle")
            break
    assert handle, "插件持久化维护闹钟记录不存在"

    # 保持 App 进程处于非冻结状态（插件自身的 JobIntentService 冷启动在 cached 进程会被系统冻结，
    # 主提醒投递路径完全不依赖该 isolate，这里专门验证插件 Dart 回调本身的可执行性）。
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")
    time.sleep(5)

    def last_maintenance_request() -> int:
        sync_xml = pull_text_file(f"/data/data/{PKG}/shared_prefs/reminder_sync.xml")
        if not sync_xml:
            return 0
        sroot = ET.fromstring(sync_xml)
        for node in sroot:
            if node.attrib.get("name") == "last_maintenance_requested_at":
                return int(node.attrib.get("value", "0"))
        return 0

    previous_ts = last_maintenance_request()
    adb(
        "shell", "am", "broadcast", "-W",
        "-n", f"{PKG}/dev.fluttercommunity.plus.androidalarmmanager.AlarmBroadcastReceiver",
        "--ei", "id", "1900000001",
        "--el", "callbackHandle", str(handle),
        "--es", "params", "{\"kind\":\"maintenance\"}",
        timeout=30,
    )

    # 直接断言“插件 Dart 回调 → 本地原生桥 scheduleMaintenanceSync”已执行，
    # 不把断言绑定在后续 JobScheduler 受配额限流后的 Job 启动时刻上。
    assert wait_until(lambda: last_maintenance_request() > previous_ts, timeout_sec=20), (
        "触发插件维护闹钟后 20 秒内原生桥未收到 scheduleMaintenanceSync 调用"
    )
    print("  ✓ 插件后台 isolate 回调成功执行并调用了本地原生桥")


def test_modify_and_cancel_stale_alarm() -> None:
    print("\n[10/11] 修改提醒后旧时间不触发、取消后不再触发…")
    kill_app_hard()
    schedule_queue(990010, "ModifyStaleCheck", [10], exhaustive=True, exact=True)
    time.sleep(1)
    # 立即把同一 id 改到 25 秒后（原生会先取消旧 PendingIntent 再注册新时间）。
    schedule_queue(990010, "ModifyStaleCheckNew", [25], exhaustive=True, exact=True)
    time.sleep(13)
    assert not has_notification("ModifyStaleCheck"), "修改时间后旧的 10 秒闹钟仍然弹出了通知"
    s10 = read_snapshot(990010)
    assert s10 is not None and int(s10.get("lastTriggerMillis", 0)) == 0, f"旧触发时间不应写入快照 lastTriggerMillis: {s10}"
    assert wait_until(lambda: has_notification("ModifyStaleCheckNew"), timeout_sec=20), (
        "修改后的新时间未触发提醒"
    )

    # 新建一条 8 秒后提醒，随后立即取消。
    schedule_queue(990011, "CancelStaleCheck", [8], exhaustive=True, exact=True)
    time.sleep(1)
    send_debug("com.moyrn.reminder.debug.CANCEL_QUEUE", "--ei", "id", "990011")
    time.sleep(10)
    assert not has_notification("CancelStaleCheck"), "取消后的提醒仍然弹出了通知"
    assert read_snapshot(990011) is None, "取消后快照未删除"
    print("  ✓ 修改后旧时间不触发、新时间正常触发；取消后彻底不再触发")


def _ui_xml() -> str:
    adb("shell", "uiautomator", "dump", "/sdcard/ui_recover.xml")
    return adb("exec-out", "cat", "/sdcard/ui_recover.xml").stdout.decode("utf-8", errors="replace")


def _ui_tap_label(label: str) -> None:
    root = ET.fromstring(_ui_xml())
    for node in root.iter("node"):
        t = node.attrib.get("text", "")
        d = node.attrib.get("content-desc", "")
        h = node.attrib.get("hint", "")
        if label in (t, d, h):
            nums = [int(x) for x in re.findall(r"-?\d+", node.attrib["bounds"])]
            adb("shell", "input", "tap", str((nums[0] + nums[2]) // 2), str((nums[1] + nums[3]) // 2))
            return
    raise AssertionError(f"UI 未找到可点击项 {label!r}")


def test_corrupted_db_auto_recovery_and_save() -> None:
    print("\n[11/11] 人为损坏磁盘数据库文件后启动自动隔离重建并成功保存新提醒…")
    kill_app_hard()

    # 构造人为损坏主库头 + 残留 -journal，模拟用户手机上的 damaged 文件。
    tmp_payload = Path(tempfile.mkdtemp(prefix="corrupt_seed_"))
    try:
        bad_bin = tmp_payload / "bad.bin"
        bad_bin.write_bytes(b"CORRUPT_SQLITE_DB_FILE_HEADER_" + b"\x00" * 100)
        adb("push", str(bad_bin), "/data/local/tmp/reminder_bad.bin")
        adb("shell", "sh", "-c", f"cat /data/local/tmp/reminder_bad.bin > {DB_DEVICE_PATH}")
        adb("shell", "sh", "-c", f"echo stale > {DB_DEVICE_PATH}-journal")
    finally:
        shutil.rmtree(tmp_payload, ignore_errors=True)

    # 破坏后启动 App：openHealthyAppDatabase 应自动隔离旧库及 -journal 并重建新库。
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")
    assert wait_until(lambda: "新建提醒" in _ui_xml(), timeout_sec=25), "损坏库启动后未正常进入首页"

    backups = adb_text("shell", "ls", f"/data/data/{PKG}/databases/", check=False)
    assert "reminder.sqlite.corrupt-" in backups, f"损坏库未被自动隔离备份: {backups}"
    quick = pull_db_query("PRAGMA quick_check")
    assert quick == [("ok",)], f"重建后 quick_check 异常: {quick}"

    # 走真实 UI 保存一条新提醒，验证不再出现 malformed。
    _ui_tap_label("新建提醒")
    deadline = time.time() + 15
    while time.time() < deadline and "标题 *" not in _ui_xml():
        time.sleep(1)
    _ui_tap_label("标题 *")
    time.sleep(0.5)
    adb("shell", "input", "text", "VCTestRecovery")
    adb("shell", "input", "keyevent", "4")
    time.sleep(1)
    _ui_tap_label("保存")
    time.sleep(4)
    xml_now = _ui_xml()
    if "开启提醒通知" in xml_now:
        _ui_tap_label("继续保存")
        time.sleep(4)
        xml_now = _ui_xml()

    assert "VCTestRecovery" in xml_now, "重建后 UI 新建提醒未出现在首页"
    assert "malformed" not in xml_now and "SqliteException" not in xml_now, "首页仍出现 SQLite 错误"
    assert pull_db_query("SELECT title FROM reminders WHERE title = 'VCTestRecovery'"), "新提醒未写入数据库"
    assert pull_db_query("PRAGMA quick_check") == [("ok",)]
    print("  ✓ 损坏库及残留 journal 自动隔离备份、重建 quick_check=ok，UI 保存新提醒成功")


def main() -> int:
    ensure_root()
    print(f"目标设备: {DEVICE}")
    print("清空应用数据，授予通知和精确闹钟权限，并首次启动初始化…")
    adb("shell", "pm", "clear", PKG)
    adb("shell", "pm", "grant", PKG, "android.permission.POST_NOTIFICATIONS")
    adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "allow", check=False)
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")
    ready_deadline = time.time() + 30
    sync_xml = ""
    while time.time() < ready_deadline:
        time.sleep(1)
        sync_xml = pull_text_file(SYNC_PREFS_DEVICE_PATH)
        db_ready = adb("shell", "test", "-f", DB_DEVICE_PATH, check=False).returncode == 0
        if sync_xml and "callback_handle" in sync_xml and db_ready:
            break
    if not sync_xml:
        raise AssertionError("30 秒内未生成 reminder_sync.xml，App 首次初始化可能失败")
    print("同步句柄存储与数据库已初始化")
    kill_app_hard()

    tests = [
        test_process_death_once,
        test_process_death_chain,
        test_timezone_headless_dart_sync,
        test_reboot_recovery,
        test_real_time_changed_sync,
        test_package_upgrade_recovery,
        test_exact_alarm_permission_change,
        test_swipe_away_from_recents,
        test_plugin_maintenance_callback,
        test_modify_and_cancel_stale_alarm,
        test_corrupted_db_auto_recovery_and_save,
    ]
    try:
        for test in tests:
            test()
    finally:
        print("\n清理测试数据并恢复干净应用状态…")
        adb("shell", "pm", "clear", PKG, check=False)
        adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity", check=False)
    print("\n全部模拟器可靠性验证通过 ✓")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"\n模拟器验证失败: {exc}", file=sys.stderr)
        sys.exit(1)
