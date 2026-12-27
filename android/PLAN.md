# Android 版计划

状态：已确认，实施中。任务划分见 `TASKS.md`。

## 1. 结论

- **逻辑用 Kotlin 移植**，放在不依赖 Android 的 `:core` 模块；与 iOS 共用一份测试数据，防止行为分叉。
- **资源只留一份**：贴图、字球网格、音频、词库、拼音数据由 Gradle 从 `iOS/` 取，不在仓库里复制。
- **UI 用 Kotlin 重写**：自定义 `View` + Canvas，字球用 OpenGL ES 3.0。逐文件对照 UIKit 实现，截图比对验收。
- iOS 应用代码不改，只新增一个生成并校验共用数据的测试。

## 2. 逻辑共享方案

选定 Kotlin 移植 + 共用测试向量。

| 方案 | 不选的原因 |
|---|---|
| Swift Core + JNI | 多一条跨平台工具链，要控制 Foundation 体积，还要重构 iOS 控制器 |
| Kotlin Multiplatform | 移植代价相同，另要替换 iOS 已稳定的逻辑；`:core` 是纯 Kotlin，以后可转 |
| C++ 核心 | 两端都要重写并桥接 |

代价：以后改输入规则要改两处。共用测试向量会让漏改的一端测试失败。

## 3. 共享清单

### 直接复用

| 内容 | iOS 位置 | Android 用法 |
|---|---|---|
| 英文词库、词表、皮肤配置 | `Shared/Resources` | assets |
| 键帽、机壳贴图、字球 `.bin`（14 MB） | `selectric` 资源目录 | assets，两端读同一文件 |
| 机械音 WAV（904 KB） | `Samples` | assets |
| 图标与首页标志 | `Design/Typeball/Icon` 导出的 PNG | res（已入库） |
| 拼音数据（25 MB） | `Vendor/pinyin-data` | assets |
| librime 1.19.0 固定提交与依赖版本 | `build-librime.sh` | 同一脚本增加 Android 目标 |
| Blender 渲染与数据脚本 | `Design`、`Scripts` | 不变 |

### 移植到 `:core`

`Shared/Core` 全部逻辑，加上 `TypistKeyboardController.swift` 里的输入规则（移植为 `TypingSession`）。共用测试向量放在 `testdata/`，由 iOS 测试从 Swift 实现生成，两端都校验。

### 无法共享

UIKit 视图、SceneKit/Metal 渲染、AVAudioEngine、键盘扩展生命周期、App Group 设置、试打稿存储。Android 侧各写一份。

## 4. 目录

```
testdata/                   两端共用的测试向量
android/
  PLAN.md  TASKS.md
  scripts/                  librime 构建等
  core/                     纯 Kotlin/JVM，无 Android 依赖
  app/
    build.gradle.kts        syncSharedAssets 任务
    src/main/cpp/           librime 的 JNI
    src/main/kotlin/com/clothpath/typeball/
      ime/  keyboard/  typeball/  audio/  data/  host/
```

- 不搬动 iOS 目录。共享资源同步到 `build/generated/`，不入库。
- 最低 API 26，仅 `arm64-v8a`，NDK 28.2，`.so` 按 16 KB 页对齐。

## 5. UI 对照

坐标、比例、颜色、时长全部取自 iOS 常量，1 pt = 1 dp。

