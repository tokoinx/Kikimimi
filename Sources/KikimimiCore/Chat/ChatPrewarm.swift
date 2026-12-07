import Foundation

/// 先読みを決める時の、アプリの今の様子 (値だけ)
public struct ChatPrewarmConditions: Sendable, Equatable {
    /// チャットの窓が見えている
    public var windowVisible: Bool
    /// チャットの LLM が手元に在る
    public var llmInstalled: Bool
    /// チャットが答えを作っている途中
    public var isAnswering: Bool
    /// 先読みがもう走っている
    public var isPriming: Bool
    /// LLM のほかの仕事 (監査・翻訳・要約・議事録・質問など) が動いている・待っている
    public var otherLLMWork: Bool
    /// 録音中・文字起こし中
    public var recordingOrTranscribing: Bool
    /// メモリの少ない Mac
    public var memoryTight: Bool
    /// 確認用の起動・確認用の答えや生成器が入っている (本物のモデルを読み込まない)
    public var selfTest: Bool

    public init(windowVisible: Bool, llmInstalled: Bool, isAnswering: Bool = false, isPriming: Bool = false,
                otherLLMWork: Bool = false, recordingOrTranscribing: Bool = false, memoryTight: Bool = false,
                selfTest: Bool = false) {
        self.windowVisible = windowVisible
        self.llmInstalled = llmInstalled
        self.isAnswering = isAnswering
        self.isPriming = isPriming
        self.otherLLMWork = otherLLMWork
        self.recordingOrTranscribing = recordingOrTranscribing
        self.memoryTight = memoryTight
        self.selfTest = selfTest
    }
}

/// 先読み (チャットの窓が見えている間に、指示の文だけを先に LLM に読ませる) を走らせるか・止めるかの決まり
public enum ChatPrewarm {
    /// 走らせてよいか。窓が見えていて、LLM が在り、ほかに何も LLM や重い仕事を使っていない時だけ
    public static func shouldRun(_ c: ChatPrewarmConditions) -> Bool {
        c.windowVisible && c.llmInstalled && !c.isAnswering && !c.isPriming && !c.otherLLMWork
            && !c.recordingOrTranscribing && !c.memoryTight && !c.selfTest
    }

    /// 走っている先読みを止めるか。窓を閉じた・録音や文字起こし・LLM のほかの仕事が始まった時。
    /// 利用者が発言を送った時 (答えを作り始めた時) は止めない (同じ読みが要るので、先読みの後に答えが走る)
    public static func shouldStop(_ c: ChatPrewarmConditions) -> Bool {
        !c.windowVisible || c.recordingOrTranscribing || c.otherLLMWork
    }
}
