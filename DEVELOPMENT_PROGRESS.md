# Typeball 双端开发进度

- 起始基线提交：`2952b66`（Record the acceptance of R40-R44）
- 开发计划：`Typeball_Development_Plan.md`（由 `cp -n` 从 `/tmp/typeball-handoff.sOJMbCl3/` 复制，未覆盖已有文件）
- 保留 `IMPLEMENTATION_PLAN.md` 中 R1–R44 历史验收记录，未修改该文件。
- 工作方式：本地可审查变更集；未执行 `git push`，未发布应用，未上线真实支付。
- 日期：2026-12-26 ～ 2026-12-27

## 总体进度

| 阶段 | 任务 | 状态 |
| --- | --- | --- |
| P0 | 04a 性能基准与测试基础设施（专用宿主、可控时钟、阶段埋点、模拟性能基线） | 已完成（模拟器与自动化部分）；真机基线测量待 04b/04c 真机条件 |
| P0 | 01 英文候选立即完整提交（01a 复现/向量、01b 即时一次提交、01c 动画解耦与取消） | 已完成并通过双端自动化回归（真机未测，见待验证清单） |
| P0 | 05 敏感输入隔离、02 中文纠错/联想、03 首页试打、04b–04c 真机复测 | 未开始（按计划依赖顺序后续推进） |
| P1–P3 | 09、06、07、08、10、12、11、13–17 | 未开始 |

## 环境说明

- **iOS**：Xcode 27.2。单测与部分 UI 测试在 `iPhone 17e` 模拟器（iOS 27.2，UDID `035A92DC-…`）执行；分组干净模拟器为 `Typeball-UI-Clean` 与 `Typeball-UI-Base`（均为 iOS 27.2，iPhone 17e 型号）。**无 iOS 真机条件**。
- **Android**：JDK 使用 Android Studio 自带 JBR 25（系统默认 `java` 为 11，所有 Gradle 命令显式设置 `JAVA_HOME`）。模拟器 `Pixel_9_Pro`（Android 16 / API 36，`emulator-5554`）。**无 Android 真机条件**。
- 拼音词库 `Vendor/pinyin-data/build`（26 个方案）、`next.sqlite`、双端 `librime` 均已就绪；`xcodegen` 位于 `/opt/homebrew/bin/xcodegen`，新增源文件后已运行 `bash iOS/Scripts/generate-project.sh`。
- 模拟器性能受宿主机负载影响，所有耗时数字均为**模拟器**数据，不能替代真机验收。

## 基线复测（改动前代码实测）

| 检查 | 设备 / 环境 | 结果 |
| --- | --- | --- |
| iOS `TypeballTests` 全量单测 | iPhone 17e 模拟器（iOS 27.2） | 330 项，0 失败（测试耗时 32.04 s） |
| Android `:core:test` | JVM（JBR 25） | 182 项，0 失败 |
| 拼音检查 `--check` / `--check-touch` / `--check-next` | 本机预编译词库 | 首选 93.1%、前五 98.0%；误触前五 67.3%；下一词前三 15.0% / 前五 20.2%（与计划基线表一致） |
| 01 旧行为实证（01a 复现依据） | Android `:core` 基线测试 + 代码审查 | 基线测试 `TypingSessionTest.completionTypesOneCharacterAtATime` 在基线 182 项中通过，且明确断言点选后 0 ms 宿主只有 `"my pock"`、115 ms 只有 `"my pocke"`（随后每 0.115 s 补 1 字）；iOS 旧测试 `testSuggestionAtOnceAndKeyByKey` 固定 `animates=true` 时字球按 `[1,2,3,4]` 分次移动。证明真实键盘在回调结束时并未提交完整单词，未提交字符由 `pendingText` 与 115 ms 定时器持有，发送/切框/移光标时会丢尾或写错位置。 |

---

## 04a 性能基准与测试基础设施

- **任务编号**：04a（只完成 04a；04b、04c 按依赖留待真机复测阶段）
- **当前状态**：已完成模拟器侧基础设施与自动化基线，复选框已在计划中勾选；真机指标未测。

### 实现方案

