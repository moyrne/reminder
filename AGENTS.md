# AGENTS.md — 项目级协作指南

本文件面向在本仓库工作的 AI Agent 与开发者，约定必须遵守的构建方式、核心领域模型、原生边界以及收尾检查清单。

## 1. 项目结构与职责

- `lib/domain/`：纯 Dart 领域模型与计算（周期规则 `recurrence_rule.dart`、网格计算 `recurrence_calculator.dart`、DST 转换 `schedule_time_converter.dart`、当前周期实例与排序 `cycle_state.dart`）。不依赖数据库、Flutter Widget 或原生通道。
- `lib/application/`：用例编排与同步（`reminder_service.dart` 统一串行互斥、排程规划 `schedule_planner.dart`、后台无头同步 `native_schedule_sync.dart`、Riverpod providers）。
- `lib/data/`：Drift 数据库与仓储（当前 `schemaVersion = 3`）。数据库打开统一走 `openHealthyAppDatabase`（带 `PRAGMA quick_check` 自检、损坏隔离备份与重建）。
- `lib/platform/`：原生桥接口、通知权限、时区加载、后台维护入口。
- `lib/presentation/`：页面（`home/`、`detail/`、`calendar/`、`edit/`、`settings/`）与共享格式化 `formatters.dart`。
- `packages/reminder_native/` 与 `android/`：原生 FlutterPlugin 桥、AlarmManager 接收器、快照、看门狗与同步 JobService。

## 2. 构建、运行与测试：必须走 Makefile

先检查根目录 `Makefile` 是否存在；编译、测试、运行一律使用 `make` 目标，不要直接调用 `flutter build`、`flutter test`、`flutter run` 或二进制产物：

- 静态检查与格式化：`make analyze`、`make format`
- 单元 / Widget 测试：`make test`（或 `make test TEST_ARGS="..."` 过滤用例）
- 代码生成（修改 Drift 表后）：`make codegen`（记得递增 `schemaVersion`）
- 构建与安装：`make build`（release）、`make build-debug`、`make install`、`make install-release`、`make run`
- 设备端验收（默认 `DEVICE=emulator-5554`）：`make verify-release-ui`、`make verify-emulator`、`make test-integration`
- **CI**：GitHub Actions 工作流在 `.github/workflows/build.yml`（固定 Flutter `3.50.4`、JDK 21），通过 `make analyze`、`make test`、`make build` 执行，保持与本地 Makefile 行为一致，不要在 CI 里另写一套绕过 Makefile 的 Gradle/Flutter 命令；CI 的 shell 辅助逻辑封装在 `tool/ci/*.sh`，不要把大段脚本直接内联回 YAML。
- **本机环境配置**：`Makefile` 不改写 `HOME`；`FLUTTER_ROOT`、`ANDROID_HOME`、`JAVA_HOME`、`PUB_CACHE` 或可选 `FLUTTER_STORAGE_BASE_URL` 通过环境变量传入，或写在已被 `.gitignore` 忽略的 `Makefile.local` 中。不要把 `/home/<用户名>`、`/Users/<用户名>` 或本机 SDK/pub 缓存绝对路径写进任何跟踪文件、测试、注释或脚本回退分支。
- **临时文件与缓存目录红线（覆盖所有工具调用，不只限 `Makefile`）**：
  - 任何文件写入——包括 `bash` 工具直接执行的命令、临时备份/基线导出、`mktemp`、测试日志、截图、模拟器运行参数——临时产物与缓存一律放在项目根目录的 `.build/` 下，**严禁写入 `/tmp`、`/var/tmp` 或 `mktemp` 默认目录**，即使是一次性、沙箱绕行或用完即删的目录也不允许。
  - 不要依赖 `Makefile.local` 传递临时目录变量：`make` 之外的 `bash` 命令不会自动继承 `Makefile` 的 `TMPDIR`。所有涉及写临时文件的 `bash` 命令必须在开头显式执行：
    `mkdir -p "$PWD/.build/tmp" && export TMPDIR="$PWD/.build/tmp" TMP="$TMPDIR" TEMP="$TMPDIR"`
  - 调用 `mktemp` 必须显式指定目录或模板（如 `mktemp -d "$TMPDIR/backup.XXXXXX"`）；调用模拟器等非 `Makefile` 程序时，`ANDROID_TMP` 等工具专用临时变量也必须指向 `.build/tmp` 下的子目录。禁止从旧进程目录或历史日志中捡 `/tmp/...` 路径复用。
  - 本机沙箱若需要写 `~/.gradle`、`~/.android` 等标准目录，应在 DSH 的 `sandbox-policy` `additionalWritableRoots`（绝对路径，且会话处于 `workspace-write` 模式）中放行；跟踪的 `Makefile` 和仓库脚本中仍不得写死任何本机绝对路径或 `/tmp` 绕行路径，也不得改写 `HOME`。

  | 场景 | ❌ 禁止 | ✅ 正确 |
  |---|---|---|
  | 临时备份 / 对比基线 | `mktemp -d`、`git archive ... \| tar -x -C /tmp/xxx` | 先 `export TMPDIR="$PWD/.build/tmp"`，再 `mktemp -d "$TMPDIR/backup.XXXXXX"` |
  | 启动测试模拟器临时目录 | `ANDROID_TMP=/tmp/android-xxx` | `ANDROID_TMP="$PWD/.build/tmp/android-tmp"` |
