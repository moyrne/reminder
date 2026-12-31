# 提醒（Reminder）

[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE)

基于 Flutter 的本地安卓提醒应用，离线使用，数据保存在本机 SQLite。支持 Android 8.0（API 26）及以上。

## 功能特性

- **周期规则**：仅一次、每天 / 每 N 天、每周 / 每 N 周指定星期（可多选）、每月 / 每 N 月指定日期或每月最后一天；支持永不结束或指定结束日期（结束当天有效）。编辑页实时预览接下来 3 次提醒。
- **当前周期完成勾选**：
  - 当前实例按全局刷新时间划分窗口（默认每天凌晨 04:00，可在设置页「刷新时间」修改）；当前实例取当前刷新窗口起点之后的第一个排程触发点，在窗口内勾选或取消只改变完成状态，不会切换成下一次任务，到下一个刷新时刻才推进到下一实例（未确认的旧实例不追讨滚存）。
  - 当前实例未开始时勾选会取消本次定时通知（下一次取固定周期网格上的下一未跳过实例）；已提醒未确认时勾选只记录完成，不影响后续通知；取消勾选在原触发时刻未到时恢复本次通知。
  - 首页列表按「已提醒未确认 → 未开始 → 当前周期已完成 → 已停用」分组排序，显示具体日期时间。
- **完成日历**：按月查看每天的完成记录、显示完成时刻并支持撤销。完成记录按实例原定日期归类，保存标题与备注快照，原提醒删除后仍可回看。
- **提醒详情页**：底部固定显示「完成 / 取消完成」主按钮；右上角下拉菜单提供编辑、停用 / 启用、删除；出错时可重试。
- **后台投递与恢复**：原生 `AlarmManager` 维护提醒队列，进程被杀后照常投递；重启、覆盖安装、时钟或时区变化后自动恢复校准；数据库损坏时自动隔离备份并重建。提供精确闹钟权限引导（权限不足自动降级非精确闹钟）。
- **隐私**：所有数据仅保存在本机，无账号、云同步或第三方分析 SDK。

## 构建与测试（Makefile）

构建、运行和测试请统一通过 `Makefile` 执行：

```bash
make deps           # 拉取依赖
make analyze        # 静态分析
make format         # 格式化代码
make test           # 单元与 Widget 测试
make build-debug    # 构建 debug APK
make build          # 构建 release APK，并复制为 dist/reminder-v<版本号>.apk（版本号取自 pubspec.yaml）
make run            # 在默认设备 emulator-5554 上运行（可用 DEVICE=... 指定）
make install        # 构建并安装 debug APK 到设备
make install-release# 构建并安装 release APK 到设备
```

需要连接 Android 模拟器 / 真机（默认 `emulator-5554`，会清空目标设备上的应用数据）的验收命令：

```bash
make verify-release-ui  # release APK 安装与 UI 端到端验收（会刷新 docs/screenshots 截图）
make verify-emulator    # 多组后台存活 / 重启 / 时区 / 权限撤销 / 损坏恢复等可靠性场景
make test-integration   # 设备端前台存活、闹钟齐发与并发压测
```

环境要求：JDK 21+（AGP 9.3.1 构建需要）、Android SDK（`ANDROID_HOME`）。签名方面：存在 `android/key.properties` 与对应密钥库时 release 使用正式签名，缺失时自动回退 debug 签名便于本地构建。

Makefile 不会改写 `HOME`，也不会把 SDK 或缓存写死到固定 `/tmp` 目录。`FLUTTER_ROOT`、`ANDROID_HOME`、`PUB_CACHE` 可通过环境变量指定；未指定时会自动探测（依次参考 `PATH` 中的 `flutter`、`android/local.properties` 与系统默认 SDK 目录，`PUB_CACHE` 默认 `~/.pub-cache`）。

如果本机工具链不在默认 `PATH` 中，可在根目录创建已被 git 忽略的 `Makefile.local`（只在本机使用，切勿提交）：

```makefile
FLUTTER_ROOT := /path/to/flutter
ANDROID_HOME := /path/to/android-sdk
JAVA_HOME := /path/to/jdk-21
# 可选：仅在需要国内镜像时本机启用；CI 默认使用 Flutter 官方源。
export FLUTTER_STORAGE_BASE_URL := https://storage.flutter-io.cn
```
