import Foundation
import KikimimiCore
// whisper.framework と llama.framework は、版の違う ggml.h をそれぞれ持っている。
// 両方の C モジュールが 1 つのコンパイルに入ると型の定義がぶつかるので、llama はこのモジュールの中だけで使う
// (internal import + library evolution。アプリ本体からは llama の型が見えない)。
internal import llama

/// llama.cpp で GGUF の LLM を動かすときの設定
public struct LlamaOptions: Sendable {
    /// 1 回に扱える長さ (プロンプト + 出力のトークン数)。モデルが学習した長さを超えない
    public var contextLength: Int
    /// プロンプトを一度に読む量 (トークン数)
    public var batchSize: Int
    /// GPU (Metal) に載せる層の数。-1 ですべて、0 で CPU だけ
    public var gpuLayers: Int
    public var threads: Int
    /// 追加学習の差分 (GGUF 形式の LoRA アダプタ)。元のモデルの重みは変えずに、読み込むときに重ねる
    public var adapterPath: String?
    /// 差分を効かせる強さ (1 = 学習したとおり)
    public var adapterScale: Float
    /// `LLMCacheUse.side` の依頼に使う、小さい別の文脈の長さ (トークン数)。初めて要る時に作る。0 なら作らない
    /// (その時の `.side` は `.none` と同じ道で動く)
    public var sideContextLength: Int

    public init(contextLength: Int = 8192, batchSize: Int = 512, gpuLayers: Int = -1,
                threads: Int = LlamaOptions.recommendedThreads, adapterPath: String? = nil, adapterScale: Float = 1,
                sideContextLength: Int = 1024) {
        self.contextLength = contextLength
        self.batchSize = batchSize
        self.gpuLayers = gpuLayers
        self.threads = threads
        self.adapterPath = adapterPath
        self.adapterScale = adapterScale
        self.sideContextLength = sideContextLength
    }

    public static var recommendedThreads: Int {
        // コアの少ない機械 (4 つ以下) では 1 つだけ空け、ほかでは 2 つ空ける (3 コアで 1 スレッドにならないように)
        let cores = ProcessInfo.processInfo.activeProcessorCount
        return max(1, min(8, cores <= 4 ? cores - 1 : cores - 2))
    }
}

/// 読み込んだ GGUF の LLM。読み込みに数秒かかるので、作ったら使い回す。
///
/// 生成はブロッキングで、同時に 1 本だけ (内部のロックで直列化する)。バックグラウンドのスレッドから呼ぶこと。
/// 出力は貪欲法 (毎回いちばん確からしいトークン) で決めるので、同じ入力には同じ答えを返す。
///
/// 依頼の `cache` が `.none` (既定) なら、毎回まっさらな状態から全部読む。`.main`・`.side` なら、
/// 前の回と同じ頭の部分 (KV キャッシュに残っている分) を読み直さずに使い回す。
public final class LlamaEngine: TextGenerating, @unchecked Sendable {
    public let modelPath: String
    /// 重ねている追加学習の差分 (無ければ nil)
    public let adapterPath: String?
    public let contextLength: Int
    /// 例: "qwen35 4B Q4_K - Medium"
    public let modelDescription: String

    private let model: OpaquePointer
    private let context: OpaquePointer
    private let vocab: OpaquePointer
    private let vocabSize: Int
    private let batchSize: Int
    /// トークンを読ませる入れ物 (llama.cpp の llama_batch_ext。中身は見えない型なので、指し示しで持つ)
    private let batch: OpaquePointer
    private let format: ChatFormat
    /// 利用者の文に紛れ込んだ制御用の文字列 (<|im_end|>・</think> など) を取り除くための一覧 (UTF-8)
    private let controlTexts: [[UInt8]]
    /// 全語彙で文法を確かめるときの入れ物 (使い回す)
    private var allCandidates: [llama_token_data] = []
    /// 日本語に出てこない文字を含むトークン (初めて日本語だけの出力を頼まれたときに作る)
    private var nonJapaneseTokens: [Bool]?
    private let lock = NSLock()
    /// 最後の generate が、どうして出すのをやめたか (lock の中で読み書きする)
    private var finishReason: Finish = .complete

    /// 主の文脈と、そこに今入っているトークンの並び (`.main` の使い回しに使う)
    private let mainSlot: CacheSlot
    /// `.side` の為の小さい別の文脈 (初めて要る時に作る。作れなかったら、二度は試さない)
    private var sideSlot: CacheSlot?
    private var sideFailed = false
    private let sideContextLength: Int
    /// 別の文脈を作る時の設定 (主の文脈と同じ物から、長さだけを変える)
    private let contextParams: llama_context_params
    /// 重ねている差分 (別の文脈にも同じ物を重ねる)
    private let adapter: OpaquePointer?
    private let adapterScale: Float
    /// KV の後ろだけを消す事が出来ないモデルか (再帰の状態を持つ・ハイブリッド・窓つきの注意)。
    /// その時は、決まった所で「部分の状態」を写しておき (`Checkpoint`)、そこへ戻してから続きを読む
    private let needsCheckpoints: Bool
    /// 直近の 1 回の数え (lock の中で読み書きする)
    private var lastRun: LlamaRunStats?

    /// 1 つの文脈に残しておく「部分の状態」の写しの数の上限
    private static let maxCheckpoints = 4

    /// 直近の generate の数え。まだ 1 回も走っていない時は nil。
    /// 失敗・取り消しで終わった回も、そこまでの数を残す
    public var lastStats: LlamaRunStats? {
        lock.lock()
        defer { lock.unlock() }
        return lastRun
    }