- **版本号只能人为变更**：`pubspec.yaml` 的 `version`（含 versionCode）只能由用户人工修改。Agent 编译、打 APK、安装与模拟器验收一律使用仓库当前版本，不得自行递增、临时改写或在打包命令/脚本中注入新版本号。
- **每次改动必须到模拟器实测，且使用有头模拟器**：任何代码、UI 文案或行为改动后，除 `make format`、`make analyze`、`make test` 外，还必须通过 Makefile 编译 APK 并安装到模拟器实际运行核验（如 `make verify-release-ui`，或安装后打开改动页面操作确认）。模拟器必须以**有头模式**运行（窗口在图形会话中可见，启动参数禁止加 `-no-window` 等无头开关），以便直接观察与截图确认界面渲染、横幅和系统弹窗；不得只用宿主机单元/Widget 测试代替模拟器实测。执行 `pm clear` 前仍须确认目标为测试模拟器。

设备操作边界：
- `make verify-*`、`make test-integration` 以及验收脚本会执行 `pm clear` **清空目标设备应用数据**。执行前先确认目标确实是测试模拟器/设备，不要擅自对用户真机或正在使用的个人模拟器执行清数据测试。
- 不要擅自动 `~/.android` 下个人 AVD 的快照/锁文件。需要自建模拟器时优先询问用户；专用测试模拟器的 AVD 目录只在运行时通过 `ANDROID_AVD_HOME` 环境变量传入，不把本机绝对路径写入仓库文件。
- 沙箱内启动模拟器打开 `/dev/kvm` 或读取受限路径被拦截时，按沙箱审批流程申请权限，不要绕过或反复盲目重试。
- `make verify-release-ui` 会自动覆盖 `docs/screenshots/*.png` 跟踪截图，属预期行为，提交前留意 diff。

## 3. 核心领域模型与排程约定

### 挂钟时间与固定网格
- `Reminder.startLocal` 表示**本地挂钟年月日时分**（存放在 UTC 容器中，但只读年月日时分字段，不当绝对瞬间用）。实例在指定时区的实际触发瞬间通过 `toZonedTime` 转换；夏令时空洞逐分钟向后探测到第一个有效时刻。
- 周期网格始终以 `startLocal` 和 `RecurrenceRule`（`once` / `daily` / `weekly` / `monthly`，支持 `interval` 与 `endLocalDate`）计算，**锚点固定，不因勾选完成、延迟触发或手动跳过而平移**。
- `nextTriggerAfter` 返回严格晚于参考时间的触发点；关机错过的周期不连续补发；一次性提醒有 30 秒立即投递宽限（`kOnceImmediateGraceSeconds`）；每次排程未来队列上限为 64 条（`kScheduleHorizonCount`）。当前规则每个本地日期最多触发一次（单时分模型）。