| iOS | Android | 要点 |
|---|---|---|
| `MechanicalKeyboardView` | `MechanicalKeyboardView`（View） | 多点触控；按下 .055 s、回弹 .166 s（Return .23）；删除重复 .42/.085 s；长按空格 .34 s 后每 12 dp 移一格；滑动改键、滑出取消；`Choreographer` 驱动，静止即停 |
| `SelectricKeybedView`、`SelectricFinish` | Canvas 绘制 | 10 帧键帽条按行程交叉淡化；图例、LED 随键位移；机壳普通版与 wide 版 |
| `SelectricElement` | `TextureView` + GLES 3.0 | 直接读 `.bin`；Metal 着色器移植为 GLSL（matcap、颗粒、遮蔽、墨量）；4×MSAA；换页 .11/.02/.13 s；GL 失败时退回文字 |
| `TypistKeyboardContainerView` | 同名 ViewGroup | 设置键、三个候选槽、撤销、光标提示、拼音预编辑与横向候选、小于 30 dp 的紧凑布局 |
| `MachineSettingsView` | 键盘内面板与设置页共用 | 外观、声音、语言 |
| `KeyboardSoundBank` | `SoundPool`，8 路 | 同样本截断、优先空闲、再抢最旧；实测延迟不达标才换 Oboe |
| `KeyboardViewController` | `InputMethodService` | 松键时提交；关闭横屏全屏编辑模式 |
| `LaunchScreen.storyboard` | `windowBackground`；Android 12+ `windowSplashScreenBackground`、`windowSplashScreenAnimatedIcon` | 页面底色（浅色 `#EFEBE2`、深色 `#171F23`）；Android 12+ 显示无米色方底的球体图标（`splash_ball`），12 以下只显示底色 |
| `RootViewController`、`WorkbenchStyle` | 首页 | 明暗两套色板；内容最宽 560 dp，边距 24 dp |
| `TrialViewController`、`TrialPaperView`、`TrialPaperRoll` | 试打页 | 击打时提交；行高 37、字距 14；进纸 .18 s；卷纸曲面；重播每字 120 ms；清空可撤销 6 s |
| `TrialDraftStore` | 平台自带 SQLite，单行 | 行为相同 |

无障碍：32 个键各为一个虚拟节点，用 `ExploreByTouchHelper`，ID 沿用 `mechanical.key.<id>`。系统关闭动画时采用 iOS 的减弱动态时长。

## 6. 必须不同的地方

| 项目 | iOS | Android |
|---|---|---|
| 启用指引 | 系统设置 + 完全访问 | 启用输入法 → 切换输入法两步，去掉完全访问 |
| 设置同步 | App Group | 同一应用，一份 `SharedPreferences` |
| 地球键 | 系统决定是否显示 | 不显示，该位置固定为「中/英」；切换键盘用导航栏自带的按钮（同全面屏 iPhone） |
| 密码框 | 系统换成自带键盘 | 会用到本键盘，必须关闭候选、拼音和学习 |
| 隐私标志 | 无 | 遵守 `IME_FLAG_NO_PERSONALIZED_LEARNING` |
| 回车 | 插入换行 | 按 `EditorInfo` 执行搜索、发送等动作，否则换行 |
| 底部区域 | Home 指示条 | 手势条或三键导航栏，机壳延伸到 inset 下 |
| 高度校准页 | 测量系统日文键盘 | 建议去掉，直接用 `phoneHeight` 公式 |
| 字体 | Helvetica Neue、Courier New | 不能随包分发。图例用近似的开源无衬线体，稿纸用度量兼容的 Liberation Mono Bold |
| 图标 | SF Symbols | 不能用于 Android，自绘同形矢量图 |

字体和图标是仅有的像素级差异来源，截图比对时单独看。

## 7. 阶段与验收

任务、分工与验收条件见 `TASKS.md`。

### 截图比对方法

模拟器设为 1170×2532、密度 480，等于 390×844 @3x，与 iOS 模拟器截图同尺寸，可逐像素相减。两端用相同状态：三个页面、大小写、按下、候选、拼音、设置面板、明暗。几何误差不超过 1 px；抗锯齿、字体和图标差异人工判断。

### 测试

- 逻辑：`:core` 的 JVM 测试移植现有用例，并校验 `testdata/`。
- 平台：设备测试覆盖 JNI 冒烟、`InputConnection` 适配、触控到提交、拼音准确率。

## 8. 主要风险

| 风险 | 处理 |
|---|---|
| Mac 生成的 rime 数据在 Android 不可用 | T2 先验证，不行则在目标架构生成 |
| 两端逻辑分叉 | 共用测试向量 |
| `InputConnection` 跨进程，读上下文慢或过期 | 本地缓存，以 `onUpdateSelection` 校正 |
| GPU 差异导致字球观感不同 | 着色器固定精度，真机至少覆盖 Adreno 与 Mali |
| 安装包偏大（资源约 55 MB，另加原生库） | 只出 arm64；验收时给出实测值 |

## 9. 已确认

1. 逻辑用 Kotlin 移植，不重构 iOS。
2. 去掉高度校准页。
3. 使用替代字体和自绘图标。
4. 只支持 Android 8.0 以上的 64 位 ARM 设备。
5. `applicationId`：`com.clothpath.typeball`。
