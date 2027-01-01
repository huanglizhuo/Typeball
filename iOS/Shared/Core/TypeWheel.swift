import Foundation

/// 可更换的字球。rawValue 也是素材名：typeball-<rawValue>.bin / typeball-<rawValue>-occlusion.png。
enum TypeWheel: String, CaseIterable, Sendable {
    case letters, lowercase, numbers, symbols
    /// R69.7 九宫格专用球：同组字母挨着它的数字，标点、数字、隔音符都不用换球。排在最后，查找仍先用原来的四只球。
    case nineKey = "nine-key"

    /// 三圈各 14 个字模，从上到下。重复的字填满空位，查找取第一个。
    var bands: [[String]] {
        let rows: [String]
        switch self {
        case .letters: rows = ["1234RETYZUQW56", "7890FGHIJPOX,.", "?!#@VALKMNBCDS"]
        case .lowercase: rows = ["1234retyzuqw56", "7890fghijpox,.", "?!#@valkmnbcds"]
        case .numbers: rows = ["1234567890@#$_", "&-+()/*\"':;!?,", ".、“”1234567890"]
        case .symbols: rows = ["~`|•√π÷×§∆£¢€¥", "^°={}\\%©®™✓[]<", ">*「」‘’~`|•√π÷×"]
        case .nineKey: rows = [",.?!1abc2def3'", "ghi40jkl5mno6、", "pqrs7tuv8wxyz9"]
        }
        return rows.map { $0.map(String.init) }
    }

    /// 没有击打过时朝前的字。
    var home: String {
        switch self {
        case .letters: return "T"
        case .lowercase: return "t"
        case .numbers: return "5"
        case .symbols: return "%"
        case .nineKey: return "k"
        }
    }
}