### 当前周期实例与勾选（当前实现，修改前务必对齐）
- **当前实例计算** `computeCycleState`（`lib/domain/cycle_state.dart`）：
  - 按全局刷新时刻 `refreshMinutes`（默认 04:00，`AppSettings.refreshMinutes` 存于 SharedPreferences `settings_refresh_minutes`，设置页「刷新时间」`refresh_time_tile` 可改）划分刷新窗口：当前实例取当前窗口起点（最近一个已到达的本地刷新时刻）之后含起点的第一个网格触发点；窗口起点后无网格触发点时回退到最近一个已过去的触发点。当前实例窗口只由当前时间和刷新设置决定，**与完成记录无关**——因此点击勾选或取消只改变完成状态，绝不会把当前实例换成下一次任务。
  - 窗口内推进前，若当前实例时间已过触发时刻且未勾，状态为 `firedUnconfirmed`（已提醒未确认）；未触发未勾为 `upcoming`；已勾且未触发为 `skippedUpcoming`、已勾且已过触发时刻为 `completed`；停用非完成项为 `disabled`。
- **勾选与通知规则** `ReminderService.setCurrentCycleCompleted`：
  - 未开始实例勾选：写完成记录并触发排程重算，由于排程只生成晚于 `now` 且未被排除的未来候选，本次通知被自然取消；下一次取固定网格上的下一未跳过实例。
  - 已提醒未确认实例勾选：写完成记录即可，过去时间不在候选队列中，因此不会取消或改动任何未来通知。
  - 取消勾选：删除当前实例日期对应的完成记录；原触发时刻未到时恢复本次通知（限启用中的提醒或未过期的 `once`），已过时不补响过去。
- **完成记录日期语义（容易写错）**：`CompletionRecord.localDate` 存的是**实例原定触发的本地日期**（`yyyy-MM-dd`），**不是点击勾选那天的日期**；实际勾选时刻存在 `completedAtUtc`。跨零点确认昨晚实例时，记录归入昨晚日期，日历也显示在昨晚那一格。
- **排程排除集合 `excludedLocalDates`**：参数与 SharedPreferences 镜像字段名仍为 `excludedLocalDates`（兼容签名未改），但实际传入的是该提醒**已完成实例的原定日期中 `localDate >= todayKey` 的子集**；`computeSchedulePlan` 只用它们过滤未来候选，过去日期不影响排程。
- **启用状态与停用分离**：勾选完成（包括一次性提醒）不把 `enabled` 改成 `false`；一次性无剩余排程时写空触发队列给原生保留快照与 `enabled`。只有用户手动停用、删除或规则自然无排程清理路径才走原有停用/取消通知逻辑。
- **首页排序**：首页用 `sortCycleItems` 而不是 `ReminderRepository._mapAndSort` 的结果顺序，四组依次为：已提醒未确认（按实例原定时刻升序）→ 未开始（按 `nextNotifyUtc` 升序）→ 当前实例已完成/已跳过（按实例原定时刻升序）→ 停用。
- **文案约定**：周期状态与按钮文案使用具体日期时间，不使用「今天 / 明天」指代周期（日历页「今天 / 回到今天」翻月导航除外）；首页完成态仅以勾选框与标题置灰表达，不显示「已完成 / 未完成 / 已跳过 / 待确认」等状态文字（副标题也不加「原定」前缀）；仅对已提醒未确认（`firedUnconfirmed`）项给整张卡片加主题色 `1.5` 描边，并在卡片左上顶边框线上骑线放置实心 `已提醒` 小胶囊（Key `reminded_badge_<id>`，不进标题行）；详情页顶部用单个状态 Chip（Key `detail_completion_chip`）按已勾 / 已提醒未确认 / 其余未勾分别展示 `已完成` / `已提醒` / `未完成`（后两者中的 `已提醒` 与 `已完成` 同用主题色浅底高亮），与底部 `完成` / `取消完成` 动作按钮配合，不再另设 `本次状态` 信息行或其他细分状态标签。其余界面文案风格遵循第 5 节「用户可见文案风格」约定。