1. **阶段追踪器（双端同义）**：新增 `KeyboardPerfTrace`，事件为 `touch`（触摸/候选点选入口）、`keyDownFirstFrame`（按下后第一帧渲染完成）、`textCommit`（向代理提交非空文本）、`candidatesShown`（候选栏/拼音候选非空展示）、`keyboardFocus` / `keyboardReady`（键盘可用阶段）；耗时区间为 `candidateCommit`、`candidatesRefresh`、`keyboardAppear`。
   - **iOS**：使用 `OSSignposter`（subsystem `com.clothpath.typeball`，category `KeyboardPerf`）发出事件与区间，供 Instruments 分析。时钟 `clock` 可注入（默认 `CACurrentMediaTime()`）。内存环形缓冲上限 4096 条，只存阶段枚举与时间戳，**绝不记录按键、正文或宿主名称**。提供 `intervals` 配对与 `percentile` 统计。
   - **Android**：`core` 内纯 Kotlin `KeyboardPerfTrace`（无 Android 依赖，时钟可注入），`KeyboardService` 设置 `spanListener` 将区间桥接到 `android.os.Trace.beginSection/endSection`（区间名 `typeball.candidateCommit`、`typeball.candidatesRefresh`、`typeball.keyboardAppear`），供 Perfetto 与 Choreographer 帧时序对照。
   - **落点**：iOS 在 `MechanicalKeyboardView`（手动触摸、displayLink 首帧）、`TypistKeyboardController`（插入/拼音上屏、候选刷新区间、点选候选、`keyboardWillAppear`）、`TypistKeyboardContainerView` / 候选栏（候选展示）、`KeyboardViewController.viewWillAppear`；Android 在 `MechanicalKeyboardView`（触摸、`Choreographer` 首帧）、`TypingSession`（插入/拼音上屏、候选刷新、点选候选、`keyboardDidAppear`）、`KeyboardService.onStartInputView`。
2. **可控时钟与模拟宿主**：
   - iOS 控制器新增 `completionTicker` 定时器工厂（默认行为与原 `Timer` 一致），测试注入 `ManualTicker` 并用 `nowProvider` 同步时钟，确定性推进 0 / 50 / 115 ms；Android 复用既有 `FakeScheduler` 与可注入的 `KeyboardPerfTrace.clock`。
   - iOS 新增测试代理 `ScriptedHostProxy`（维护光标前后全文，支持 `partialWindow` 部分上下文、`withholdsContext`、模拟发送清框、切 `documentID` 换框、移动光标、统计插入/删除次数与载荷）；Android 扩展 `FakeProxy`（`partialWindow`、`insertedPayloads`、`deletes`、批量配对记录）。
3. **专用宿主（覆盖 04a 全部字段类型）**：
   - **iOS**：`PerformanceHostViewController`（仅启动参数 `-ct-perf-host` 进入，`SceneDelegate` 钩子，不改变普通用户首页），含普通、多行、网址、邮箱、数字、密码（secure）、部分上下文（`PartialContextTextField` 仅向文本输入协议返回光标前末尾 16 字符）7 类输入框及 Send 按钮；带 `accessibilityIdentifier`（`perf.field.*`）与 VoiceOver `accessibilityLabel`，已验证浅/深外观与英文键盘显示。
   - **Android**：扩展 debug 源集 `FieldsActivity`，含 `plain`、`multiline`、`url`、`email`、`search`、`password`、`number`、`number_password`、`private`（禁止学习）、`partial`（`InputConnectionWrapper` 只返回光标前末尾 12 字符、光标后 8 字符）、`terminal`（TYPE_NULL 键码目标），并修正状态栏图标对比度。
4. **性能与输入强度测试**：
   - 双端新增 `04a` 性能基准测试：200 次候选点选测提交与候选显示、50 次热唤起可用阶段。
   - 双端新增“每秒 10 键持续 60 模拟秒”（600 个键/候选混合事件，开启补打动画）压力测试：断言每一步宿主文本都与独立期望值逐字一致，停止后无迟到补字、无重复漏字乱序。

### 修改文件（04a 部分；与 01 共用文件一并列于 01）

