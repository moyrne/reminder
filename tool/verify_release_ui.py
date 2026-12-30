#!/usr/bin/env python3
"""对 release APK 做真实安装、Manifest 权限与端到端 UI 流程验收。"""
from __future__ import annotations

import glob
import os
import re
import shlex
import sqlite3
import shutil
import tempfile
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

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


def adb(*args: str, check: bool = True) -> bytes:
    cmd = [ADB, "-s", DEVICE]
    if args and args[0] == "shell" and len(args) > 1:
        cmd += ["shell", " ".join(shlex.quote(a) for a in args[1:])]
    else:
        cmd += list(args)
    r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    if check and r.returncode != 0:
        raise RuntimeError(f"adb {args} 失败: {r.stderr.decode(errors='replace')}")
    return r.stdout


def dump_ui() -> str:
    adb("shell", "uiautomator", "dump", "/sdcard/reminder_ui.xml")
    raw = adb("exec-out", "cat", "/sdcard/reminder_ui.xml").decode("utf-8", errors="replace")
    return raw


def _node_area(node: ET.Element) -> int:
    m = re.findall(r"-?\d+", node.attrib.get("bounds", "0,0,0,0"))
    if len(m) < 4:
        return 10**12
    return max(0, int(m[2]) - int(m[0])) * max(0, int(m[3]) - int(m[1]))


def _pick_best_node(candidates: list[ET.Element]) -> ET.Element | None:
    if not candidates:
        return None
    clickables = [n for n in candidates if n.attrib.get("clickable", "false") == "true"]
    pool = clickables or candidates
    return min(pool, key=_node_area)


def tap_target(needle: str) -> None:
    xml_text = dump_ui()
    root = ET.fromstring(xml_text)
    exact, line_match, loose = [], [], []
    for node in root.iter("node"):
        text = node.attrib.get("text", "")
        desc = node.attrib.get("content-desc", "")
        hint = node.attrib.get("hint", "")
        if needle in (text, desc, hint):
            exact.append(node)
        elif needle in desc.split("\n"):
            line_match.append(node)
        elif (needle in text or needle in desc) and node.attrib.get('clickable', 'false') == 'true':
            loose.append(node)
    target = _pick_best_node(exact)
    if target is None:
        target = _pick_best_node(line_match)
    if target is None:
        target = _pick_best_node(loose)
    if target is None:
        raise AssertionError(f"UI 中找不到可点击目标 {needle!r}，当前 XML 片段：{xml_text[:1200]}")
    bounds = target.attrib["bounds"]
    m = re.findall(r"-?\d+", bounds)
    x = (int(m[0]) + int(m[2])) // 2
    y = (int(m[1]) + int(m[3])) // 2
    adb("shell", "input", "tap", str(x), str(y))

def screenshot(path: str) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    data = adb("exec-out", "screencap", "-p")
    Path(path).write_bytes(data)


def wait_text(text: str, timeout_sec: int = 15) -> str:
    deadline = time.time() + timeout_sec
    last = ""
    while time.time() < deadline:
        last = dump_ui()
        if text in last:
            return last
        time.sleep(1)
    raise AssertionError(f"等待 UI 文本 {text!r} 超时。当前：{last[:1000]}")


def verify_manifest() -> None:
    candidates = glob.glob(
        "build/app/intermediates/merged_manifest/release/**/AndroidManifest.xml",
        recursive=True,
    )
    if not candidates:
        raise AssertionError("未找到 release 合并后的 AndroidManifest.xml")
    tree = ET.parse(candidates[0])
    root = tree.getroot()
    ns = "{http://schemas.android.com/prefix/}"  # 避免命名空间笔误，下面直接按后缀查找
    del ns
    android_ns = "{http://schemas.android.com/apk/res/android}"
    perms = [
        n.attrib.get(f"{android_ns}name", "")
        for n in root.iter("uses-permission")
    ]
    print("release 权限列表:", perms)
    forbidden = {
        "android.permission.INTERNET",
        "android.permission.USE_EXACT_ALARM",
        "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
        "android.permission.SYSTEM_ALERT_WINDOW",
        "android.permission.USE_FULL_SCREEN_INTENT",
    }
    bad = forbidden.intersection(perms)
    assert not bad, f"release 包含非必要权限: {bad}"

    app = root.find("application")
    assert app is not None
    component_names = []
    for child in app:
        if child.tag in ("receiver", "service", "activity", "provider"):
            component_names.append(child.attrib.get(f"{android_ns}name", ""))
    assert not any("DebugReminderHarness" in c for c in component_names), "debug 测试 receiver 泄漏进 release"
    assert f"{PKG}.ReminderAlarmReceiver" in component_names
    assert f"{PKG}.SystemEventReceiver" in component_names
    assert f"{PKG}.ReminderSyncJobService" in component_names
    print("  ✓ release Manifest 权限最小化且不含 debug 测试组件")


