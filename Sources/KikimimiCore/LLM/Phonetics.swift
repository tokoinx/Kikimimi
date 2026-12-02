import Foundation

/// 語の「音」を荒く比べる。聞き取りミスなら、正しい語は、書かれた語と音が同じか近いはず、という検査に使う。
/// 日本語は、OS の語の分け方が付けるローマ字の読みで比べる。ラテン文字の言語は、つづりから作る荒い音の鍵で比べる。
/// どちらでもない文字 (ハングル・漢字だけの中国語・タイ文字・キリル文字など) は、読みを作らない (nil)。
public enum Phonetics {
    /// 読みの種類 (種類が違う 2 つは比べない)
    enum Kind: Equatable {
        case japanese
        case latin
    }

    /// ラテン文字を使う言語 (荒い音の鍵を作る)
    static let latinLanguages: Set<String> = ["en", "de", "es", "fr", "id", "it", "pt", "vi"]

    /// 文の読み。日本語はローマ字の読み (小文字・空白と記号を除く)、ラテン文字の言語は荒い音の鍵。作れなければ nil
    public static func reading(_ text: String, language: String?) -> String? {
        classified(text, language: language)?.reading
    }

    /// 2 つの語の読みが近いか (編集距離 ÷ 長い方の長さ が 0.34 以下)。読みが取れない・種類が違う時は nil
    public static func isSimilar(_ wrong: String, _ right: String, language: String?) -> Bool? {
        guard let a = classified(wrong, language: language), let b = classified(right, language: language),
              a.kind == b.kind else { return nil }
        var x = Array(a.reading), y = Array(b.reading)
        // 日本語: 両方に同じ語 (頭と尻) が在れば、それを除いた、変わった所の読みで比べる
        // (「感心を持っています」→「興味を持っています」は、同じ尻が長いので、そのままだと近く見える)。
        // 除くと片方が空になる時 (語を足す・消すだけの直し) は、除かずに比べる
        if a.kind == .japanese {
            var p = japaneseTokens(wrong), q = japaneseTokens(right)
            while let f = p.first, let g = q.first, f.surface == g.surface, p.count > 1, q.count > 1 {
                p.removeFirst()
                q.removeFirst()
            }
            while let f = p.last, let g = q.last, f.surface == g.surface, p.count > 1, q.count > 1 {
                p.removeLast()
                q.removeLast()
            }
            let core1 = clean(joinReadings(p.map(\.reading))), core2 = clean(joinReadings(q.map(\.reading)))
            if !core1.isEmpty, !core2.isEmpty {
                x = Array(core1)
                y = Array(core2)
            }
        }
        let longest = max(x.count, y.count)
        guard longest > 0 else { return nil }
        let distance = TextSimilarity.distance(x, y)
        return Double(distance) / Double(longest) <= 0.34
    }

    /// 日本語の語の、ひらがなの読み (ローマ字の読みを、ひらがなに直した物)。日本語の文字が無い・読めない時は nil
    static func kanaReading(_ text: String, language: String?) -> String? {
        guard let found = classified(text, language: language), found.kind == .japanese else { return nil }
        return kana(fromRomaji: joinReadings(japaneseTokens(text).map(\.reading)))
    }

    /// ローマ字の読みを、ひらがなに直す。「'」(gen'in の、ん と い の切れ目) は、直した後で除く (原因 → げんいん)。
    /// ひらがなに直せない字が残れば nil
    static func kana(fromRomaji romaji: String) -> String? {
        let folded = romaji.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
        let letters = String(folded.lowercased().unicodeScalars.filter {
            $0.isASCII && (CharacterSet.lowercaseLetters.contains($0) || $0 == "'")
        })
        guard !letters.isEmpty,
              let kana = NSString(string: letters).applyingTransform(.latinToHiragana, reverse: false) else { return nil }
        let result = kana.replacingOccurrences(of: "'", with: "")
        guard !result.isEmpty, !result.unicodeScalars.contains(where: { $0.isASCII }) else { return nil }
        return result
    }

    // MARK: 読みを作る