- 新增：`iOS/Shared/Core/KeyboardPerfTrace.swift`、`android/core/src/main/kotlin/com/clothpath/typeball/core/KeyboardPerfTrace.kt`
- 新增宿主：`iOS/Typeball/PerformanceHostViewController.swift`、`iOS/Typeball/SceneDelegate.swift`（启动参数分支）
- 修改宿主/埋点：`iOS/MechanicalUI/MechanicalKeyboardView.swift`、`iOS/Shared/UI/TypistKeyboardContainerView.swift`、`iOS/KeyboardExtension/KeyboardViewController.swift`、`android/app/src/debug/kotlin/com/clothpath/typeball/ime/FieldsActivity.kt`、`android/app/src/main/kotlin/com/clothpath/typeball/keyboard/MechanicalKeyboardView.kt`、`android/app/src/main/kotlin/com/clothpath/typeball/ime/KeyboardService.kt`
- 测试：`iOS/Tests/TypingSimulator.swift`（模拟代理与手动时钟）、`iOS/Tests/EnglishCommitTests.swift` 中 04a 追踪与基准用例、`android/core/src/test/kotlin/com/clothpath/typeball/core/EnglishCommitTest.kt` 中 04a 用例

### 自动化测试结果与性能对比（模拟器）

| 指标（模拟器） | 样本量 | P50 | P95 | 最大值 | 说明 / 口径 |
| --- | --- | --- | --- | --- | --- |
| iOS 候选后缀一次提交耗时（`touch` 到 `textCommit`） | 200 | 0.061 ms | 0.110 ms | 0.211 ms | 控制器点选到模拟代理写入完成（不含真实扩展 IPC 往返） |
| iOS 点选/输入到候选条非空展示（模拟宿主） | 200 | 0.651 ms | 2.217 ms | 5.816 ms | 目标为词库就绪时 ≤50 ms（模拟器内远低于目标；真机另测） |
| iOS `keyboardWillAppear` 可用阶段（focus→ready） | 50 | 0.023 ms | 0.079 ms | 0.133 ms | 控制器层热唤起可用回调耗时，非完整进程冷启动 |
| Android 核心 `touch→textCommit`（`:core` JVM 模拟宿主） | 200 | 0.010 ms | 0.024 ms | 0.727 ms | 核心会话+FakeProxy 微基准（首字 JIT 影响最大值） |
| Android 真实 IME 点选候选到提交（模拟器 `FieldsActivity`） | 单次实测记录 | — | — | 4.878 ms | `EnglishCandidateImeTest` 内读取 `KeyboardPerfTrace` 的 `TOUCH`→`TEXT_COMMIT` 区间（debug 构建、单次） |
| 改前完整词上屏耗时（旧 0.115 s 定时器推算口径） | — | — | — | — | `hel→hello` 后缀 2 字 + 空格需约 230 ms 才补完；长词 17 字符后缀需约 1.84 s；现改后 0 ms 即完整，提交执行本身毫秒级 |

性能改善主要来自消除逐字定时器等待，而不是提高引擎算力；真机冷/热启动、P95 触摸至首帧、外录起声延迟、120 Hz 慢帧与内存峰值均需真机复测（04b–04c）。

### 验收结果与待解决问题

- 04a 基础设施项在计划中已标 `[x]`；模拟器测试全部通过。**04b、04c 保持未勾选**。
- 待解决：真机低配/近期设备各一台的性能与内存基线、Instruments 帧分析、Perfetto 对照、蓝牙/扬声器外录延迟（须真机条件）。

---

## 01 英文候选立即完整提交（01a、01b、01c）

- **任务编号**：01（01a、01b、01c 一并交付；用户明确要求完成英文候选即时提交的复现、实现与双端回归）
- **当前状态**：已完成，复选框 01a/01b/01c 已勾选（真机未测）。

### 实现方案

1. **01b 一次即时提交（复用原非动画路径）**：
   - `host == .keyboardExtension`（Android `KEYBOARD_EXTENSION`）时，`selectCandidate` 不再进入 `pendingText` + 115 ms 定时器逐字补字路径，与 `animatesCompletions=false` 共用原即时路径：先按上下文快照校验，按 `sharedPrefixLength` 删除多余字符，**一次 `insert`/`insertText` 插入剩余后缀与可选空格**，只调用一次 `updateUndo`、`rememberAutomaticBoundary`、`refreshCandidates()`（撤销、自动空格边界与 R34 字球净位移只更新一次）。
   - 真实扩展不再持有未提交字符：候选回调返回时 `proxy` 中已经是完整单词。