    /// 使い回しの為に写しておいた「部分の状態」の、全部の大きさ (バイト。主と別の文脈の合計)
    public var checkpointBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return ([mainSlot] + (sideSlot.map { [$0] } ?? [])).reduce(0) { sum, slot in
            sum + slot.checkpoints.reduce(0) { $0 + $1.data.count }
        }
    }

    /// このモデルが、使い回しに「部分の状態」の写しを使うか (KV の後ろだけを消せないモデル)
    public var usesCheckpoints: Bool { needsCheckpoints }

    /// `.side` の為の別の文脈を、もう作ったか (作るのは、初めて `.side` を読む時。確かめ・試験用)
    public var sideContextCreated: Bool {
        lock.lock()
        defer { lock.unlock() }
        return sideSlot != nil
    }

    /// `.side` の依頼を使えるか: 別の文脈の長さが 0 より大きく、作るのに失敗していない
    /// (まだ作っていなくても true。読み込んだ直後の初めの回でも、答えの前の確かめを走らせる為)
    public var canUseSideContext: Bool {
        lock.lock()
        defer { lock.unlock() }
        return sideContextLength > 0 && !sideFailed
    }

    /// この依頼が、別の文脈に入るか (依頼の全部 + 答えの上限 + 余り 8 が、別の文脈の長さ以下)。使えない時は false
    public func fitsSideContext(_ prompt: LLMPrompt) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard sideContextLength > 0, !sideFailed, let built = try? promptTokens(prompt) else { return false }
        let limit = sideSlot?.contextLength ?? sideContextLength
        return built.tokens.count + max(0, prompt.maxTokens) + 8 <= min(limit, sideContextLength)
    }

    /// generate が出すのをやめた訳
    public enum Finish: Sendable, Equatable {
        /// モデルが答えを書き終えた (終わりのトークン)
        case complete
        /// 出してよい長さ (maxTokens・1 行の長さの上限・文脈の残り) に届いた
        case limit
        /// 次のトークンを選べなかった (文法に合う物が無い・確率が読めない)
        case noCandidate
    }

    /// 最後に終えた generate が、出すのをやめた訳。generate が失敗を投げた時の値は決めない
    public var lastFinish: Finish {
        lock.lock()
        defer { lock.unlock() }
        return finishReason
    }

    /// 候補として見る上位のトークン数
    private static let topK = 40
    /// 同じトークンの繰り返しを抑える強さと、見る範囲
    private static let repeatPenalty: Float = 1.05
    private static let repeatWindow = 64

    private enum ChatFormat {
        /// Qwen などの ChatML。思考 (<think>) を持つモデルは、空の思考を先に置いて答えだけを出させる
        case chatML(skipThinking: Bool)
        /// llama.cpp が知っている、その他のテンプレート (Gemma など)
        case builtin(String)
    }

    /// - Parameter shouldCancel: 読み込みの途中でも true を返せば止める (`LLMError.cancelled`)
    public init(modelPath: String, options: LlamaOptions = LlamaOptions(),
                shouldCancel: @escaping () -> Bool = { false }) throws {
        LlamaEngine.setUp()
        var mparams = llama_model_default_params()
        mparams.n_gpu_layers = Int32(options.gpuLayers)
        let box = LoadBox(shouldCancel: shouldCancel)
        mparams.progress_callback = { _, userData in
            guard let userData else { return true }
            return !Unmanaged<LoadBox>.fromOpaque(userData).takeUnretainedValue().shouldCancel()
        }
        mparams.progress_callback_user_data = Unmanaged.passUnretained(box).toOpaque()
        let loaded: OpaquePointer? = withExtendedLifetime(box) {
            llama_model_load_from_file(modelPath, mparams)
        }
        if shouldCancel() {
            if let loaded { llama_model_free(loaded) }
            throw LLMError.cancelled
        }
        guard let model = loaded else { throw LLMError.modelLoadFailed(modelPath) }
        guard let vocab = llama_model_get_vocab(model) else {
            llama_model_free(model)
            throw LLMError.modelLoadFailed(modelPath)
        }

        var cparams = llama_context_default_params()
        let trained = Int(llama_model_n_ctx_train(model))
        let wanted = max(512, options.contextLength)
        cparams.n_ctx = UInt32(trained > 0 ? min(wanted, trained) : wanted)
        cparams.n_batch = UInt32(max(32, options.batchSize))
        cparams.n_ubatch = UInt32(max(32, min(options.batchSize, 512)))
        cparams.n_seq_max = 1
        // 読むのは毎回「最後のトークンの確率」1 行だけ。既定 (0 = n_batch 行) のままだと、語彙 25 万の Qwen3.5 では
        // 使わない出力のために 400 MB 以上の作業領域 (Metal) を取ってしまう
        cparams.n_outputs_max = 1
        cparams.n_threads = Int32(max(1, options.threads))
        cparams.n_threads_batch = Int32(max(1, options.threads))
        cparams.no_perf = true
        if options.gpuLayers == 0 {
            // CPU だけで動かす (--cpu) ときは、計算の一部を GPU に回すこともしない
            // (既定では、層を GPU に置かなくても、大きな演算と KV キャッシュを GPU に回す。GPU が遅い・使えない環境での確認用)
            cparams.offload_kqv = false
            cparams.op_offload = false
        }
        guard let context = llama_init_from_model(model, cparams) else {
            llama_model_free(model)
            throw LLMError.contextFailed
        }

        // 追加学習の差分 (LoRA) を重ねる。読み込んだ差分は、モデルを手放すときにいっしょに解放される
        var loadedAdapter: OpaquePointer? = nil
        if let adapterPath = options.adapterPath {
            var adapters: [OpaquePointer?] = [llama_adapter_lora_init(model, adapterPath)]
            var scales: [Float] = [options.adapterScale]
            guard adapters[0] != nil, llama_set_adapters_lora(context, &adapters, 1, &scales) == 0 else {
                llama_free(context)
                llama_model_free(model)
                throw LLMError.adapterLoadFailed(adapterPath)
            }
            loadedAdapter = adapters[0]
        }
        self.adapterPath = options.adapterPath
        self.adapter = loadedAdapter
        self.adapterScale = options.adapterScale
        self.contextParams = cparams
        self.sideContextLength = max(0, options.sideContextLength)
        self.needsCheckpoints = llama_model_is_recurrent(model) || llama_model_is_hybrid(model) || llama_model_n_swa(model) > 0

        // 入れ物の大きさは、llama.cpp が context の n_batch から決める (今までと同じ n_batch 個まで入る)
        guard let batch = llama_batch_ext_init(context) else {
            llama_free(context)
            llama_model_free(model)
            throw LLMError.contextFailed
        }
        self.batch = batch

        self.modelPath = modelPath
        self.model = model
        self.vocab = vocab
        self.context = context
        self.contextLength = Int(llama_n_ctx(context))
        self.batchSize = Int(cparams.n_batch)
        self.vocabSize = Int(llama_vocab_n_tokens(vocab))
        self.mainSlot = CacheSlot(context: context, batch: batch, contextLength: Int(llama_n_ctx(context)),
                                  batchSize: Int(cparams.n_batch))

        var desc = [CChar](repeating: 0, count: 256)
        let n = llama_model_desc(model, &desc, desc.count)
        self.modelDescription = n > 0 ? String(cString: desc) : (modelPath as NSString).lastPathComponent

        // 制御用のトークンと、タグの形をした利用者定義のトークン (<think> など。llama.cpp は常に特別扱いする)
        var controls: [[UInt8]] = []
        for t in 0..<Int32(vocabSize) {
            let attr = llama_vocab_get_attr(vocab, t).rawValue
            let isControl = attr & LLAMA_TOKEN_ATTR_CONTROL.rawValue != 0
            let isUserDefined = attr & LLAMA_TOKEN_ATTR_USER_DEFINED.rawValue != 0
            guard isControl || isUserDefined, let cText = llama_vocab_get_text(vocab, t) else { continue }
            let text = String(cString: cText)
            let tagLike = (text.hasPrefix("<") && text.hasSuffix(">")) || (text.hasPrefix("[") && text.hasSuffix("]"))
            if text.utf8.count >= 3, isControl || tagLike { controls.append(Array(text.utf8)) }
        }
        self.controlTexts = controls.sorted { $0.count > $1.count }

        let template = llama_model_chat_template(model, nil).map { String(cString: $0) }
        if let template, !template.contains("<|im_start|>"),
           LlamaEngine.applyTemplate(template, [("system", "s"), ("user", "u")]) != nil {
            self.format = .builtin(template)
        } else {
            let thinking = template.map { $0.contains("<think>") || $0.contains("enable_thinking") } ?? false
            self.format = .chatML(skipThinking: thinking)
        }
    }

    /// 診断用: この文字が 1 トークンで表せるとき、日本語だけの出力で外すトークンに入っているか (1 トークンでなければ nil)
    public func isExcludedFromJapanese(_ text: String) -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        let tokens = (try? tokenize(text, addSpecial: false, parseSpecial: false)) ?? []
        guard tokens.count == 1 else { return nil }
        return japaneseBanList()[Int(tokens[0])]
    }

    /// 会話の組み立て方 (診断用)
    public var chatFormatDescription: String {
        switch format {
        case .chatML(let skipThinking): return skipThinking ? L("ChatML (thinking skipped)") : "ChatML"
        case .builtin: return L("The model’s own template")
        }
    }

    deinit {
        if let sideSlot {
            llama_batch_ext_free(sideSlot.batch)
            llama_free(sideSlot.context)
        }
        llama_batch_ext_free(batch)
        llama_free(context)
        llama_model_free(model)
    }

    /// llama.cpp のビルド情報 (Metal が有効か等)
    public static var systemInfo: String {
        setUp()
        guard let info = llama_print_system_info() else { return "" }
        return String(cString: info)
    }

    // MARK: TextGenerating

    public func tokenCount(_ text: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        // 長さの見積もり (投げない)。分けられない時は、今までどおり 0 と数える
        return (try? tokenize(text, addSpecial: false, parseSpecial: false))?.count ?? 0
    }

    public func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        try generate(prompt, shouldCancel: shouldCancel, onText: nil)
    }

    /// トークンを出すたびに、そこまでの全文 (文字として読み切れる所まで) を onText に渡す。
    /// onText が nil なら、今までの generate と同じ動き (出す文は 1 字も変わらない)
    public func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool, onText: ((String) -> Void)?) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        finishReason = .limit
        // 読む前に投げた回に、前の回の数を残さない
        lastRun = nil
        if shouldCancel() { throw LLMError.cancelled }

        // 文をトークンに分けられない時は、黙って空の答えを返さずに -102 で止める
        let built = try promptTokens(prompt)
        let tokens = built.tokens
        // 空の依頼は、出す物が無いので、書き終えた扱いで戻る (上限に届いた訳ではない)
        guard !tokens.isEmpty else {
            finishReason = .complete
            return ""
        }
        // 文脈に入るかの検査は、使い回すかどうかに関わらず、依頼の全部の長さで行う
        let limit = contextLength - 8
        guard tokens.count < limit else { throw LLMError.promptTooLong(tokens: tokens.count, limit: limit) }
        let maxNew = max(0, min(prompt.maxTokens, contextLength - tokens.count - 1))

        var grammar: UnsafeMutablePointer<llama_sampler>? = nil
        if let g = prompt.grammar {
            guard let sampler = llama_sampler_init_grammar(vocab, g, "root") else { throw LLMError.invalidGrammar }
            grammar = sampler
        }
        defer { if let grammar { llama_sampler_free(grammar) } }

        // どの文脈で読むか。`.side` で、別の文脈が作れない・依頼が入らない時は、主の文脈に落とさず、誤りを返す
        // (主の文脈の覚えを消さない。呼ぶ側が「確かめていない」として扱う)
        let use = prompt.cache
        var slot = mainSlot
        if use == .side {
            guard let side = sideSlotIfFits(promptTokens: tokens.count, maxTokens: prompt.maxTokens) else {
                throw LLMError.sideContextUnavailable
            }
            slot = side
        }

        var stats = LlamaRunStats(cache: use, promptTokens: tokens.count, reusedTokens: 0, readTokens: 0,
                                  promptSeconds: 0, generatedTokens: 0, generateSeconds: 0)
        defer { lastRun = stats }

        let keep: Int
        if use == .none {
            // 毎回まっさらな状態から読む (前の依頼の内容を引きずらない)。覚えている並びも空にする
            llama_memory_clear(llama_get_memory(context), true)
            mainSlot.forget()
            keep = 0
        } else {
            keep = reuse(slot, for: tokens)
        }
        stats.reusedTokens = keep
        // 「部分の状態」を写す所 (使い回しの時だけ。今回新しく読む所の中だけ)
        let marks = use != .none && needsCheckpoints ? built.marks.filter { $0 > keep && $0 < tokens.count } : []

        do {
            var position = keep
            let promptStart = DispatchTime.now().uptimeNanoseconds
            while position < tokens.count {
                if shouldCancel() { throw LLMError.cancelled }
                var end = min(position + slot.batchSize, tokens.count)
                if let mark = marks.first(where: { $0 > position }), mark < end { end = mark }
                let isLast = end == tokens.count
                try fillBatch(slot.batch, tokens[position..<end], startingAt: position, wantLastLogits: isLast)
                try LLMBatchCheck.processed(llama_process(slot.context, LLAMA_PROCESS_TYPE_DECODE, slot.batch))
                // 読めた分だけを、KV に入っている並びに足す
                if use != .none { slot.tokens += tokens[position..<end] }
                stats.readTokens += end - position
                position = end
                stats.promptSeconds = Double(DispatchTime.now().uptimeNanoseconds - promptStart) / 1e9
                if marks.contains(position) { saveCheckpoint(slot) }
            }

            let generateStart = DispatchTime.now().uptimeNanoseconds
            let banned = prompt.japaneseOnly ? japaneseBanList() : nil
            var output: [UInt8] = []
            var lineStart = 0
            var recent: [llama_token] = []
            // onText に渡し終えたバイト数 (同じ文を二度渡さない)
            var sent = 0
            // やめた訳。ループを最後まで回った・上限で抜けた時は「上限」のまま
            var finish: Finish = .limit
            for step in 0..<maxNew {
                if shouldCancel() { throw LLMError.cancelled }
                guard let token = pick(slot.context, grammar: grammar, recent: recent, banned: banned) else {
                    finish = .noCandidate
                    break
                }
                if llama_vocab_is_eog(vocab, token) {
                    finish = .complete
                    break
                }
                if let grammar { llama_sampler_accept(grammar, token) }
                output += piece(token)
                stats.generatedTokens += 1
                stats.generateSeconds = Double(DispatchTime.now().uptimeNanoseconds - generateStart) / 1e9
                if let onText {
                    let ready = UTF8Prefix.completeLength(output)
                    if ready > sent {
                        sent = ready
                        onText(String(decoding: output[..<ready], as: UTF8.self))
                    }
                }
                if let newline = output.lastIndex(of: 0x0A), newline >= lineStart { lineStart = newline + 1 }
                // 1 行が長すぎる: 同じ語の繰り返しなどの暴走。ここで打ち切る
                if let limit = prompt.maxLineBytes, output.count - lineStart > limit { break }
                recent.append(token)
                if recent.count > Self.repeatWindow { recent.removeFirst() }
                guard step + 1 < maxNew else { break }
                try fillBatch(slot.batch, [token][...], startingAt: position, wantLastLogits: true)
                try LLMBatchCheck.processed(llama_process(slot.context, LLAMA_PROCESS_TYPE_DECODE, slot.batch))
                if use != .none { slot.tokens.append(token) }
                position += 1
            }
            stats.generateSeconds = Double(DispatchTime.now().uptimeNanoseconds - generateStart) / 1e9
            let text = String(decoding: output, as: UTF8.self)
            // 終わりに読み切れないかけらが残った時も、最後に渡す文を返す文と同じにする
            if let onText, sent < output.count { onText(text) }
            finishReason = finish
            return text
        } catch LLMError.cancelled {
            // 取り消し: 読めた分だけが並びに入っているので、使い回しはそのまま保てる
            throw LLMError.cancelled
        } catch {
            // 読むのに失敗した: KV に何が残ったか確かでないので、全部消して並びも空にする (安全の側に倒す)
            llama_memory_clear(llama_get_memory(slot.context), true)
            slot.forget()
            throw error
        }
    }

    /// 先読み: 依頼の頭 (system の文と例の終わりの印まで) だけを読んで、頭の覚えを作る。答えは作らない。
    /// もう読んである時 (前の回と頭が同じ) は、すぐ返る。`prompt.cache` が `.main` の時だけ働く (ほかは何もしない)。
    /// 束の合間に `shouldCancel` を見て、止めた時は `LLMError.cancelled` を投げ、主の文脈の覚えを「何も読んでいない」に戻す
    /// (読みかけを、次の回が正しい頭として使わないように)。
    /// 戻り値: 読んだトークンの数 (もう読んであれば 0)
    @discardableResult
    public func prime(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        // .main でない時は、何もしない (数も変えない)
        guard prompt.cache == .main else { return 0 }
        // 読む前に投げた回に、前の回の数を残さない
        lastRun = nil
        if shouldCancel() { throw LLMError.cancelled }
        let built = try promptTokens(prompt)
        // 頭の終わり (指示の文と例の後ろ)。区切りが分からない形の依頼は、先読みしない
        guard let end = built.marks.last, end > 0, end <= built.tokens.count else { return 0 }
        let head = Array(built.tokens[..<end])
        let limit = contextLength - 8
        guard head.count < limit else { throw LLMError.promptTooLong(tokens: head.count, limit: limit) }
        let slot = mainSlot

        var stats = LlamaRunStats(cache: .main, promptTokens: head.count, reusedTokens: 0, readTokens: 0,
                                  promptSeconds: 0, generatedTokens: 0, generateSeconds: 0)
        defer { lastRun = stats }
        // もう読んである: 覚えている並びの頭が、今の頭と同じ
        if slot.tokens.count >= head.count, Array(slot.tokens[..<head.count]) == head {
            stats.reusedTokens = head.count
            return 0
        }
        let keep = reuse(slot, for: head)
        stats.reusedTokens = keep
        let marks = needsCheckpoints ? built.marks.filter { $0 > keep && $0 <= head.count } : []
        // 旗の関数を、止める口 (llama.cpp の abort_callback) に渡す間だけ持つ
        return try withoutActuallyEscaping(shouldCancel) { cancel in
            // 先読みの間だけ、束の途中でも止められるようにする (llama.cpp が計算の合間に旗を見る)。
            // 終わったら必ず外す (答えの生成・.none の仕事には効かせない)
            let abortBox = AbortBox(shouldCancel: cancel)
            llama_set_abort_callback(slot.context, { data in
                guard let data else { return false }
                return Unmanaged<AbortBox>.fromOpaque(data).takeUnretainedValue().check()
            }, Unmanaged.passUnretained(abortBox).toOpaque())
            defer {
                llama_set_abort_callback(slot.context, nil, nil)
                withExtendedLifetime(abortBox) {}
            }
            do {
                var position = keep
                let start = DispatchTime.now().uptimeNanoseconds
                while position < head.count {
                    if shouldCancel() { throw LLMError.cancelled }
                    var stop = min(position + slot.batchSize, head.count)
                    if let mark = marks.first(where: { $0 > position }), mark < stop { stop = mark }
                    try fillBatch(slot.batch, head[position..<stop], startingAt: position, wantLastLogits: stop == head.count)
                    let processed = llama_process(slot.context, LLAMA_PROCESS_TYPE_DECODE, slot.batch)
                    // 束の途中で止めた (旗を見て、計算を打ち切った): 失敗でなく、止めた事にする
                    if abortBox.fired { throw LLMError.cancelled }
                    try LLMBatchCheck.processed(processed)
                    slot.tokens += head[position..<stop]
                    stats.readTokens += stop - position
                    position = stop
                    stats.promptSeconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
                    if marks.contains(position) { saveCheckpoint(slot) }
                }
                return stats.readTokens
            } catch {
                // 止めた・失敗した: 読みかけの覚えを捨てる (次の回は、頭から全部読む)
                llama_memory_clear(llama_get_memory(slot.context), true)
                slot.forget()
                throw error
            }
        }
    }

    // MARK: - 頭の使い回し

    /// 別の文脈を (無ければ作って) 返す。作れない・依頼と答えの上限が入らない時は nil
    private func sideSlotIfFits(promptTokens: Int, maxTokens: Int) -> CacheSlot? {
        // 答えの上限が主の文脈と同じに取れる時だけ使う (出る文を .none と変えない為)
        guard sideContextLength > 0, promptTokens + max(0, maxTokens) + 8 <= sideContextLength else { return nil }
        if sideSlot == nil, !sideFailed {
            sideSlot = makeSideSlot()
            if sideSlot == nil { sideFailed = true }
        }
        guard let side = sideSlot, promptTokens + max(0, maxTokens) + 8 <= side.contextLength else { return nil }
        return side
    }

    /// 同じモデルから、小さい別の文脈を作る (主の文脈と同じ設定で、長さだけを変える。差分も同じ物を重ねる)
    private func makeSideSlot() -> CacheSlot? {
        var cparams = contextParams
        cparams.n_ctx = UInt32(sideContextLength)
        cparams.n_batch = min(cparams.n_batch, UInt32(sideContextLength))
        cparams.n_ubatch = min(cparams.n_ubatch, cparams.n_batch)
        guard let ctx = llama_init_from_model(model, cparams) else { return nil }
        if let adapter {
            var adapters: [OpaquePointer?] = [adapter]
            var scales: [Float] = [adapterScale]
            guard llama_set_adapters_lora(ctx, &adapters, 1, &scales) == 0 else {
                llama_free(ctx)
                return nil
            }
        }
        guard let sideBatch = llama_batch_ext_init(ctx) else {
            llama_free(ctx)
            return nil
        }
        return CacheSlot(context: ctx, batch: sideBatch, contextLength: Int(llama_n_ctx(ctx)), batchSize: Int(cparams.n_batch))
    }

    /// 前の回に KV に入れた並びのうち、今の依頼と頭から同じ所までを残し、残した数を返す (0 なら全部消してある)。
    /// 最後の 1 トークンは必ず読ませる (次の字の確率を得る為)
    private func reuse(_ slot: CacheSlot, for tokens: [llama_token]) -> Int {
        let memory = llama_get_memory(slot.context)
        func startOver() -> Int {
            llama_memory_clear(memory, true)
            slot.forget()
            return 0
        }
        /// 決めた事の後に残す写しだけを残す (決め方は Core の checkpointsAfter)
        func trimCheckpoints(_ plan: LLMCacheReuse.Plan) {
            let keepCounts = LLMCacheReuse.checkpointsAfter(plan, checkpoints: slot.checkpoints.map(\.count))
            slot.checkpoints.removeAll { !keepCounts.contains($0.count) }
        }
        // 決め方は Core (LLMCacheReuse) の 1 か所。ここは、その通りに KV を動かすだけ
        let plan = LLMCacheReuse.plan(previous: slot.tokens, current: tokens, checkpoints: slot.checkpoints.map(\.count),
                                      usesCheckpoints: needsCheckpoints)
        let restoreTo: Int
        switch plan {
        case .startOver:
            return startOver()
        case .keep(let common):
            if common == slot.tokens.count { return common }
            // 後ろを消すだけ (位置は 0 から common - 1 が残り、続きは common から入れる)
            guard llama_memory_seq_rm(memory, 0, llama_pos(common), -1) else { return startOver() }
            slot.tokens.removeSubrange(common...)
            trimCheckpoints(plan)
            return common
        case .restore(let count):
            restoreTo = count
        }
        // 再帰の状態を持つモデルなど: 同じ所より手前で写しておいた「部分の状態」へ戻し、その後ろの KV を消す
        trimCheckpoints(plan)
        guard let checkpoint = slot.checkpoints.last, checkpoint.count == restoreTo else { return startOver() }
        let flags = llama_state_seq_flags(LLAMA_STATE_SEQ_FLAGS_PARTIAL_ONLY)
        let restored = checkpoint.data.withUnsafeBufferPointer { buffer in
            llama_state_seq_set_data_ext(slot.context, buffer.baseAddress, buffer.count, 0, flags)
        }
        guard restored > 0, llama_memory_seq_rm(memory, 0, llama_pos(checkpoint.count), -1) else { return startOver() }
        slot.tokens.removeSubrange(checkpoint.count...)
        return checkpoint.count
    }

    /// 今の「部分の状態」(再帰の状態・窓つきの注意の KV) を写して、並びの今の長さと一緒に覚える。
    /// 写せない時は、何もしない (次の回が、使い回せずに全部読むだけ)
    private func saveCheckpoint(_ slot: CacheSlot) {
        let flags = llama_state_seq_flags(LLAMA_STATE_SEQ_FLAGS_PARTIAL_ONLY)
        let size = llama_state_seq_get_size_ext(slot.context, 0, flags)
        guard size > 0 else { return }
        var data = [UInt8](repeating: 0, count: size)
        let written = data.withUnsafeMutableBufferPointer { buffer in
            llama_state_seq_get_data_ext(slot.context, buffer.baseAddress, size, 0, flags)
        }
        guard written > 0, written <= size else { return }
        if written < size { data.removeSubrange(written...) }
        let count = slot.tokens.count
        // 残す位置の決め方は Core (LLMCacheReuse)。多すぎたら、いちばん手前 (指示文の終わり) は残し、その次から捨てる
        let keepCounts = LLMCacheReuse.checkpointsAfterSaving(slot.checkpoints.map(\.count), newCount: count,
                                                              limit: Self.maxCheckpoints)
        slot.checkpoints.removeAll { $0.count >= count }
        slot.checkpoints.append(Checkpoint(count: count, data: data))
        slot.checkpoints.removeAll { !keepCounts.contains($0.count) }
    }

    // MARK: - 実装

    /// 入れ物を空にして、トークンを列 0 に入れる。位置は自動では入らないので、1 つずつ入れる。
    /// 出力の印も全部に明示して入れる (最後の 1 つだけ。読むのは最後のトークンの確率の 1 行だけ)。
    ///
    /// 入れられない時は、黙って進めずに `LLMError.decodeFailed` で止める。番号は llama.cpp の戻り値のまま:
    /// -1 = 入れ物が一杯、-2 = トークンが無効、-3 = 列の番号が無効 (`llama_batch_ext_add_token` の戻り値)。
    /// 位置か出力の印を入れられなかった時は、llama.cpp に無い番号 -100 (位置)・-101 (出力の印) を使う。
    /// 文をトークンに分けられなかった時 (`tokenize`) は -102 を使う。
    /// 番号の決まりは `LLMBatchCheck` (KikimimiCore) に在り、試験はそちらで確かめる
    private func fillBatch(_ batch: OpaquePointer, _ tokens: ArraySlice<llama_token>, startingAt start: Int,
                           wantLastLogits: Bool) throws {
        llama_batch_ext_clear(batch)
        for (k, token) in tokens.enumerated() {
            let idx = try LLMBatchCheck.added(llama_batch_ext_add_token(batch, 0, token))
            var pos = llama_pos(start + k)
            try LLMBatchCheck.positionSet(llama_batch_ext_set_pos(batch, idx, &pos))
            let output = wantLastLogits && k == tokens.count - 1
            try LLMBatchCheck.outputMarked(llama_batch_ext_set_output_logits(batch, idx, output))
        }
    }

    /// 日本語に出てこない文字 (cp932 に無い漢字・中国語の読点) を含むトークンの一覧。
    /// 途中で切れた UTF-8 のかけら (1 文字を数トークンで表す場合) は判定できないので外さない
    private func japaneseBanList() -> [Bool] {
        if let cached = nonJapaneseTokens { return cached }
        var mask = [Bool](repeating: false, count: vocabSize)
        for t in 0..<vocabSize {
            let bytes = piece(llama_token(t))
            guard !bytes.isEmpty, let text = String(bytes: bytes, encoding: .utf8) else { continue }
            mask[t] = Script.containsNonJapaneseHan(text)
        }
        nonJapaneseTokens = mask
        return mask
    }

    /// 次のトークンを選ぶ。文法があれば、文法に合うものの中でいちばん確からしいもの。
    /// 上位の候補だけで文法を確かめ、どれも合わないときだけ全語彙を確かめる (毎回全語彙を確かめると遅い)。
    /// banned に当たるトークンは選ばない。
    private func pick(_ context: OpaquePointer, grammar: UnsafeMutablePointer<llama_sampler>?, recent: [llama_token],
                      banned: [Bool]?) -> llama_token? {
        guard let logits = llama_get_logits_ith(context, -1) else { return nil }
        let recentSet = Set(recent)
        func adjusted(_ id: llama_token, _ value: Float) -> Float {
            guard recentSet.contains(id) else { return value }
            return value > 0 ? value / Self.repeatPenalty : value * Self.repeatPenalty
        }

        var top: [(id: llama_token, logit: Float)] = []
        top.reserveCapacity(Self.topK)
        var minIndex = 0
        for i in 0..<vocabSize {
            let v = logits[i]
            guard v.isFinite, banned?[i] != true else { continue }
            if top.count < Self.topK {
                top.append((llama_token(i), v))
                if top.count == Self.topK { minIndex = top.indices.min { top[$0].logit < top[$1].logit }! }
            } else if v > top[minIndex].logit {
                top[minIndex] = (llama_token(i), v)
                minIndex = top.indices.min { top[$0].logit < top[$1].logit }!
            }
        }
        for k in top.indices { top[k].logit = adjusted(top[k].id, top[k].logit) }
        top.sort { $0.logit > $1.logit }

        guard let grammar else { return top.first?.id }
        for candidate in top where accepts(grammar, candidate.id) {
            return candidate.id
        }

        if allCandidates.count != vocabSize {
            allCandidates = [llama_token_data](repeating: llama_token_data(id: 0, logit: 0, p: 0), count: vocabSize)
        }
        for i in 0..<vocabSize {
            let logit = banned?[i] == true ? -Float.infinity : adjusted(llama_token(i), logits[i])
            allCandidates[i] = llama_token_data(id: llama_token(i), logit: logit, p: 0)
        }
        return allCandidates.withUnsafeMutableBufferPointer { buffer -> llama_token? in
            var array = llama_token_data_array(data: buffer.baseAddress, size: buffer.count, selected: -1, sorted: false)
            llama_sampler_apply(grammar, &array)
            guard let data = array.data else { return nil }
            var best: llama_token? = nil
            var bestValue = -Float.infinity
            for k in 0..<array.size where data[k].logit.isFinite && data[k].logit > bestValue {
                best = data[k].id
                bestValue = data[k].logit
            }
            return best
        }
    }

    /// 文法がこのトークンを受け付けるか
    private func accepts(_ grammar: UnsafeMutablePointer<llama_sampler>, _ token: llama_token) -> Bool {
        var data = llama_token_data(id: token, logit: 0, p: 0)
        return withUnsafeMutablePointer(to: &data) { pointer in
            var array = llama_token_data_array(data: pointer, size: 1, selected: -1, sorted: false)
            llama_sampler_apply(grammar, &array)
            return pointer.pointee.logit.isFinite
        }
    }

    private func piece(_ token: llama_token) -> [UInt8] {
        var buffer = [CChar](repeating: 0, count: 64)
        var n = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if n < 0 {
            buffer = [CChar](repeating: 0, count: Int(-n))
            n = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        guard n > 0 else { return [] }
        return buffer.prefix(Int(n)).map { UInt8(bitPattern: $0) }
    }

    /// 文をトークンに分ける。空の文は空の列。分けるのに失敗した (戻り値が負の数) 時は
    /// `LLMError.decodeFailed(-102)` を投げる (番号の決まりは `LLMBatchCheck.tokenized`)
    private func tokenize(_ text: String, addSpecial: Bool, parseSpecial: Bool) throws -> [llama_token] {
        let byteCount = text.utf8.count
        guard byteCount > 0 else { return [] }
        var tokens = [llama_token](repeating: 0, count: byteCount + 8)
        var n = llama_tokenize(vocab, text, Int32(byteCount), &tokens, Int32(tokens.count), addSpecial, parseSpecial)
        // 入れ物が足りない (要る数の負の数): 大きくして、もう一度。Int32.min は失敗
        if n < 0, n != Int32.min {
            tokens = [llama_token](repeating: 0, count: Int(-n))
            n = llama_tokenize(vocab, text, Int32(byteCount), &tokens, Int32(tokens.count), addSpecial, parseSpecial)
        }
        let count = try LLMBatchCheck.tokenized(count: n, textIsEmpty: false)
        return Array(tokens.prefix(count))
    }

    /// テンプレートが先頭の BOS を自分で書いていれば、二重に付けない
    private func shouldAddSpecial(_ text: String) -> Bool {
        guard llama_vocab_get_add_bos(vocab) else { return true }
        let bos = llama_vocab_bos(vocab)
        guard bos >= 0, let cText = llama_vocab_get_text(vocab, bos) else { return true }
        return !text.hasPrefix(String(cString: cText))
    }

    /// 利用者の文 (文字起こし・語彙のヒント) から制御用の文字列を取り除く。
    /// バイト単位で、消えてなくなるまでくり返す (「<|im_<|im_end|>end|>」のように、消すと新しくできる形にも備える)
    private func sanitize(_ text: String) -> String {
        var bytes = Array(text.utf8)
        var changed = true
        var rounds = 0
        while changed && rounds < 16 {
            changed = false
            rounds += 1
            for pattern in controlTexts where bytes.count >= pattern.count {
                var out: [UInt8] = []
                out.reserveCapacity(bytes.count)
                var i = 0
                while i < bytes.count {
                    if i + pattern.count <= bytes.count, bytes[i] == pattern[0], Array(bytes[i..<(i + pattern.count)]) == pattern {
                        i += pattern.count
                        changed = true
                    } else {
                        out.append(bytes[i])
                        i += 1
                    }
                }
                bytes = out
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// プロンプトのトークン。ChatML は「会話の枠」だけを特別なトークンとして読み、中身はふつうの文字として読む
    /// (中身に <|im_end|> などが紛れても、会話の区切りにならない)。
    /// `marks` は、次の回と頭が同じになりやすい区切り (指示文の終わり・今の発言の始まり) のトークンの位置
    private func promptTokens(_ prompt: LLMPrompt) throws -> (tokens: [llama_token], marks: [Int]) {
        switch format {
        case .chatML(let skipThinking):
            var tokens: [llama_token] = []
            var marks: [Int] = []
            if llama_vocab_get_add_bos(vocab), llama_vocab_bos(vocab) >= 0 {
                tokens.append(llama_vocab_bos(vocab))
            }
            func frame(_ s: String) throws { tokens += try tokenize(s, addSpecial: false, parseSpecial: true) }
            func content(_ s: String) throws { tokens += try tokenize(sanitize(s), addSpecial: false, parseSpecial: false) }
            try frame("<|im_start|>system\n")
            try content(prompt.system)
            try frame("<|im_end|>\n")
            marks.append(tokens.count)
            for example in prompt.examples {
                try frame("<|im_start|>user\n")
                try content(example.user)
                try frame("<|im_end|>\n<|im_start|>assistant\n")
                try content(example.assistant)
                try frame("<|im_end|>\n")
            }
            if marks.last != tokens.count { marks.append(tokens.count) }
            try frame("<|im_start|>user\n")
            try content(prompt.user)
            try frame("<|im_end|>\n<|im_start|>assistant\n")
            if skipThinking { try frame("<think>\n\n</think>\n\n") }
            return (tokens, marks)
        case .builtin(let template):
            var messages: [(role: String, content: String)] = [("system", sanitize(prompt.system))]
            for example in prompt.examples {
                messages.append(("user", sanitize(example.user)))
                messages.append(("assistant", sanitize(example.assistant)))
            }
            messages.append(("user", sanitize(prompt.user)))
            let text = LlamaEngine.applyTemplate(template, messages) ?? messages.map(\.content).joined(separator: "\n\n") + "\n\n"
            // 区切りの位置は分からないので、写しは取らない (ふつうの注意だけのモデルなら、写し無しで使い回せる)
            return (try tokenize(text, addSpecial: shouldAddSpecial(text), parseSpecial: true), [])
        }
    }

    private static func applyTemplate(_ template: String, _ messages: [(role: String, content: String)]) -> String? {
        let roles = messages.map { strdup($0.role) }
        let contents = messages.map { strdup($0.content) }
        defer {
            roles.forEach { free($0) }
            contents.forEach { free($0) }
        }
        var chat = zip(roles, contents).map { llama_chat_message(role: UnsafePointer($0), content: UnsafePointer($1)) }
        let total = messages.reduce(0) { $0 + $1.content.utf8.count + $1.role.utf8.count }
        var buffer = [CChar](repeating: 0, count: max(1024, total * 2 + 256))
        var n = llama_chat_apply_template(template, &chat, chat.count, true, &buffer, Int32(buffer.count))
        if n > Int32(buffer.count) {
            buffer = [CChar](repeating: 0, count: Int(n) + 1)
            n = llama_chat_apply_template(template, &chat, chat.count, true, &buffer, Int32(buffer.count))
        }
        guard n >= 0, n <= Int32(buffer.count) else { return nil }
        return String(decoding: buffer.prefix(Int(n)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static let setUpOnce: Void = {
        // llama.cpp は読み込みの様子などを大量に出すので、エラーだけを残す (初期化の出力も抑えるため先に設定する)
        llama_log_set({ level, text, _ in
            guard level == GGML_LOG_LEVEL_ERROR, let text else { return }
            fputs(String(cString: text), stderr)
        }, nil)
        #if os(Linux)
        // 検証用の Linux 版 llama.cpp は CPU の処理部を別ファイルにしている (macOS 版は中に組み込み済み)
        if let dir = ProcessInfo.processInfo.environment["GGML_BACKEND_DIR"], !dir.isEmpty {
            ggml_backend_load_all_from_path(dir)
        } else {
            ggml_backend_load_all()
        }
        #endif
        llama_backend_init()
    }()

    private static func setUp() {
        _ = setUpOnce
    }
}

/// 直近の 1 回の generate の数え (チャットの速さの測りに使う)
public struct LlamaRunStats: Sendable, Equatable {
    /// 実際に使った文脈。`.side` を頼んでも別の文脈が使えなかった時は `.none`
    public var cache: LLMCacheUse
    /// 依頼の全部のトークン数
    public var promptTokens: Int
    /// 前の回から使い回した (読まずに済んだ) トークン数
    public var reusedTokens: Int
    /// 今回読ませたトークン数 (取り消し・失敗の時は、そこまでに読めた数)
    public var readTokens: Int
    /// 読ませるのに掛かった秒
    public var promptSeconds: Double
    /// 出したトークン数 (終わりの印は数えない)
    public var generatedTokens: Int
    /// 出すのに掛かった秒
    public var generateSeconds: Double
}

/// 1 つの文脈と、その KV に今入っているトークンの並び (読ませた依頼と、出して読ませた答え。読めた分だけ)
private final class CacheSlot {
    let context: OpaquePointer
    let batch: OpaquePointer
    let contextLength: Int
    let batchSize: Int
    var tokens: [llama_token] = []
    /// 写しておいた「部分の状態」(位置の小さい順)
    var checkpoints: [Checkpoint] = []

    init(context: OpaquePointer, batch: OpaquePointer, contextLength: Int, batchSize: Int) {
        self.context = context
        self.batch = batch
        self.contextLength = contextLength
        self.batchSize = batchSize
    }

    /// 覚えている並びと写しを捨てる (KV を消した時に呼ぶ)
    func forget() {
        tokens = []
        checkpoints = []
    }
}

/// 並びの頭 `count` 個を読み終えた時の「部分の状態」の写し (llama_state_seq_get_data_ext の PARTIAL_ONLY)
private struct Checkpoint {
    let count: Int
    let data: [UInt8]
}

/// 先読みの abort_callback へ渡す入れ物 (旗を見て、止めると決めたかを覚える)
private final class AbortBox: @unchecked Sendable {
    private let shouldCancel: () -> Bool
    private let lock = NSLock()
    private var didFire = false

    init(shouldCancel: @escaping () -> Bool) {
        self.shouldCancel = shouldCancel
    }

    /// 計算の合間に llama.cpp が呼ぶ。true で打ち切る
    func check() -> Bool {
        guard shouldCancel() else { return false }
        lock.lock()
        didFire = true
        lock.unlock()
        return true
    }

    var fired: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didFire
    }
}

/// 読み込み中の progress_callback へ渡す入れ物
private final class LoadBox {
    let shouldCancel: () -> Bool
    init(shouldCancel: @escaping () -> Bool) {
        self.shouldCancel = shouldCancel
    }
}
