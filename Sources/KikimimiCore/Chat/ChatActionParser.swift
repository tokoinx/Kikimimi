import Foundation

/// 答えの中の「設定を変える案」1 つ。アプリは、利用者に確かめてから当てる
public struct ChatSettingProposal: Sendable, Equatable {
    public let key: String
    /// 保存する形の新しい値 (toggle は "on" / "off"、choice は値のコード)
    public let value: String
    /// その設定 (ラベルや、値の画面での名前を引くため)
    public let item: ChatSettingItem

    public init(key: String, value: String, item: ChatSettingItem) {
        self.key = key
        self.value = value
        self.item = item
    }
}

/// 答えの中の「設定の画面を開く」印 1 つ。page が nil なら、項目を決めずに開く
public struct ChatOpenSettings: Sendable, Equatable {
    public let page: ChatSettingsPage?

    public init(page: ChatSettingsPage?) {
        self.page = page
    }
}

/// 答えを読み取った結果
public struct ChatParseResult: Sendable, Equatable {
    /// 印を取り除いた、画面に出す文
    public var visibleText: String
    /// 当ててよい形の、設定を変える案 (同じ鍵は後の物。5 つまで)
    public var proposals: [ChatSettingProposal]
    /// 設定の画面を開く印 (重なりは 1 つに)
    public var opens: [ChatOpenSettings]
    /// 検査して整えた動作 `[[do …]]` (書いた順。全く同じ物の重なりは 1 つ。3 つまで)
    public var actions: [ChatActionRequest]
    /// 当てない印 (知らない鍵・取れない値・多すぎる案・一覧に無い動作など)。書いてあったままの形
    public var rejected: [String]

    public init(visibleText: String, proposals: [ChatSettingProposal], opens: [ChatOpenSettings],
                actions: [ChatActionRequest] = [], rejected: [String]) {
        self.visibleText = visibleText
        self.proposals = proposals
        self.opens = opens
        self.actions = actions
        self.rejected = rejected
    }
}

/// 答えの中の動作の印 `[[set 鍵=値]]`・`[[open settings]]`・`[[open settings=general|transcription|llm]]`・
/// `[[do 名前=値]]`・`[[do 名前]]` を読む
public enum ChatActionParser {
    /// 1 回の答えで受ける、設定を変える案の数の上限
    public static let maxProposals = 5

    /// 印を読み取り、見える文から取り除く。
    /// - Parameter allowSettings: false なら `[[set …]]` と `[[do …]]` をすべて rejected にする
    ///   (Web ページを読んだ回など、外から来た文に動かされうる時)
    public static func parse(_ text: String, catalog: [ChatSettingItem], allowSettings: Bool = true) -> ChatParseResult {
        // 長さの上限で切れた答えの、終わりの閉じていない印 (`…[[do transl`) は、見える文から切り、使えなかった印として知らせる
        // (切った時は、切った所の前の空白と改行も落とす)
        let (body, cutTail) = splitUnclosedTail(text)
        var text = body
        if cutTail != nil {
            while let last = text.last, last.isWhitespace || last.isNewline { text.removeLast() }
        }
        let markers = findMarkers(in: text)
        var proposals: [ChatSettingProposal] = []
        var opens: [ChatOpenSettings] = []
        var actions: [ChatActionRequest] = []
        var rejected: [String] = []

        for marker in markers {
            switch resolved(marker.action, catalog: catalog) {
            case .set(let rawKey, let rawValue):
                guard allowSettings,
                      let rawValue,
                      let item = catalog.first(where: { $0.key.lowercased() == rawKey.lowercased() }),
                      !ChatSettingsCatalog.excludedKeys.contains(item.key),
                      let value = item.normalizedValue(rawValue) else {
                    rejected.append(marker.raw)
                    continue
                }
                // 同じ鍵が 2 回なら後の物
                proposals.removeAll { $0.key == item.key }
                proposals.append(ChatSettingProposal(key: item.key, value: value, item: item))
            case .open(let page):
                let open = ChatOpenSettings(page: page)
                if !opens.contains(open) { opens.append(open) }
            case .do(let name, let value):
                guard allowSettings, let request = ChatActions.request(name: name, value: value) else {
                    rejected.append(marker.raw)
                    continue
                }
                // 全く同じ物の重なりは 1 つ。上限を超えた物は当てない
                if actions.contains(where: { $0.normalized == request.normalized }) { continue }
                guard actions.count < ChatActions.maxActions else {
                    rejected.append(marker.raw)
                    continue
                }
                actions.append(request)
            case .plain, .invalid:
                rejected.append(marker.raw)
            }
        }
        if proposals.count > maxProposals {
            // 多すぎる分は当てない (書いてあった順の、後ろの物)
            for extra in proposals[maxProposals...] {
                rejected.append("[[set \(extra.key)=\(extra.value)]]")
            }
            proposals = Array(proposals.prefix(maxProposals))
        }
        if let cutTail { rejected.append(cutTail) }
        return ChatParseResult(visibleText: removing(markers, from: text), proposals: proposals, opens: opens, actions: actions,
                               rejected: rejected)
    }