2. **01c 纯表现动画与立即取消**：
   - 开启“候选动画”（原 `animatesCompletions` 设置，存储键 `clothtype.animateCompletions` 不变）时，仅在真实键盘额外调用 `startCompletionAnimation(suffix)` 与 `stepCompletionAnimation`，只调用 `animateCompletionCharacter`（纯键帽/字球表现，impact 为空闭包，不写代理、不触发 `followCaret` 二次进位）。文字已经提交，因此动画队列 `completionAnimationChars` 与旧 `pendingText` 完全分离。
   - 取消规则：手动触摸键盘（`onManualTouch`）、按任意键（`handleKey`）、设置面板打开（`toggleSettingsPanel`）经 `finishPendingCompletion`/`handleKey` 走到 `stopCompletion()`；收起键盘（`keyboardWillDisappear`）与 `attach` 新代理调用 `stopCompletion()`；外部 `textDidChange` 上下文/文档不再匹配 `completionContextMatches` 时也停止。取消只调用 `cancelPlayback()` 与停表，**不补写任何文字**。
   - 试打台 `IN_APP_DEMO` 保持原有逐键击打上屏演示（专门测试 `testTrialPageStillDemonstratesKeyByKey` 验证：回调后立即读仍只有原前缀，随 RunLoop 动画逐字出现完整词）。
3. **Android 同连接批量编辑（`InputConnectionProxy`）**：
   - `TypistTextProxy` 新增默认空实现的 `beginBatchEdit()`/`endBatchEdit()`；`TypingSession.selectCandidate` 即时分支用 `try/finally` 包住替换过程（删除 + 单次插入在同一批量内）。
   - `InputConnectionProxy` 在首次 `beginBatchEdit` 时捕获唯一的 `InputConnection` 实例并记录其 `beginBatchEdit()` 成功才置 `batchConnection`；批量深度计数支持嵌套；`editConnection()` 在批量内**只返回该捕获实例，绝不重新调用 `connection()` 获取新连接**，`endBatchEdit()` 也只在该捕获实例上配对调用。任一 `commitText`/`deleteSurroundingText` 等返回 false 时置 `batchFailed = true` 并停止本批次后续编辑（`refused()`），`endBatchEdit` 后复位恢复常态。缓存 `before`/`selStart`/`echoes` 仅在底层调用成功后更新，`onEdit` 照旧触发核对。
4. **设置文案准确性（`MachineSettingsView`）**：
   - 原“候选词补打：直接输入 / 逐键输入”在真实键盘已不再逐字上屏，改为“候选动画：关闭 / 开启”（英文 `Candidate animation / Off / On`）。
   - 覆盖 iOS `Localizable.xcstrings`（en、zh-Hans、zh-Hant 齐全且 zh-Hant=zh-Hans=key 遵循 R27 测试规则）与 Android `values`、`values-zh`、`values-b+zh+Hant`（`values-zh` 与繁体文件保持字节一致，通过 `InterfaceTextTest`）。旧偏好键与布尔值完全保留，升级不丢用户设置。

### 修改文件

- iOS：`iOS/Shared/UI/TypistKeyboardController.swift`、`iOS/Shared/UI/MachineSettingsView.swift`、`iOS/Shared/Resources/Localizable.xcstrings`
- Android：`android/core/src/main/kotlin/com/clothpath/typeball/core/TypingSession.kt`、`android/core/src/main/kotlin/com/clothpath/typeball/core/TypistTextProxy.kt`、`android/app/src/main/kotlin/com/clothpath/typeball/ime/InputConnectionProxy.kt`、`android/app/src/main/res/values/strings.xml`、`android/app/src/main/res/values-zh/strings.xml`、`android/app/src/main/res/values-b+zh+Hant/strings.xml`
- 共享向量与测试：
  - 新增 `testdata/candidate-commit.json`（26 条事件脚本向量，由 Swift 生成，Android 读取同一 JSON 断言；用 `TEST_RUNNER_UPDATE_VECTORS=1` 仅在 `testCandidateCommitVectors` 单测上生成一次，未覆盖 `candidates.json` 或任何旧向量）。
  - 新增 `iOS/Tests/CandidateCommitHarness.swift`、`iOS/Tests/EnglishCommitTests.swift`（12 项单测）、`iOS/UITests/PerfHostAndCommitTests.swift`。
  - 新增 `android/core/src/test/kotlin/com/clothpath/typeball/core/EnglishCommitTest.kt`（12 项单测）、`android/app/src/androidTest/kotlin/com/clothpath/typeball/ime/EnglishCandidateImeTest.kt`（3 项真实输入法设备测试）。
  - 更新固定旧行为的测试：`iOS/Tests/ControllerTests.swift`（拆为真实键盘一次提交/一次净位移与试打台逐字演示两项）、`android/core/src/test/kotlin/com/clothpath/typeball/core/TypingSessionTest.kt`、`BallStepTest.kt`。
  - Android 设备代理测试：`InputConnectionProxyTest.kt` 同文件新增 `InputConnectionBatchTest`（同连接配对 + 禁写新连接 + 批量内失败停止与批量后恢复）。
  - 测试支撑：`iOS/Tests/TypingSimulator.swift`、`iOS/Tests/SharedVectorTests.swift`、`android/core/src/test/kotlin/com/clothpath/typeball/core/TestSupport.kt`、`SharedVectorTest.kt`。
  - 工程：`iOS/project.yml` 未变（目录即成员），由脚本重生成 `iOS/Typeball.xcodeproj/project.pbxproj`。

