import Foundation

/// R31 打拼音时给出的英文词。词表 mixed-words.txt 的写法优先；其余来自英文模型的词汇，照打出的字母显示。
struct EnglishMix {
    static let shared = EnglishMix(bundle: .keyboardResources)

    /// 只凭模型词汇给出的词，至少要有这么常见（log10 概率）。
    static let minLogFrequency = -5.0

    /// 普通拼音的全部音节（ü 写作 v）。
    static let syllables: Set<String> = Set("""
        a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu ca cai can cang cao ce cen ceng
        cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu
        cuan cui cun cuo da dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo
        e ei en eng er fa fan fang fei fen feng fiao fo fou fu ga gai gan gang gao ge gei gen geng gong gou gu gua guai
        guan guang gui gun guo ha hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo ji jia
        jian jiang jiao jie jin jing jiong jiu ju juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai
        kuan kuang kui kun kuo la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu
        luan lue lun luo lv lve ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan
        nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nue nun nuo nv nve o ou pa pai pan
        pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong qiu qu quan
        que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao se sen seng sha shai
        shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui
        sun suo ta tai tan tang tao te tei teng ti tian tiao tie ting tong tou tu tuan tui tun tuo wa wai wan wang wei
        wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun ya yan yang yao ye yi yin ying yo
        yong you yu yuan yue yun za zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhei zhen zheng zhi
        zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    static func isFullPinyin(_ letters: String) -> Bool { syllableCount(letters) != nil }

    /// 这串字母整个分成音节时最少几个；分不成为 nil。
    static func syllableCount(_ letters: String) -> Int? {
        let all = Array(letters)
        var fewest: [Int?] = [0] + Array(repeating: nil, count: all.count)
        for end in all.indices {
            fewest[end + 1] = (max(0, end - 5)...end).compactMap {
                syllables.contains(String(all[$0...end])) ? fewest[$0].map { $0 + 1 } : nil
            }.min()
        }
        return fewest[all.count]
    }

    private let words: [String]
    private let byLetters: [String: String]

    init(bundle: Bundle) {
        let text = bundle.url(forResource: "mixed-words", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        words = text.split(whereSeparator: \.isNewline).map(String.init)
        byLetters = Dictionary(words.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 词表里这个词的写法。
    func spelling(_ lowercased: String) -> String? { byLetters[lowercased] }

    /// 等于所打字母的词，以及（4 个字母起）一个补全。
    func offers(_ letters: String, model: EnglishLanguageModel?) -> (equal: String?, completion: String?) {
        guard letters.count >= 2, letters.allSatisfy({ $0.isASCII && $0.isLowercase }) else { return (nil, nil) }
        let equal = byLetters[letters]
            ?? ((model?.logFrequency(letters) ?? -99) >= Self.minLogFrequency ? letters : nil)
        guard letters.count >= 4 else { return (equal, nil) }
        let completion = words.first { $0.count > letters.count && $0.lowercased().hasPrefix(letters) }
            ?? model?.completion(of: letters, atLeast: Self.minLogFrequency)
        return (equal, completion)
    }

    /// 把英文排进中文候选。返回各项：中文给它在原候选里的下标，英文为 nil。
    /// shuangpin 为真时，≤3 字母可能是双拼完整音节，不抢占前两位。
    static func merge(_ letters: String, chinese: [String], offers: (equal: String?, completion: String?),
                      shuangpin: Bool = false)
        -> [(word: String, index: Int?)] {
        var result = chinese.enumerated().map { (word: $0.element, index: Int?.some($0.offset)) }
        let full = isFullPinyin(letters)
        var after = 0
        if let equal = offers.equal {
            let first: Int
            if shuangpin && letters.count <= 3 {
                first = 2
            } else if full {
                first = 2
            } else if letters.count >= 4 {
                first = 0
            } else {
                first = 1
            }
            let place = min(result.count, first)
            result.insert((equal, nil), at: place)
            after = place + 1
        }
        if let completion = offers.completion {
            result.insert((completion, nil), at: min(result.count, max(after, 2)))
        }
        return result
    }
}