    static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(scalar.value) || (0x31F0...0x31FF).contains(scalar.value)
    }

    /// ラテン文字か (ASCII の英字と、アクセント付きの字。ベトナム語の字も含む)
    static func isLatin(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || (0xC0...0x24F).contains(v)
            || (0x1E00...0x1EFF).contains(v)
    }

    static func classified(_ text: String, language: String?) -> (kind: Kind, reading: String)? {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return nil }
        let code = language?.lowercased()
        let hasKana = letters.contains(where: isKana)
        let hasHan = Script.hasHan(text)
        // 日本語: かなを含むか、漢字を含み日本語の文字起こし。ほかの文字 (ハングルなど) が混ざれば読まない
        if hasKana || (hasHan && code == "ja") {
            let known = letters.allSatisfy { isKana($0) || isLatin($0) || Script.hasHan(String($0)) }
            guard known else { return nil }
            return japaneseReading(text).map { (.japanese, $0) }
        }
        if !hasHan, letters.allSatisfy(isLatin) {
            return latinKey(text).map { (.latin, $0) }
        }
        return nil
    }

    /// 日本語の読み: OS の語の分け方 (ロケール ja) が付けるローマ字の読みを、語ごとにつなぐ
    static func japaneseReading(_ text: String) -> String? {
        let reading = clean(joinReadings(japaneseTokens(text).map(\.reading)))
        return reading.isEmpty ? nil : reading
    }

    /// 日本語の文を、OS の語の分け方 (ロケール ja) で語に分け、語ごとのローマ字の読み (無ければ書いたまま) を付ける
    static func japaneseTokens(_ text: String) -> [(surface: String, reading: String)] {
        let string = text as CFString
        let range = CFRangeMake(0, CFStringGetLength(string))
        guard let tokenizer = CFStringTokenizerCreate(nil, string, range, kCFStringTokenizerUnitWord,
                                                      Locale(identifier: "ja") as CFLocale) else { return [] }
        var tokens: [(surface: String, reading: String)] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let surface = NSString(string: text).substring(with: NSRange(location: token.location, length: token.length))
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            // 語の終わりの小さい「っ」は「~tsu」と書かれる。「q」の印にして、つなぐ時に次の子音を重ねる (切っ+て → kitte)
            tokens.append((surface, latin.map { $0.replacingOccurrences(of: "~tsu", with: "q") } ?? surface))
        }
        return tokens
    }

    /// 語ごとの読みをつなぐ。小さい「っ」の印 (q) は、次の子音を重ねる形にする (次が子音でなければ消す)
    static func joinReadings(_ readings: [String]) -> String {
        let chars = Array(readings.joined())
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        var out = ""
        for (i, c) in chars.enumerated() {
            guard c == "q" else {
                out.append(c)
                continue
            }
            if i + 1 < chars.count, chars[i + 1].isLetter, chars[i + 1].isASCII, !vowels.contains(chars[i + 1]), chars[i + 1] != "q" {
                out.append(chars[i + 1])
            }
        }
        return out
    }

    /// 読みを比べる形にそろえる (アクセントを除き、小文字の英字と数字だけを残す)
    static func clean(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en"))
        return String(folded.lowercased().unicodeScalars.filter { $0.isASCII && CharacterSet.alphanumerics.contains($0) })
    }

    /// ラテン文字の、荒い音の鍵 (語ごとに作ってつなぐ)。完全ではない: 同じ音・近い音のつづりの違いを、ある程度そろえるだけ
    static func latinKey(_ text: String) -> String? {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased()
        let words = folded.components(separatedBy: CharacterSet.lowercaseLetters.inverted).filter { !$0.isEmpty }
        let key = words.map(latinWordKey).joined()
        return key.isEmpty ? nil : key
    }

    static func latinWordKey(_ word: String) -> String {
        var s = word
        if s.hasPrefix("wh") { s = "w" + s.dropFirst(2) }
        for (from, to) in [("ph", "f"), ("ck", "k"), ("gh", ""), ("ch", "x"), ("sh", "x"), ("qu", "kw")] {
            s = s.replacingOccurrences(of: from, with: to)
        }
        // c は、e・i・y の前では s、ほかでは k
        var chars = Array(s)
        for i in chars.indices where chars[i] == "c" {
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            chars[i] = (next == "e" || next == "i" || next == "y") ? "s" : "k"
        }
        // 語の終わりの e (読まない事が多い) を除く
        if chars.count > 2, chars.last == "e" { chars.removeLast() }
        // 同じ字の連続を 1 つに
        var collapsed: [Character] = []
        for c in chars where collapsed.last != c { collapsed.append(c) }
        // 語頭でない母音 (語頭でない w・y も母音とみなす) の並びを、1 つの印にまとめる
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        var out = ""
        var lastWasVowel = false
        for (i, c) in collapsed.enumerated() {
            let vowel = i > 0 && (vowels.contains(c) || c == "w" || c == "y")
            if vowel {
                if !lastWasVowel { out.append("*") }
                lastWasVowel = true
            } else {
                out.append(c)
                lastWasVowel = false
            }
        }
        return out
    }
}
