# Android tasks

Three waves, at most three agents in parallel. A wave starts only after the previous one is accepted.
Design decisions are in `PLAN.md`. The iOS source is the specification for all behaviour.

## Rules for every task

1. **iOS is the spec.** Read the Swift counterpart in full before writing. Constants, timings, colours, copy (Chinese strings) and state transitions are carried over exactly. 1 pt = 1 dp. Do not redesign.
2. **Same names.** A Kotlin class keeps the name and public members of its Swift counterpart. That is the contract between parallel tasks: code against the Swift signature, translated idiomatically (closures become nullable lambdas, `CGFloat` becomes `Float`/`Double`, `CFTimeInterval` becomes seconds as `Double`).
3. **Edit only the paths your task owns.** Need a change elsewhere? Report it. Never edit `iOS/` application code. Never revert or delete another task's files.
4. **No git writes** (commit, stash, checkout, reset, clean). The tree is shared and uncommitted.
5. **Minimal code.** No DI framework, no Compose, no speculative interfaces or options. Views + Canvas. Dependencies beyond the Kotlin stdlib and AndroidX core/customview need a reason in the report.
6. **Shared assets are referenced, never copied into git.**
7. **Verify for real.** Build it, run it, read the output. A build broken by another task's half-written file: wait and retry, do not fix it.
8. **Report**: files, commands run with real results, deviations from iOS and why, anything unfinished. Never claim an unrun check.

Environment: `ANDROID_HOME=~/Library/Android/sdk`; `JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"` (default `java` is 11); NDK 28.2.13676358; Gradle 9.6.1; AVD `Pixel_9_Pro`.
Shell commands are rewritten through `rtk`, which filters output; use `rtk proxy <cmd>` for raw output.

Emulators: each task runs its own instance and always passes its own `adb -s`:
`emulator -avd Pixel_9_Pro -read-only -no-window -no-audio -no-snapshot -gpu host -port <port>`.
Without `-gpu host` a headless emulator renders in software and every timing is meaningless.
First agent of a wave: 5554, second 5556, third 5558. Kill only your own instance when done.
For comparable screenshots: `wm size 1170x2532`, `wm density 480` (= iPhone 390x844 @3x; simulator `iPhone 17e`).

Package `com.clothpath.typeball`. minSdk 26, arm64-v8a only.

9. **Builds share one tree.** Never run `clean`, `--rerun-tasks` or `--stop`, and never edit another task's file even temporarily: it breaks the parallel builds. Run only the test classes you need while iterating (`-Pandroid.testInstrumentationRunnerArguments.class=…`), then your full set once at the end. Install and test on your own serial (`ANDROID_SERIAL`).
10. **Stubs first.** If another task in the wave codes against your classes, write their public API with empty bodies before anything else, so that everyone compiles.

## Wave 1 — foundation (accepted)

### T1 Scaffold and shared assets
Owns: `android/*` Gradle files, `android/app/` except `src/main/cpp`, root `.gitignore`.
- Modules `:core` (plain Kotlin JVM; T3 owns the directory and its build file) and `:app`. Do the settings and root build files **first**: T3 waits for them.
- `syncSharedAssets` copies into `app/build/generated/`, wired into the variant's assets: `selectric/`, `Samples/`, `english.sqlite`, `wordlist.txt`, `skins.json`, launch video and poster, `pinyin-data/`. Missing pinyin data fails the build naming the iOS script to run.
- Launcher icon from the iOS app icon. Vector drawables for every SF Symbol used in iOS, drawn by hand (never exported from SF Symbols). Fonts with redistributable licences replacing Helvetica Neue Medium and Courier New PS Bold (Liberation Mono Bold), plus their licence files.
- `data/`: `KeyboardSettings` (SharedPreferences, same keys, defaults and types as iOS), `TypewriterSkin`/`KeyboardAppearance`, and `AssetInstaller` (copies the database and pinyin data to app storage off the main thread, atomically, once per app version, resumable after a kill).
- A do-nothing `InputMethodService` and launcher activity so the APK installs and the keyboard can be enabled.
Accept: clean `assembleDebug`; the keyboard appears in `ime list -a`; installer test on device; no asset duplicated in git status.

### T2 librime for Android
Owns: `android/scripts/`, `android/app/src/main/cpp/`, `android/app/src/main/kotlin/**/data/RimeNative.kt`, `iOS/Scripts/build-librime.sh` only if versions can be shared without changing its iOS result.
- Same librime commit, dependencies and options as iOS, NDK, static, arm64, 16 KB pages. Built output ignored by git.
- Thin JNI covering exactly the calls `PinyinEngine.swift` makes. UTF-8 to Java strings must handle characters outside the BMP.
- Prove early, with an adb-pushed executable, that the Mac-built pinyin data loads and converts. If not, report the exact failure and generate data for the target.
Accept: `nihao` gives 你好 first; the thresholds of `build-pinyin-data.sh --check` (top-1 75%, top-5 90%) hold on the emulator; `.so` size and alignment reported.