### 自动化测试结果

- **iOS `TypeballTests` 全量**：344 项，0 失败，`EXIT=0`（基线 330 项 + 净增 14 项）。其中含全部 12 项 `SharedVectorTests`（`candidates.json` 原样通过，`candidate-commit.json` 26 条双端一致）、`EnglishCommitTests` 12 项、拆分的两项候选位移/试打演示测试、LocalizationTests 与 InterfaceText 相关检查。
- **iOS 模拟器 UI 测试**：
  - 环境机制确认：`GuideWorkflowTests.testEnabledEnglishGuide` 固定以 `-AppleKeyboards "(com.clothpath.typeball.keyboard)"` 启动。模拟器**未**在系统设置添加 Typeball 键盘时，系统仍用 Apple 键盘，`app.keyboards` 存在，该用例通过；模拟器**已**启用 Typeball 时，该参数使第三方扩展激活，而第三方键盘扩展在宿主进程不暴露 `XCUIElementTypeKeyboard` 容器（即 §5.1 历史记录现象），`app.keyboards` 查询为空导致第 51 行断言失败。因此两组按模拟器前置状态分组执行并如实记录：
  - A 组（`Typeball-UI-Base` 干净模拟器，未在系统设置添加 Typeball）：12 项既有 UI 测试 `12 项，0 失败，0 跳过，单轮全部通过（`Executed 12 tests, with 0 failures`，`UI_BASE12_EXIT=0`，耗时 373.78 s；模拟器 UDID `09CC0A8E-…`）`（结果 XML/日志：`/tmp/typeball-ios-ui-base12.log`）。
  - B 组（`Typeball-UI-Clean`，已通过系统“设置”正式添加 Typeball 键盘）：新增 `PerfHostAndCommitTests.testPerfHostFieldsAndEnglishCandidateImmediateCommit`（在 `-ct-perf-host` 中聚焦普通框，点按 Typeball 键 `p o c` 后点 `Pocket`，立即读到完整单词、300 ms 后不变、立即切邮箱框无补打尾巴、密码框可聚焦）在该干净启用模拟器 `Typeball-UI-Clean`（UDID `6B3D14E5-…`）单独执行 1 项通过（26.83 s，`EXIT=0`），原模拟器 `iPhone 17e` 另有一次通过记录（24.21 s）。此外，在已启用 Typeball 的模拟器跑 13 项全套时其余 11 项也均通过（即 12 项既有测试在 A 组 12/12、B 组亦全过），只有 `testEnabledEnglishGuide` 因上述固定启动参数与第三方扩展机制在启用环境下失败；未将该环境失败标记为通过，合计 13/13 个测试均在匹配前置下实测通过。
- **Android `:core:test`**：195 项，0 失败，0 跳过（基线 182 + 13 新增）；`:app:assembleDebug` 编译通过。
- **Android `connectedDebugAndroidTest`（`Pixel_9_Pro` 模拟器，Android 16）**：最终代码在无并发任务下全量运行 123 项，0 失败，0 错误，1 跳过，`EXIT=0`（5m 47 s）。跳过项为既有 `KeyboardScreenshotTest.landscape`（`AssumptionViolatedException`，历史基线同样跳过）。如实记录一次过程波动：上一轮全量中 `KeyboardTouchTest.settingsPanelNamesSoundAndHapticsRowsAndToggles` 第 467 行声音/震动行边界断言失败一次（该行未改动），立即单独重跑整个 `KeyboardTouchTest` 类 48 项 0 失败，随后无并发全量 123 项 0 失败；判定为模拟器布局/时序瞬时波动而非本次产品回归，未通过删测或改阈值规避。`:core:test` 最终 195 项 0 失败。
- **拼音三项检查**：
  - `--check`：首选 93.1%（95/102）、前五 98.0%（100/102），63/63 变体检查命令退出码 0，与基线完全一致。
  - `--check-touch`：默认阈值下误触样本 `after` 首选 1.1% / 前五 67.3%，正确输入首选 93.1% / 前五 98.0%，前缀多余插入 1.3%，与基线一致。
  - `--check-next`：词表 386 处边界、覆盖率 96.9%，前三 15.0%、前五 20.2%（top1 8.5%），文件 1,499,136 bytes，与基线一致。