def ensure_root() -> None:
    subprocess.run([ADB, "-s", DEVICE, "root"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
    subprocess.run([ADB, "-s", DEVICE, "wait-for-device"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
    time.sleep(2)


def pull_db_query(sql_text: str) -> list[tuple]:
    tmpdir = Path(tempfile.mkdtemp(prefix="release_db_pull_"))
    try:
        for suffix in ("", "-wal", "-shm"):
            data = adb("exec-out", "cat", f"/data/data/{PKG}/databases/reminder.sqlite{suffix}", check=False)
            if data and b"No such file" not in data:
                (tmpdir / f"reminder.sqlite{suffix}").write_bytes(data)
        conn = sqlite3.connect(str(tmpdir / "reminder.sqlite"))
        try:
            return conn.execute(sql_text).fetchall()
        finally:
            conn.close()
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def tap_target_safe(needle: str) -> None:
    for _ in range(5):
        try:
            tap_target(needle)
            return
        except AssertionError:
            adb("shell", "input", "swipe", "540", "1650", "540", "1000", "300")
            time.sleep(1)
    tap_target(needle)


def tap_target_last(needle: str) -> None:
    xml_text = dump_ui()
    root = ET.fromstring(xml_text)
    candidates = [
        node for node in root.iter("node")
        if node.attrib.get("text", "") == needle or node.attrib.get("content-desc", "") == needle
    ]
    assert candidates, f"未找到 {needle!r}"
    target = candidates[-1]
    m = re.findall(r"-?\d+", target.attrib["bounds"])
    x = (int(m[0]) + int(m[2])) // 2
    y = (int(m[1]) + int(m[3])) // 2
    adb("shell", "input", "tap", str(x), str(y))


def main() -> int:
    ensure_root()
    verify_manifest()
    apk = "build/app/outputs/flutter-apk/app-release.apk"
    adb("install", "-r", apk)
    adb("shell", "pm", "clear", PKG)
    # 确保未授予通知权限与精确闹钟权限，验证真实的首次保存与降级提示。
    adb("shell", "pm", "revoke", PKG, "android.permission.POST_NOTIFICATIONS", check=False)
    adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "deny", check=False)
    adb("shell", "am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER", "-n", f"{PKG}/.MainActivity")
    wait_text("还没有提醒")
    screenshot("docs/screenshots/release_empty_home.png")
    print("  ✓ release 全新安装启动成功，空列表正常渲染")

    tap_target("新建提醒")
    wait_text("新建提醒")
    time.sleep(1)
    tap_target("标题 *")
    time.sleep(0.5)
    adb("shell", "input", "text", "ReleaseFlowTest")
    adb("shell", "input", "keyevent", "4")  # 收起键盘
    time.sleep(1)
    tap_target_safe("保存")
    wait_text("开启提醒通知")
    print("  ✓ 未授予通知权限时，保存前出现用途说明弹窗")
    screenshot("docs/screenshots/release_permission_prompt.png")

    # 点击“授权通知”调起真正的 Android 系统运行时权限弹窗，然后用返回键拒绝。
    tap_target("授权通知")
    deadline = time.time() + 10
    system_dialog_seen = False
    while time.time() < deadline:
        ui = dump_ui()
        if "com.android.permissioncontroller" in ui:
            system_dialog_seen = True
            break
        time.sleep(0.8)
    assert system_dialog_seen, "点击授权通知后未出现系统通知权限弹窗"
    print("  ✓ 点击授权后系统权限弹窗真实弹出")
    adb("shell", "input", "keyevent", "4")
    # 拒绝权限后原保存流程自动完成保存并回到首页，同时展示权限警告。
    wait_text("ReleaseFlowTest", timeout_sec=20)
    time.sleep(1.5)
    home_xml = dump_ui()
    assert "通知权限未开启" in home_xml, "拒绝权限后首页未展示权限异常横幅"
    screenshot("docs/screenshots/release_saved_without_permission.png")
    print("  ✓ 拒绝通知权限后提醒仍成功保存，首页明确展示权限横幅")

    # 授权通知与精确闹钟后回到前台，横幅应消失，系统闹钟已注册。
    adb("shell", "pm", "grant", PKG, "android.permission.POST_NOTIFICATIONS")
    adb("shell", "appops", "set", PKG, "SCHEDULE_EXACT_ALARM", "allow", check=False)
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(1.5)
    adb("shell", "am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER", "-n", f"{PKG}/.MainActivity")
    wait_text("ReleaseFlowTest", timeout_sec=20)
    full_banner = "通知权限未开启，无法收到提醒"
    banner_deadline = time.time() + 15
    after_xml = dump_ui()
    while full_banner in after_xml and time.time() < banner_deadline:
        time.sleep(1)
        after_xml = dump_ui()
    assert "ReleaseFlowTest" in after_xml, "恢复前台后提醒丢失"
    assert full_banner not in after_xml, "授权后权限横幅未消失"
    alarms = adb("shell", "dumpsys", "alarm").decode(errors="replace")
    assert PKG in alarms, "系统 AlarmManager 中未找到 release 注册的闹钟"
    screenshot("docs/screenshots/release_home_ready.png")
    print("  ✓ 回到前台权限自动刷新，权限横幅消失，系统闹钟已注册")

    # release 核心提醒可靠性：退到后台并杀掉进程后，系统 PendingIntent 仍然保留。
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(1)
    adb("shell", "am", "kill", PKG)
    time.sleep(1.5)
    alarms_after_kill = adb("shell", "dumpsys", "alarm").decode(errors="replace")
    assert PKG in alarms_after_kill, "release 进程被杀后系统闹钟丢失"
    print("  ✓ release 进程被杀后系统 PendingIntent 保持注册")


    # 1) 首页点击条目进入详情页（不是编辑页），标记已完成后返回首页与数据库核对。
    adb("shell", "am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER", "-n", f"{PKG}/.MainActivity")
    wait_text("ReleaseFlowTest")
    time.sleep(2)
    tap_target_safe("ReleaseFlowTest")
    wait_text("提醒详情")
    detail_xml = dump_ui()
    assert "重复方式" in detail_xml and "接下来 3 次提醒" in detail_xml, f"详情页缺少排程信息: {detail_xml[:800]}"
    assert 'hint="标题 *"' not in detail_xml, "点击条目错误地进入了编辑页"
    tap_target_safe("完成")
    wait_text("取消完成")
    time.sleep(1.5)
    screenshot("docs/screenshots/release_detail_page.png")
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)
    home_after_complete = wait_text("本次已完成 1 项")
    assert 'checked="true"' in home_after_complete, "首页勾选框未处于勾选状态"
    db_complete_rows = pull_db_query("SELECT title_snapshot FROM completion_records")
    assert db_complete_rows and db_complete_rows[0][0] == "ReleaseFlowTest", f"数据库无完成记录: {db_complete_rows}"
    print("  ✓ 点击条目进入详情页，勾选当前周期完成实时写库且首页勾选状态同步")

    # 2) 完成日历展示与撤销。
    tap_target_safe("完成日历")
    time.sleep(2)
    wait_text("完成 1 件事")
    cal_xml = dump_ui()
    assert "ReleaseFlowTest" in cal_xml, "日历当日列表未显示完成事项"
    screenshot("docs/screenshots/release_completion_calendar.png")
    tap_target("撤销")
    time.sleep(1)
    tap_target_last("撤销")
    wait_text("这一天还没有完成记录")
    cal_after = pull_db_query("SELECT COUNT(*) FROM completion_records")[0][0]
    assert cal_after == 0, f"撤销后完成记录未清除: {cal_after}"
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)
    print("  ✓ 日历展示当天完成事项，撤销完成后实时消失并同步数据库")

    # 3) 模拟点击系统通知（MainActivity 携带 reminder_id，与通知 PendingIntent 一致）进入详情页。
    real_id_rows = pull_db_query("SELECT id FROM reminders LIMIT 1")
    assert real_id_rows and int(real_id_rows[0][0]) > 0, "未找到数据库提醒行"
    real_id = int(real_id_rows[0][0])
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(1)
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity", "--ei", "reminder_id", str(real_id))
    deep_xml = wait_text("提醒详情", timeout_sec=15)
    time.sleep(2)
    deep_xml = dump_ui()
    assert "ReleaseFlowTest" in deep_xml, "通知深链打开的详情页标题不匹配"
    assert 'hint="标题 *"' not in deep_xml, "通知深链仍错误进入编辑页"
    adb("shell", "input", "keyevent", "4")
    time.sleep(2)
    print("  ✓ 携带 reminder_id 的通知点击链路进入提醒详情页而非编辑页")

    # 4) 设置页：电池优化与厂商自启动独立入口、自启动回退弹窗。
    tap_target("设置")
    wait_text("厂商自启动管理")
    settings_xml = dump_ui()
    assert "电池优化" in settings_xml and "厂商自启动管理" in settings_xml
    tap_target_safe("厂商自启动管理")
    wait_text("手动开启自启动")
    dlg_xml = dump_ui()
    assert "自启动管理" in dlg_xml, "自启动回退指引缺少品牌手动步骤"
    tap_target("知道了")
    time.sleep(1.5)
    print("  ✓ 设置页电池优化与厂商自启动入口正常，自启动回退指引弹窗正常")

    # 清理演示提醒并恢复常用时区，保持设备为干净可用状态。
    adb("shell", "setprop", "persist.sys.timezone", "Asia/Shanghai")
    adb("shell", "pm", "clear", PKG)
    adb("shell", "am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER", "-n", f"{PKG}/.MainActivity")
    print("\nRelease UI 端到端验收全部通过 ✓")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"\nRelease UI 验收失败: {exc}", file=sys.stderr)
        sys.exit(1)
