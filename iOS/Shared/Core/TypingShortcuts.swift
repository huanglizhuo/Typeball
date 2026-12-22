import UIKit

struct SpaceShortcut {
    private var last: (context: String, time: TimeInterval)?
    mutating func reset() { last = nil }

    mutating func shouldInsertPeriod(before context: String?, at time: TimeInterval, type: UIKeyboardType) -> Bool {
        defer { last = context.map { ($0 + " ", time) } }
        guard [.default, .asciiCapable, .twitter].contains(type),
              let context, let last, context == last.context, time-last.time < 0.45,
              context.last == " ", let previous = context.dropLast().last else { return false }
        return previous.isLetter || previous.isNumber
    }
}

extension CandidateItem {
    func sharedPrefixLength(in context: String) -> Int {
        zip(context.suffix(deleteCount), insertText).prefix(while: { $0 == $1 }).count
    }

}

extension UIKeyboardType {
    var prefersNumbers: Bool {
        [.numberPad, .decimalPad, .numbersAndPunctuation, .asciiCapableNumberPad, .phonePad, .namePhonePad].contains(self)
    }
}

extension UIKeyboardType {
    /// 网址、邮箱框的快捷输入；这些框里不自动大写、不加空格。nil = 普通输入框。
    var addressShortcuts: [String]? {
        switch self {
        case .URL: return ["/", ".", ".com"]
        case .emailAddress: return ["@", ".", ".com"]
        default: return nil
        }
    }
}