## 4. 原生与数据库边界（改动不可越界）

- **唯一 SQLite 拥有者**：只在主 Dart isolate 打开唯一 `AppDatabase` 实例。后台 Job 无头 isolate（`lib/platform/background_sync.dart`）**绝不导入或打开 SQLite**，只读 SharedPreferences 规则镜像。
- **规则镜像与快照**：SharedPreferences 规则镜像名为 `reminder_rules`（文件 `reminder_rules.xml`），主进程每次数据库变更后在 `finally` 中刷新。原生快照存于 `reminder_snapshots`。
- **原生职责**：每条提醒只维护一个系统 `PendingIntent` 和最多 64 个触发时间戳队列；原生触发**绝不直接写 SQLite**，只记录 `lastTriggerMillis` / `nextTriggerMillis` / `autoDisabled` 到快照，由主进程 `syncFromNativeSnapshots()` 合入并顺带重算已过期 `nextTriggerUtc` 的启用提醒。
- **通知清理**：`cancelReminder` 只取消闹钟与快照、不清除已展示通知；`cancelNotification` 只在业务层显式调用（删除、手动停用、保存后无剩余排程时），勾选完成和后台同步不应擦除用户未读通知。
- **通知渠道**：当前主渠道 ID 是 `reminder_alarm_high_v2`；旧 `reminder_default` 会被原生主动删除，不要再用作新通知渠道。`android_alarm_manager_plus` 只用于周期性后台维护触发，不参与主提醒投递；精确闹钟主路径使用 `setAlarmClock()`。
- **Dart 后台同步**：`synchronizeNativeSchedulesFromMirror` 与前台 `synchronizeAll` 都通过 `computeSchedulePlan` 和同一套 `excludedLocalDates` 语义计算未来队列，保证前后台结果一致。

## 5. UI 与测试约定

### 用户可见文案风格（强制约定）

所有直接展示给用户的文字——页面/弹窗标题、列表与卡片标题及副标题、Chip/状态标签、按钮与开关文案、横幅、日期/时间选择器提示、SnackBar，以及业务层返回给 UI 直接展示的 `message` / `warning` / `lastError`——都必须遵守以下规则：

1. **只说用户关心的结果，不说实现机制**：告诉用户「能不能用、会不会延迟、该怎么操作」，不解释底层调度方式、数据结构或系统 API 行为。
2. **禁用内部实现名词**：用户可见文案中不得出现 `精确闹钟`、`非精确（调度/提醒）`、`非精确降级`、`系统闹钟注册/取消`、`周期锚点`、`提醒实例`、`排程`、`SQLite`、`原生快照`、`看门狗`、`JobService`、`requestCode`、`通知渠道 ID` 等词。
3. **状态短词化**：开关与权限状态优先用 `已开启`、`未开启`、`已关闭` 等短词；状态正常时不附加原理性长句；操作按钮直接用动作词（`去授权`、`重试`），旁边已有 `重试` 按钮时错误提示不再重复写「请点击重试」。
4. **不往标签里塞长括号说明**：规则与兜底逻辑如需说明，收进下方预览、按需打开的对话框或专门帮助入口；界面已展示预览的，不再用文字重复解释。
5. **排障例外**：代码注释、`///` 文档、`AGENTS.md` 本文、测试名称/`reason`、脚本 `print` 日志、`DiagnosticLogPage` 页面内部的诊断字段与复制出的日志文本面向开发者或工程排障，允许保留技术词，不强制套用人话化。