    /// 少しずつ出している途中の文から、画面に出してよい所を返す。
    /// 書き終えた印は取り除き、閉じていない `[[` から後ろ (と、終わりの `[` 1 つ) は隠す
    public static func visiblePrefix(_ partial: String) -> String {
        var text = splitUnclosedTail(partial).body
        if text.hasSuffix("[") { text.removeLast() }
        return removing(findMarkers(in: text), from: text)
    }

    /// 文から、書き終えた動作の印と、終わりの閉じていない印を取り除く (過去の答えを LLM に見せ直す時など)
    public static func stripMarkers(_ text: String) -> String {
        let body = splitUnclosedTail(text).body
        return removing(findMarkers(in: body), from: body)
    }

    /// 文の最後の `[[` の後ろに `]]` が無ければ、そこから後ろを切る (切れた答え・書いている途中の印)。
    /// 返すのは、切った後の文と、切った物 (切らなければ nil)。後ろに閉じた印が続く、途中の `[[` は切らない
    static func splitUnclosedTail(_ text: String) -> (body: String, tail: String?) {
        guard let open = text.range(of: "[[", options: .backwards),
              text.range(of: "]]", range: open.upperBound..<text.endIndex) == nil else { return (text, nil) }
        return (String(text[..<open.lowerBound]), String(text[open.lowerBound...]))
    }

    // MARK: - 実装

    enum Action: Equatable {
        /// 設定 (値が無ければ nil。値の無い set は当てない)
        case set(key: String, value: String?)
        case open(ChatSettingsPage?)
        /// 動作 (名前と、値。値が無ければ nil)
        case `do`(name: String, value: String?)
        /// `do` の抜けた形 `[[名前=値]]`・`[[名前 値]]`・`[[名前]]` (名前が動作の一覧に在れば、do と同じに読む)
        case plain(name: String, value: String?)
        /// 読めない印 (取り除いて、当てない)
        case invalid
    }

    /// 書き方の取り違えを、正しい形に直す。直した後の検査・危なさの段・ページを読んだ回の守りは、正しい形と同じ。
    /// - `do` の抜け: 名前が動作の一覧に在れば `do`
    /// - `[[do 鍵=値]]` (鍵が動作でなく設定の鍵で、値が在る) は `set`。値が無い時は、値を推し量らずに当てない
    /// - `[[set 名前=値]]`・`[[set 名前]]` (名前が設定の鍵でなく、動作の名前) は `do`
    static func resolved(_ action: Action, catalog: [ChatSettingItem]) -> Action {
        func isSettingKey(_ key: String) -> Bool {
            let lower = key.lowercased()
            return catalog.contains { $0.key.lowercased() == lower }
                || ChatSettingsCatalog.excludedKeys.contains { $0.lowercased() == lower }
        }
        switch action {
        case .plain(let name, let value):
            return ChatActions.spec(named: name) != nil ? .do(name: name, value: value) : .invalid
        case .do(let name, let value):
            if ChatActions.spec(named: name) != nil { return action }
            if isSettingKey(name), let value, !value.trimmingCharacters(in: .whitespaces).isEmpty {
                return .set(key: name, value: value)
            }
            return .invalid
        case .set(let key, let value):
            if !isSettingKey(key), ChatActions.spec(named: key) != nil { return .do(name: key, value: value) }
            return action
        case .open, .invalid:
            return action
        }
    }