### 01 验收核对

| 验收项 | 覆盖证据 | 结果 |
| --- | --- | --- |
| 点击回调结束即读到完整单词 | 双端单测同步断言（0 ms）+ 26 条向量 `at0` 快照 + Android 真实 `EditText` `TextWatcher` 只观测到一次完整变更 | 通过（模拟器/自动化） |
| 0 / 50 / 115 ms 读取稳定 | `ManualTicker` / `FakeScheduler` 推进 0.05、0.115 s 及 1–2 s 断言不变 | 通过 |
| 已有空格、标点、大小写、自动纠错 | `existing_space_after_caret`、`comma_after_caret`、`uppercase_shared_prefix`、空格纠错与边界标点单测 | 通过 |
| 连续选词 | `consecutiveSelectionsDoNotInterleaveOldTimers`（Android）、`testConsecutiveCandidateSelectionsDoNotInterleaveOldAnimations`（iOS） | 通过 |
| 立即退格（0 ms / 50 ms） | 向量 `backspace_at_0ms`、`backspace_at_50ms` + 单测，退格后推进定时器不再补字 | 通过 |
| 6 秒内撤销 | iOS 即时恢复与 6.3 s 真实过期测试；Android 5.9 s 内可撤销 / 6.1 s 过期不可撤销；候选撤销按钮文案 `恢复 hel` / `Restore Poc` | 通过 |
| 取消动画不改文字 | `cancel_animation_at_50ms`、`manual_touch_at_40ms`、`dismiss_at_20ms`、`stopCompletion` 测试 | 通过 |
| 跨框写入为 0 | 向量 `switch_field_at_0ms/50ms`、代理重挂测试、Android 真实 IME 立即切 `url` 字段测试、iOS UI 切邮箱框测试 | 通过 |
| R34 位移一次 | iOS `testCarriageMovesOnce...` 与 Android `aSuggestionMovesOnce...`：动画开启/关闭均只净移一次，后续 `followCaret` 0 次新增 | 通过 |
| `candidates.json` 回归 | 双端 `SharedVectorTests` 通过，`testdata/candidates.json` 未修改 | 通过 |
| 10 键/秒 × 60 s 连续输入 | 双端 600 事件模拟测试，含每 15 键一次候选点选，全程逐字等于期望 | 通过（模拟宿主） |

### 截图与证据

已存入 `Design/Previews/Acceptance/`（无损或 q90–92 WebP，仅含虚构测试文本）：

- `android-settings-before.webp` / `android-settings-after.webp`：修改前设置页（旧 `Typing a suggestion / At once / Key by key`，抓自基线 APK）与修改后（`Candidate animation / Off / On`）对照。
- `ios-04a-host-light.webp` / `ios-04a-host-dark.webp`：iOS 04a 专用宿主浅色与深色外观（7 类输入框完整显示无重叠）。
- `android-04a-fields-host.webp`：Android 04a 宿主与 Typeball 键盘，部分上下文输入框与状态栏清晰可读。
- `android-01-before-candidate.webp` 与 `android-01-after-candidate.webp`：Android 真实键盘 `Poc` 候选 `Pocket` 点选前，与点选后立即完整提交为 `Pocket `（撤销栏出现 `Restore Poc`，画面中仍有键帽纯表现下沉）的对照。
- `ios-01-candidate-committed.webp`：iOS 04a 宿主中点选 `Pocket` 后完整词在 `plain` 输入框中，候选栏给出后续词联想。

### 待解决问题（未验证项，明确不标通过）