### T3 Core port and shared vectors
Owns: `android/core/`, `testdata/`, one new file in `iOS/Tests/`.
- Port all pure logic of `iOS/Shared/Core`. Platform types become small core enums and data classes. SQLite sits behind a small store interface (app: Android SQLite; JVM tests: sqlite-jdbc). Rime likewise behind an interface.
- Port the rules of `TypistKeyboardController` as `TypingSession`, with text target, UI callbacks, sound and scheduler passed in. No threads of its own beyond the injected ones. Time is injected, so tests are deterministic.
- Swift pitfalls: `Character` is a grapheme cluster while Kotlin `Char` is UTF-16; Swift `rounded()` is half away from zero unless told otherwise; `truncatingRemainder`; stable ordering of equal scores.
- `testdata/*.json`: generated by a new iOS test from the Swift code (layout frames at several sizes, hit tests, character map, motion curves, candidates with the real database, input state transitions, punctuation, shortcuts, auto-capitalisation). The iOS test verifies by default and rewrites only on an environment flag.
- Port the existing XCTest logic cases to JVM tests, plus `TypingSession` tests for completion, undo, boundary, double space, pinyin composition and language switching.
Accept: `:core:test` and the new iOS test pass against the same files; no `android.*` import in `:core`.

## Wave 2 — keyboard

Shared contract: the interfaces in `core/TypingPorts.kt`. Views get everything from `:core` geometry; no layout number is invented.

### T4 Keyboard views
Owns: `app/**/keyboard/`, matching tests.
- `MechanicalKeyboardView` (implements `TypingKeyboardView`), `SelectricKeybedView`, `SelectricFinish`, `TypistKeyboardContainerView` (implements `TypingContainer`), `CandidateBarView`, `MachineSettingsView` (also used by the host settings page), accessibility nodes, haptics only if iOS has them.
- Embeds `SelectricElement` from T5 through its Swift public API.
- The calibration entry is dropped.
Accept: device screenshots at 1170x2532/480 of every page, shift state, pressed key, candidates, undo, pinyin, cursor mode, settings panel, light and dark, each looked at beside the iOS simulator; multi-touch, slide, cancel, repeat and cursor mode tested with injected touches.

### T5 Typeball
Owns: `app/**/typeball/`, matching tests.
- `SelectricElement` keeps the Swift public API: `onSound`, `escapementTime`, `isAnimating`, `setPage`, `select`, `backspace`, `strike`, `advance(to)`.
- Transparent `TextureView`, GLES 3.0: mesh loader, GLSL port of the Metal shader, poses, page exchange, strike, backspace, carrier and ribbon, text fallback, GL context loss, no rendering while idle.
Accept: rest pose and strike key frames looked at beside iOS captures for all three pages; no GL errors; frame time measured; survives surface destruction and re-creation.

### T6 Service, sound and engines
Owns: `app/**/ime/`, `app/**/audio/`, `app/**/data/`, `app/build.gradle.kts`, manifest, matching tests.
- `KeyboardService` wires `TypingSession` to the container. `InputConnection` implements `TypistTextProxy`: own edits visible immediately, whole graphemes deleted, corrected by `onUpdateSelection`. Editor actions, password and no-learning fields, globe key, insets, no fullscreen mode.
- `KeyboardSoundBank` (implements `KeyboardSounds`), scheduler, database and rime adapters, English fallback words until assets are installed.
- `RimeSession.learns = false` selects a second schema that shares the dictionary with `enable_user_dict: false`, derived from the built schema at build time.
Accept: typing, completion, pinyin, delete repeat, caret movement, search action, password and number fields tested in real fields on the device; user dictionary proven unchanged in a no-learning field.

## Wave 3 — app and parity

One activity per page: `RootActivity` (launch animation and home), `GuideActivity`, `SettingsActivity`, `TrialActivity`, with platform transitions that match the iOS navigation direction. Plain Views, edge to edge, light and dark, content at most 560 dp wide, side margins 24 dp.

### T7 Host pages
Owns: `app/**/host/` except `Trial*`, `src/main/AndroidManifest.xml`, `res/values*`, matching tests. Declares all four activities.
- `WorkbenchStyle` first (T8 uses it), then launch animation, home with keyboard status, guide (Android steps: enable, then switch), settings including open-source notices. No calibration page.
Accept: every page in light and dark beside the iOS simulator; status row follows enabling and selecting the keyboard; large font sizes and landscape do not clip.

### T8 Trial page
Owns: `app/**/host/Trial*`, matching tests.
- `TrialActivity` (the Swift `TrialViewController`), `TrialPaperView`, `TrialPaperRoll`, `TrialDraftStore`; replay, stop, clear and undo, rewind, system keyboard switch, hide and show.
Accept: screenshots beside iOS for empty, one line, many lines, replaying, after clear; draft survives process death; caret, wrapping and paste behave as on iOS; typing stays smooth with a long draft.

### T9 Parity
Owns: `android/scripts/compare*`, fixes in `keyboard/`, `typeball/`, `ime/`. Same-state screenshots of the iOS and Android keyboards, geometry differences above 1 px fixed, device tests for touch-to-commit.
- Large fonts in `MachineSettingsView`: at font scale 2.0 the labels 候选词补打 and 确认单词后加空格 are truncated and the segment 跟随系统 is clipped. As on iOS, labels wrap and the row grows; compare segment text size with iOS at the largest text sizes. Default-size geometry must not move.
- `:app:lintDebug` passes without a baseline.
- Cold start: with the process killed, measure the time from the show request to the first complete keyboard frame at its final position, in a release-like build. List what blocks the main thread and move or defer what can be.
- Typeball against ribbon and carriage: measure the frame offset between the TextureView and the canvas while typing fast; fix it if it is there.
- Navigation bar icons readable over the dark settings panel.
- 3-button navigation, landscape, a tablet size and TalkBack: nothing hidden, clipped or unreachable.

## Acceptance

Done by the lead, not by the implementing agents: clean build, all tests rerun, screenshots inspected, diff review, install and type in a real field.
