import Foundation
import NaturalLanguage

/// 発言の言語を見立てて、LLM に名前で伝える為の物
/// (LLM に任せると、状況の文や手本の言語に引かれる。本物の 4B の測りで、英語の発言の 3 割に日本語で答えた)
public enum ChatLanguageGuess {
    /// 見立てに使う字の数の下限 (これより短い文は、字の種類で決める)
    static let minimumLetters = 12
    /// 見立ての確からしさの下限
    static let minimumConfidence = 0.6
    /// ラテンの字で書く、画面の言語
    static let latinUILanguages: Set<String> = ["en", "es", "fr", "de", "it", "pt", "vi", "id"]

    /// かな・漢字の割合の下限 (字のうちの、この割合より多ければ、かな・漢字の言語として見る)
    static let cjkShare = 0.3

    /// 発言の言語の、英語の名前 ("Japanese"・"English"・"Korean" など)。
    /// `uiLanguage` は、画面の言語の符号 (ja・en・zh など)。決め手が無い時に使う。
    /// 字のうち、かな = K、漢字 = H、ラテンの字 = L と数え、上から順に見る:
    /// (a) K > 0 で、最後の字が かな か 漢字、または (K + H) が (K + H + L) の 3 割以上 → 日本語
    /// (b) K = 0、H > 0 で、H が (H + L) の 3 割以上 → 画面が ja なら日本語、zh なら その中国語、ほかは OS の見立て
    /// (c) どちらでもない時: 字が無ければ画面の言語 → 長さが足りれば OS の見立て → 字の種類 → 画面の言語
    public static func name(of text: String, uiLanguage: String) -> String {
        let letters = Array(text.unicodeScalars).filter { CharacterSet.letters.contains($0) || isKana($0) }
        // 4 / (c) の初め: 字が無い (数字・記号だけ・空) → 画面の言語
        guard let lastLetter = letters.last else { return uiName(uiLanguage) ?? "English" }
        let kana = letters.filter(isKana).count
        let han = letters.filter(isHan).count
        let latin = letters.filter(isLatin).count
        // (a) かなが在り、文が かな・漢字で終わるか、かな・漢字が 3 割以上
        if kana > 0 {
            let endsInJapanese = isKana(lastLetter) || isHan(lastLetter)
            if endsInJapanese || Double(kana + han) >= cjkShare * Double(kana + han + latin) { return "Japanese" }
        }
        // (b) かなが無く、漢字が 3 割以上
        if kana == 0, han > 0, Double(han) >= cjkShare * Double(han + latin) {
            if uiLanguage == "ja" { return "Japanese" }
            if uiLanguage == "zh" || uiLanguage.hasPrefix("zh-"), let name = uiName(uiLanguage) { return name }
            if letters.count > minimumLetters, let code = recognized(text), code == "ja" || code.hasPrefix("zh-") {
                return code == "ja" ? "Japanese" : (englishName(code) ?? "Simplified Chinese")
            }
            return "Simplified Chinese"
        }
        // (c) 長さが足りれば、OS の見立て
        if letters.count > minimumLetters, let code = recognized(text), let name = englishName(code) {
            return name
        }
        // 決め手が無い時は、字の種類で
        if letters.contains(where: isHangul) { return "Korean" }
        if letters.contains(where: isThai) { return "Thai" }
        if letters.contains(where: isCyrillic) { return "Russian" }
        let hasLatin = latin > 0
        if han > 0, !hasLatin {
            return uiLanguage == "ja" ? "Japanese" : "Simplified Chinese"
        }
        if hasLatin {
            return latinUILanguages.contains(uiLanguage) ? (uiName(uiLanguage) ?? "English") : "English"
        }
        return uiName(uiLanguage) ?? "English"
    }

    /// OS の見立ての 1 番の言語の符号 (確からしさが下限より低ければ nil)
    static func recognized(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).max(by: { $0.value < $1.value }),
              best.value >= minimumConfidence else { return nil }
        return best.key.rawValue
    }

    /// 画面の言語の符号の、英語の名前 (知らない符号は nil)
    static func uiName(_ code: String) -> String? {
        code == "zh" ? "Simplified Chinese" : englishName(code)
    }

    /// 言語の符号の、英語の名前 (zh-Hans・zh-Hant は、字の形まで。名前が取れなければ nil)
    static func englishName(_ code: String) -> String? {
        switch code {
        case "zh-Hans": return "Simplified Chinese"
        case "zh-Hant": return "Traditional Chinese"
        default:
            // 言語の符号の形 (ja・en・zh-Hans など) の物だけ。「system」のような値は、名前が無い物とする
            guard code.range(of: #"^[a-z]{2,3}(-[A-Za-z]{2,4})?$"#, options: .regularExpression) != nil,
                  let name = Locale(identifier: "en_US").localizedString(forLanguageCode: code),
                  name.lowercased() != code.lowercased() else { return nil }
            return name
        }
    }

    static func isKana(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x30FB: return false // 中黒は、ほかの言語の文にも在る
        case 0x3041...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return true
        default: return false
        }
    }

    static func isHangul(_ s: Unicode.Scalar) -> Bool {
        (0xAC00...0xD7AF).contains(s.value) || (0x1100...0x11FF).contains(s.value) || (0x3130...0x318F).contains(s.value)
    }

    static func isThai(_ s: Unicode.Scalar) -> Bool { (0x0E00...0x0E7F).contains(s.value) }

    static func isCyrillic(_ s: Unicode.Scalar) -> Bool { (0x0400...0x04FF).contains(s.value) }

    static func isHan(_ s: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value) || (0xF900...0xFAFF).contains(s.value)
    }

    static func isLatin(_ s: Unicode.Scalar) -> Bool {
        (0x41...0x5A).contains(s.value) || (0x61...0x7A).contains(s.value) || (0xC0...0x24F).contains(s.value)
            || (0x1E00...0x1EFF).contains(s.value)
    }
}