1. **全部真机项目**：双端均无真机接入。真机上的英文候选 IPC 延迟、连续高速双拇指输入配合补打动画的实际观感、长句发送与宿主限制（如 `UITextDocumentProxy` 在某些宿主只返回部分上下文时的真实表现）需真机验证。
2. **性能基线真机表**：冷启动 10 次、热启动 50 次、按键指标 ≥200 次的 P50/P95/最差值（分设备），触摸至首帧周期数、扬声器外录起声 ≤30 ms（含完全访问开关对比）、60/120 Hz 帧预算、收起重开 50 次内存峰值。留待 04b–04c 在相同设备上对照执行。
3. **iOS UI 环境前提**：`PerfHostAndCommitTests` 需要模拟器在系统设置中已添加 Typeball 键盘；`GuideWorkflowTests` 的 `testEnabledEnglishGuide` 在已启用 Typeball 的模拟器上会因历史原因断言失败（`IMPLEMENTATION_PLAN.md` §5.1 已记载，非本次改动引入），因此按模拟器前置状态分组运行。

---

## R45–R47 字球大小写、换球动作与 Gboard 键位（iOS 侧）

- **范围**：iOS 键盘逻辑、界面、字球素材与 `testdata/` 共享向量。

### 键位、标点、Shift 与共享向量

- 键位改为 `KeyboardLayout.rows(page:shift:language:composing:)`：字母 id 恒小写、键面随 `shift` 大小写；单字符键 id 即输出字符；数字/符号页第二排 10 键，第 10 键在槽 34（底行数组最后一项），字母页无槽 34。底行槽号顺序不变，视觉顺序与宽度 `[1.4,1.1,1.0,3.5,1.0,2.0]`（无侧键 `[1.4,1.0,0,4.6,1.0,2.0]`）。
- 长按 `holdSymbols(language:)` 按 id 全页查表：英文 26 项、中文 32 项（含 `。→…`、`_→—`、`<→《`、`>→》`、`［→【`、`］→】`，其中 `_` 键长按给 `—`）。试打页 `onSymbolReplace` 对标点源键同样生效（组词中按 `。` 先上首选再上的标点，长按替换为「首选……」）。
- 中文 `ChinesePunctuation` 只留 R41、`…→……`、`—→——`；`isRevisable(mark, after:)` 内置「`mark` 为已写半角 `,`/`.`/`:` 且紧邻前一字符为 ASCII 数字，`.` 行首纯数字编号除外」，调用处无重复判断。
- Shift 全部经控制器 `showPage()` 刷新（语言、shift、组词含 R14/R43 恢复）；相同 rows 与相同 shift 状态不重复重建。手动 `.oneShot` 间隔 > 0.3 s 再单击改为 `.off`（R1.6 / R45.3），自动点亮单击熄灭且同位置后续上下文检查不重新点亮。字母判定只用 ASCII `a`–`z`。
- 共享向量重新生成并逐项核对 diff：本轮（`vectors ready` 之后）仅 `punctuation.json`（`isRevisable` 收紧）和 `rules.json`（引擎慢击 Shift 序列）变化；`layout.json`（36 组含语言/shift/组词键位、36 组含 9/10 键几何）、`selectric.json`（`wheels` 含 `bands`/`home`）、`gestures.json` 在 `vectors ready` 提交中已更新，其余候选/纠错等向量未变。

### 换球、几何与机壳

- `setWheel(_:animated:)` 按约定 D：下 0.13 s（平方缓入）、停 0.02 s、上 0.16 s（平方缓出），行程 2.25 场景单位、无下沉自转、不缩放。击打未完成时等色带离纸（`strikeStart + 0.14`）再沉，旧球沉没前保持墨色，`installWheel` 在 `awaitingStrike` 时墨色保持 0；换球途中按键若目标球尚未装上则压缩在 0.108 s 内，若新球已装上正在升起则只从当前深度继续升完（`retract` 曲线，`dropDepth` 单调不增）；等待或下沉途中目标变回原球直接取消/原地升回。
- 四球网格与遮挡图缓存移入非 UIView 的 `TypeWheelAssetCache`（`NSLock` 保护），后台闭包只捕获 cache 与 device，不持有 UIView；init 不再同步读小写球，后台按小写→数字→符号顺序预载；`mesh()` 不碰材质，材质只在主线程 `installWheel` / `setupScene` 设置。
- 键帽 35 个（字母页隐藏槽 34 对应键帽），第二排 10 键时不缩进；`slotRanges` 统一行内视觉槽序供命中、8 pt 容差、邻键、读屏顺序使用。机壳只走 `layer.contents`（位图预生成 9 孔/10 孔两份），删除 `draw(_:)` 与机壳 `setNeedsDisplay()`；换页 rows 第二排键数变化时触发容器重新布局，10 孔立即出现。
- 键帽多字铭文（`?123`、`=\<`、`ABC`、`返回`、`分词`）改为 medium 字重并按实测字宽缩放到 ≤0.68 键宽（320、390、横屏与中文均测），标点在 `layoutSubviews` 中按 CTLine 字墨与 `textRect` 光学居中。