    struct Marker {
        let range: Range<String.Index>
        let raw: String
        let action: Action
    }

    /// `[[` … `]]` のすべて。形に関わらず印として扱う (読めない物は invalid。見える文と履歴に `[[…]]` を残さない)。
    /// `[[` と `]]` の間に、もう 1 つ `[[` が在る時は、その中の最後の `[[` からを印とする
    /// (前の、閉じない `[[` が、後ろの本物の印を飲み込まないように。前の `[[` と、その後ろの文は、ふつうの文として残す)
    static func findMarkers(in text: String) -> [Marker] {
        var markers: [Marker] = []
        var cursor = text.startIndex
        while var open = text.range(of: "[[", range: cursor..<text.endIndex) {
            guard let close = text.range(of: "]]", range: open.upperBound..<text.endIndex) else { break }
            if let last = text.range(of: "[[", options: .backwards, range: open.upperBound..<close.lowerBound) {
                open = last
            }
            let inner = String(text[open.upperBound..<close.lowerBound])
            markers.append(Marker(range: open.lowerBound..<close.upperBound,
                                  raw: String(text[open.lowerBound..<close.upperBound]), action: action(of: inner)))
            cursor = close.upperBound
        }
        return markers
    }

    static func action(of inner: String) -> Action {
        let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("set"), let after = lower.dropFirst(3).first, after == " " || after == "\t" || after == ":" {
            let body = trimmed.dropFirst(4)
            guard let eq = body.firstIndex(of: "=") else {
                // 値の無い set。名前が 1 語なら、動作の取り違え (`[[set summarize]]`) かもしれないので名前を残す
                let key = body.trimmingCharacters(in: .whitespaces)
                return key.isEmpty || key.contains(" ") ? .invalid : .set(key: key, value: nil)
            }
            let key = body[..<eq].trimmingCharacters(in: .whitespaces)
            let value = String(body[body.index(after: eq)...])
            guard !key.isEmpty else { return .invalid }
            return .set(key: key, value: value)
        }
        // 名前の無い [[do]] は、読めない印 (取り除いて、当てない)
        if lower == "do" { return .invalid }
        if lower.hasPrefix("do"), let after = lower.dropFirst(2).first, after == " " || after == "\t" || after == ":" {
            // 名前と値の区切りは `=` (無ければ、初めの `:`)。値は `]]` まで (中の `:` はそのまま。例 srt:translation)
            let body = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { return .invalid }
            let separator = body.firstIndex(of: "=") ?? body.firstIndex(of: ":")
            guard let separator else {
                return body.contains(" ") ? .invalid : .do(name: body, value: nil)
            }
            let name = body[..<separator].trimmingCharacters(in: .whitespaces)
            let value = String(body[body.index(after: separator)...])
            guard !name.isEmpty, !name.contains(" ") else { return .invalid }
            return .do(name: name, value: value)
        }
        if lower.hasPrefix("open"), lower.dropFirst(4).trimmingCharacters(in: .whitespaces).hasPrefix("settings") {
            var rest = lower.dropFirst(4).trimmingCharacters(in: .whitespaces)
            rest = String(rest.dropFirst("settings".count)).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return .open(nil) }
            guard let sep = rest.first, sep == "=" || sep == ":" else { return .invalid }
            let name = rest.dropFirst().trimmingCharacters(in: .whitespaces)
            switch name {
            case "general": return .open(.general)
            case "transcription": return .open(.transcription)
            case "llm", "audit", "translation", "audit & translation", "audit&translation": return .open(.llm)
            case "chat": return .open(.chat)
            case "memory", "system prompt", "systemprompt", "system_prompt", "instructions": return .open(.memory)
            case "dictionary", "learned corrections", "remembered translations", "terms": return .open(.dictionary)
            case "models", "model": return .open(.models)
            default: return .invalid
            }
        }
        return plain(trimmed)
    }

    /// 空白の区切り (`[[open 2]]`) を読んでよい動作。値が決まった語の中から選ぶ物だけ
    /// (値を自由な文で取る ask・find・rename は、`[[Ask HN]]` のような、ふつうの文の括弧を仕事にしないよう、読まない)
    static let spaceSeparatedNames: Set<String> = ["open", "translate", "minutes", "export", "show", "download"]

    /// `do` の抜けた形を読む: `名前=値`・`名前:値`・`名前`・`名前 値` (最後の形は、決まった語を値に取る動作で、
    /// 値がその語として通る時だけ)。名前は 1 語
    static func plain(_ body: String) -> Action {
        guard !body.isEmpty else { return .invalid }
        let space = body.firstIndex(where: { $0 == " " || $0 == "\t" })
        let mark = body.firstIndex(of: "=") ?? body.firstIndex(of: ":")
        // 空白が `:` より前に在る形 (`export srt:translation`) は、空白の区切り。`=` が在れば、いつも `=` の区切り
        if let space, body.firstIndex(of: "=") == nil, mark.map({ space < $0 }) ?? true {
            let name = body[..<space].trimmingCharacters(in: .whitespaces)
            let value = String(body[body.index(after: space)...]).trimmingCharacters(in: .whitespaces)
            guard spaceSeparatedNames.contains(name.lowercased()),
                  ChatActions.request(name: name, value: value) != nil else { return .invalid }
            return .plain(name: name, value: value)
        }
        guard let mark else { return .plain(name: body, value: nil) }
        let name = body[..<mark].trimmingCharacters(in: .whitespaces)
        let value = String(body[body.index(after: mark)...]).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains(" ") else { return .invalid }
        return .plain(name: name, value: value.isEmpty ? nil : value)
    }

    /// 印を取り除き、印だけだった行と、続いた空行と、終わりの空白を片付ける
    static func removing(_ markers: [Marker], from text: String) -> String {
        guard !markers.isEmpty else { return text }
        var out = cut(markers, from: text)
        // 印を取り除くと、前後がつながって新しい印になる事が在る (`[[se` + `[[set a=b]]` + `t c=d]]` → `[[set c=d]]`)。
        // その印は当てずに、残らなくなるまで取り除く (1 回ごとに文が短くなるので、必ず終わる)
        var more = findMarkers(in: out)
        while !more.isEmpty {
            out = cut(more, from: out)
            more = findMarkers(in: out)
        }
        // 行末の空白を落とし、3 つ以上続く改行 (空行 2 つ以上) を 1 つの空行にする
        let lines = out.components(separatedBy: "\n").map { line -> String in
            var l = Substring(line)
            while let last = l.last, last == " " || last == "\t" { l.removeLast() }
            return String(l)
        }
        var cleaned: [String] = []
        for line in lines {
            if line.isEmpty, cleaned.last?.isEmpty == true { continue }
            cleaned.append(line)
        }
        while cleaned.last?.isEmpty == true { cleaned.removeLast() }
        return cleaned.joined(separator: "\n")
    }

    /// 印の所を、文から切り取る (印は、文の前から順に並んでいる)
    private static func cut(_ markers: [Marker], from text: String) -> String {
        var out = ""
        var cursor = text.startIndex
        for marker in markers {
            out += text[cursor..<marker.range.lowerBound]
            cursor = marker.range.upperBound
        }
        out += text[cursor...]
        return out
    }
}