| 场景 | ❌ 避免 | ✅ 推荐 |
|---|---|---|
| 准时开关未授权权限 | 精确闹钟权限未授权：当前自动降级为非精确调度，可能延迟 | 未授权，提醒可能延迟 |
| 周期日期说明 | 周期起始日期与提醒时间（起始日期作为周期锚点，未来实际提醒以下方预览为准） | 周期起始日期与提醒时间 |
| 首页权限横幅 | 未授权精确闹钟，提醒将使用非精确调度，可能有所延迟。 | 未开启准时提醒权限，提醒可能延迟。 |
| 卡片错误红字 | 系统闹钟注册失败，请点击重试 | 提醒开启失败 |

- 详情页结构：右上角 `⋮` 溢出菜单（`detail_more_button`）内含 `编辑`（`detail_edit_button`）、`停用`/`启用`（`detail_toggle_enabled_button`）、`删除`（`detail_delete_button`）；底部 `Scaffold.bottomNavigationBar` 固定单个全宽 `完成`/`取消完成` 按钮（`detail_complete_button`）。
- 设置页结构：「提醒可靠性检查」卡与设置页 `10 秒测试提醒` 按钮已移除；诊断日志唯一入口为单个 `ListTile`（Key `open_diagnostic_log_button`，标题 `诊断日志`），点击跳转 `DiagnosticLogPage`。电池优化入口不展示白名单状态副标题。
- 重命名或移动带 Key 的控件前，先全局搜索该 Key 在 `test/` 与 `tool/` 中的引用；菜单项收起时不在组件树中，测试需先打开菜单再点击，并注意 SnackBar 遮挡点击。
- 修改任何用户可见文案后，必须按第 6 节全局搜索旧字符串（覆盖 `test/` 断言与 `tool/verify_release_ui.py` 的 `tap_target` / `wait_text` / `full_banner` / `print`），同步所有硬编码匹配点。

## 6. 收尾自检清单（防止文档与描述漂移）

每次改动涉及行为、字段语义、按钮文案或测试数量时，提交前必须完成：

1. 运行 `make format`、`make analyze`、`make test`，并按第 2 节要求通过 Makefile 编译当前版本 APK 到**有头模拟器**实测（如 `make verify-release-ui` 或安装后核验改动页面）；不得只跑宿主单测，也不得自行修改版本号。
2. 同步检查定义处与周边的 `///` 注释（尤其是枚举值、字段 `localDate`、仓储排序方法），不只改正在编辑的那一行注释。
3. **全局搜索过时关键词**（范围必须覆盖 `README.md`、`AGENTS.md`、`lib/`、`test/`、`tool/`，不要只搜 `lib/`），例如：
   - 改完成语义时搜：`今日完成`、`勾选今天`、`取消今日`、`顺延`、`excludedLocalDates`、`今天 `、`明天 `；
   - 改布局/按钮文案时搜按钮文字与所有 `Key(...)`，同时检查 `tool/verify_release_ui.py` 的 `tap_target`/`wait_text` 与 **`print` 日志文案**；
   - 改表结构时核对 README/AGENTS 中的 `schemaVersion` 描述，不再靠记忆写死测试用例总数。
4. 最小改动：不顺手重构无关代码、不改无关注释格式、不删除既有死代码（除非由本次改动直接造成未使用）。`android/key.properties` 与密钥库文件不得提交、打印或改动。
5. **临时目录自检**：确认本次操作未在 `/tmp`、`/var/tmp` 留下任何新建文件或目录（若有必须立即清理），所有临时产物均落在 `.build/` 下，且未把 `.build/` 本机路径写回跟踪文件。
