// R30: correction rates of the shipped decision code. Run with measure-correction.sh.
import Foundation
import SQLite3

@main struct Measure {
    static func main() {
        let resources = CommandLine.arguments[1]
        let engine = CandidateEngine(bundle: Bundle(path: resources)!)
        let good = try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
            .split(whereSeparator: \.isWhitespace).map(String.init)

        var database: OpaquePointer?, statement: OpaquePointer?
        sqlite3_open_v2(resources + "/english.sqlite", &database, SQLITE_OPEN_READONLY, nil)
        sqlite3_prepare_v2(database, "SELECT word,prob FROM grams WHERE ctx='' ORDER BY prob DESC,word", -1, &statement, nil)
        var frequent: [String] = [], known = Set<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            let word = String(cString: sqlite3_column_text(statement, 0))
            known.insert(word)
            if frequent.count < 2000, word.count >= 4, word.allSatisfy({ $0.isASCII && $0.isLetter }) { frequent.append(word) }
        }

        var seed: UInt64 = 1
        func random(_ below: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(below))
        }
        let neighbors: [Character: String] = [
            "q": "wa", "w": "qeas", "e": "wrsd", "r": "etdf", "t": "ryfg", "y": "tugh", "u": "yihj", "i": "uojk",
            "o": "ipkl", "p": "ol", "a": "qwsz", "s": "awedxz", "d": "serfcx", "f": "drtgvc", "g": "ftyhbv",
            "h": "gyujnb", "j": "huikmn", "k": "jiolm", "l": "kop", "z": "asx", "x": "zsdc", "c": "xdfv",
            "v": "cfgb", "b": "vghn", "n": "bhjm", "m": "njk"]
        func typo(_ word: String, _ kind: Int) -> String? {
            var letters = Array(word)
            switch kind {
            case 0:
                let i = random(letters.count), near = Array(neighbors[letters[i]]!)
                letters[i] = near[random(near.count)]
            case 1:
                let places = (0..<letters.count - 1).filter { letters[$0] != letters[$0 + 1] }
                guard !places.isEmpty else { return nil }
                let i = places[random(places.count)]
                letters.swapAt(i, i + 1)
            case 2: letters.remove(at: random(letters.count))
            default:
                let i = random(letters.count)
                letters.insert(letters[i], at: i)
            }
            return String(letters)
        }

        typealias Proposal = (word: String, score: Double, lead: Double)?
        var typos: [(right: String, proposal: Proposal, real: Bool)] = []
        for word in frequent {
            for kind in 0..<4 {
                guard let wrong = typo(word, kind), wrong != word else { continue }
                typos.append((word, engine.correctionProposal(wrong, history: [], nearbyKeys: [:]),
                              known.contains(wrong)))
            }
        }
        let others = good.map { (word: $0, proposal: engine.correctionProposal($0, history: [], nearbyKeys: [:])) }
        let unknown = others.filter { !known.contains($0.word.lowercased()) }
        let nonwords = typos.filter { !$0.real }.count
        print("typos \(typos.count) (of which real words \(typos.count - nonwords)); good words \(others.count), unknown to the model \(unknown.count)")

        func report(_ minScore: Double, _ margin: Double, detail: Bool = false) {
            func pick(_ p: Proposal) -> String? {
                guard let p, p.score >= minScore, p.lead >= margin else { return nil }
                return p.word
            }
            var right = 0, wrong = 0
            for typo in typos { if let word = pick(typo.proposal) { if word == typo.right { right += 1 } else { wrong += 1 } } }
            let changed = others.compactMap { other in pick(other.proposal).map { "\(other.word)>\($0)" } }
            let percent = { (n: Int, of: Int) in String(format: "%.1f%%", 100 * Double(n) / Double(of)) }
            print("minScore \(minScore) margin \(margin): right \(percent(right, typos.count)) (non-words \(percent(right, nonwords))), wrong \(percent(wrong, typos.count)), good changed \(percent(changed.count, others.count))")
            if detail { print("changed: " + changed.joined(separator: " ")) }
        }
        for minScore in [-99.0, -5, -4.5, -4] {
            for margin in [0.6, 1, 1.2, 1.5] { report(minScore, margin) }
        }
        print("--- shipped")
        report(CandidateEngine.correctionMinScore, CandidateEngine.correctionMargin, detail: true)
    }
}