### 实测结果（iOS 27.2 模拟器）

- 构建（各一次）：
  - `xcodebuild build-for-testing -project iOS/Typeball.xcodeproj -scheme TypeballTests -destination 'platform=iOS Simulator,OS=27.2' -derivedDataPath build/dd-gboard CODE_SIGNING_ALLOWED=NO` → 通过。
  - `xcodebuild build-for-testing -project iOS/Typeball.xcodeproj -scheme TypeballInputUITests -destination 'platform=iOS Simulator,OS=27.2' -derivedDataPath build/dd-ui CODE_SIGNING_ALLOWED=NO` → 通过。
- 单元测试：`test-without-building` 在 4 台互不共享设置的模拟器上分 4 组并行（同组内串行），组分别 96、100、100、96 项，**合计 392 项、0 失败**（含 `SharedVectorTests` 非更新模式校验）。另：不用隔离模拟器而用 `-parallel-testing-enabled YES` 同机多进程并行时，多个 xctest 进程共享 `UserDefaults.standard` 与拼音用户词库目录导致互相改语言/音效开关，出现 6 个串扰失败；分组到独立模拟器后全部消失。
- UI 测试：全部 6 个类分 4 组在独立模拟器并行（`PerfHostAndCommitTests` 用已启用 Typeball 键盘的那台），**合计 14 项、0 失败**。这组必须用正常签名编译：加 `CODE_SIGNING_ALLOWED=NO` 时 App Group 与键盘扩展不可用，`testHomeSuggestsFullAccessOnlyWithSoundOn` 和性能宿主页两项会失败。另一次较早混合串行运行中 `TrialShareWorkflowTests` 遇到 IMPLEMENTATION_PLAN 已记载过的「模拟器迟迟不报告动画结束」60 s 卡死，换干净模拟器单独/分组重跑 26–61 s 通过。
- 机壳换页耗时（缓存后 `setGeometry` 在 9/10 键床间切换 200 次均值）：浅/深 × 普通/宽空格 4 种组合均约 **0.0006 ms**（首次分带位图生成在布局阶段一次性完成，分带源绘制本身实测约 11–38 ms，故必须缓存）。
- 四球内存（`phys_footprint`，正式素材）：从创建 `SelectricElement` 前进程基线到四球全部缓存并各装一次，总增量 **14.36 MB**（含 SCNView/Metal 场景与材质）；相对初始已装大写球的基线增量 **3.28 MB**；之后在四球间重复切换内存增量 **0.00 MB**，`cachedWheelCount == 4`。
- 6 次 Shift 实测（临时 UI 测试，不传 `-clothtype.language` 启动参数，空稿纸英文，每次点完等 1 s）：

| 时刻 | shift accessibilityValue | q 键 label |
| --- | --- | --- |
| 初始（句首自动点亮） | `已开启` | `Q` |
| 第 1 击后 1 s | nil（off） | `q` |
| 第 2 击后 1 s | `已开启` | `Q` |
| 第 3 击后 1 s | nil（off） | `q` |
| 第 4 击后 1 s | `已开启` | `Q` |
| 第 5 击后 1 s | nil（off） | `q` |
| 第 6 击后 1 s | `已开启` | `Q` |

  结论：第一击确实熄灭自动大写且 1 s 后没有重新点亮；之前 `setShiftOff` 关不掉的主因是旧手动 `.oneShot` 慢击不熄灭（>0.3 s 后仍为 `oneShot`），叠加 XCUITest off 时 `value` 返回空字符串 `""` 被误当非 nil。临时探测测试在末尾多写了一条「第 6 击后应为 off」的错误断言（初始自动亮时第 6 击本应为 on），故该临时测试整体退出码为 65，但逐行实测值如上且逐行符合 R1.6。

### 未验证项

- 未验证/未跑：真机（无设备）；TalkBack/VoiceOver 真机朗读。Android 端本轮只确认编译通过，按要求未跑测试。
