import Foundation
import UIKit

/// 01 共享事件向量的 Swift 执行器：输入与预期文本全部来自 testdata/candidate-commit.json，
/// Android 在 :core 中用同一脚本驱动 TypingSession 断言相同结果。
enum CandidateCommitHarness {
    static func scenarios() -> [[String: Any]] {
        func ops(_ pairs: [(Double, String)]) -> [[Any]] { pairs.map { [$0.0, $0.1] } }
        let probes: [(Double, String)] = [(0, "snapshot"), (0.05, "snapshot"), (0.115, "snapshot"), (1.0, "snapshot")]
        func base(_ name: String, text: String, word: String, delete: Int? = nil, after: String? = nil,
                  autoSpace: Bool = true, animates: Bool = true, window: Int = 0,
                  steps: [[Any]]? = nil) -> [String: Any] {
            [
                "name": name,
                "text": text,
                "after": after ?? NSNull(),
                "autoSpace": autoSpace,
                "animates": animates,
                "word": word,
                "deleteCount": delete ?? text.count,
                "insertText": word,
                "partialWindow": window,
                "ops": steps ?? ops(probes),
            ]
        }
        return [
            base("hel_hello_animates", text: "hel", word: "hello", delete: 3),
            base("hel_hello_no_animation", text: "hel", word: "hello", delete: 3, animates: false),
            base("long_suffix_at_once", text: "int", word: "internationalization", delete: 3),
            base("no_auto_space", text: "hel", word: "hello", delete: 3, autoSpace: false),
            base("existing_space_after_caret", text: "hel", word: "hello", delete: 3, after: " there"),
            base("comma_after_caret", text: "hel", word: "hello", delete: 3, after: ", said"),
            base("uppercase_shared_prefix", text: "Hel", word: "Hello", delete: 3),
            base("mid_word_replace", text: "hel", word: "hello", delete: 5, after: "xy"),
            base("partial_context_host", text: "A very long sentence that came before my hel", word: "hello", delete: 3, window: 12),
            base("partial_window_shorter_than_typed", text: "hel", word: "hello", delete: 3, window: 20),
            base("backspace_at_0ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0, "delete"), (0.05, "snapshot"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("backspace_at_50ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.05, "delete"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("type_key_immediately", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0, "key:x"), (0.05, "snapshot"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("punctuation_key_immediately", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0, "key:."), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("space_key_immediately", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0, "key:space"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("undo_within_window", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.05, "undo"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("undo_after_space_boundary", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0.03, "undo"), (0.2, "key:space"), (0.5, "snapshot")])),
            base("undo_cleared_by_next_key", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "key:x"), (0.05, "undo"), (1.0, "snapshot")])),
            base("cursor_move_at_30ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.03, "moveLeft"), (0.05, "snapshot"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("switch_field_at_0ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "switchField"), (0.05, "snapshot"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("switch_field_at_50ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.05, "switchField"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("send_at_0ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0, "send"), (0.05, "snapshot"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("send_at_115ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0.115, "send"), (0.2, "snapshot"), (1.0, "snapshot")])),
            base("dismiss_at_20ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.02, "dismiss"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("cancel_animation_at_50ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.05, "cancelAnimation"), (0.115, "snapshot"), (1.0, "snapshot")])),
            base("manual_touch_at_40ms", text: "hel", word: "hello", delete: 3,
                 steps: ops([(0, "snapshot"), (0.04, "manualTouch"), (0.115, "snapshot"), (1.0, "snapshot")])),
        ]
    }

    static func run(_ scenario: [String: Any]) -> [String: Any] {
        let settings = KeyboardSettings()
        settings.language = .english
        settings.animatesCompletions = scenario["animates"] as! Bool
        settings.automaticWordSpace = scenario["autoSpace"] as! Bool
        settings.autoCorrect = false
        defer {
            for key in ["clothtype.language", "clothtype.animateCompletions", "clothtype.automaticWordSpace", "clothtype.autoCorrect"] {
                for store in [UserDefaults.standard, UserDefaults(suiteName: KeyboardSettings.appGroupID)].compactMap({ $0 }) {
                    store.removeObject(forKey: key)
                    store.removeObject(forKey: key + ".changedAt")
                }
            }
        }

        let proxy = ScriptedHostProxy(text: scenario["text"] as! String,
                                      after: scenario["after"] as? String ?? "")
        if let window = scenario["partialWindow"] as? Int, window > 0 { proxy.partialWindow = window }
        let container = TypistKeyboardContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 258))
        let controller = TypistKeyboardController(host: .keyboardExtension, settings: settings, pinyin: { $3(nil) })
        controller.attach(container: container, proxy: proxy)
        controller.setSoundEnabled(false)
        controller.hapticFeedback = {}
        let ticker = ManualTicker()
        controller.completionTicker = ticker.factory
        controller.nowProvider = { ticker.now }
        controller.synchronizeField(force: true)
        controller.textDidChange()

        let word = scenario["word"] as! String
        let item = CandidateItem(word: word, deleteCount: scenario["deleteCount"] as! Int, insertText: word)
        controller.placeCandidatesForTesting([item])
        let startInserts = proxy.inserts, startDeletes = proxy.deletes
        controller.selectCandidate(at: 0)

        var texts: [String] = []
        for step in scenario["ops"] as! [[Any]] {
            ticker.advance(to: (step[0] as! NSNumber).doubleValue)
            switch step[1] as! String {
            case "snapshot": break
            case "delete": controller.handleKey("delete")
            case "key:x": controller.handleKey("x")
            case "key:.": controller.handleKey(".")
            case "key:space": controller.handleKey("space")
            case "undo": controller.restoreCandidate()
            case "moveLeft": proxy.moveCursor(by: -1); controller.textDidChange()
            case "switchField":
                proxy.text = "other"
                proxy.after = ""
                proxy.documentID = UUID()
                controller.textDidChange()
            case "send":
                proxy.text = ""
                proxy.after = ""
                controller.textDidChange()
            case "dismiss": controller.keyboardWillDisappear()
            case "cancelAnimation": controller.stopCompletion()
            case "manualTouch": container.keyboardView.onManualTouch?()
            default: fatalError("unknown step")
            }
            texts.append(proxy.fullDocument)
        }
        controller.stopCompletion()
        return ["texts": texts, "inserts": proxy.inserts - startInserts, "deletes": proxy.deletes - startDeletes]
    }
}
