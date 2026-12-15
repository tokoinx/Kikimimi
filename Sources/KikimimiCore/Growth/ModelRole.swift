import Foundation

/// モデルの役目。「モデル」= 土台 (Whisper・LLM) + 差分 (LoRA) + メモリ + 辞書 (台帳・訳の記憶) + 語彙のヒント + スイッチ。
/// 役目ごとに、出力を変える物を分けて持つ (指紋・テスト・履歴の違いの要約が、役目ごとに働く)
@frozen public enum ModelRole: String, CaseIterable, Codable, Sendable {
    /// 文字起こし (Whisper)
    case transcription
    /// 監査 (聞き取りミスの見直し)
    case audit
    /// 翻訳
    case translation
    /// チャット
    case chat
}

extension SettingKey {
    /// この設定が出力を変える役目。空 = モデルの状態に入れない (画面の好み・作業の好み・安全の設定)。
    /// 設定を足したら、ここに足す (足し忘れは、コンパイルが止める。default を書かない)。
    /// 分類を変えたら、`ModelRoleTests` の名前の一覧も直す (考えずに通らないように、試験の中に名前で書いてある)
    public var modelRoles: Set<ModelRole> {
        switch self {
        // 文字起こしの出力を変える
        case .modelID, .preferAccuracy, .useVAD, .autoVADOff, .filterHallucinations, .autoMixedLanguage:
            return [.transcription]
        // 語彙のヒント: 文字起こしの初めの文 (initialPrompt) と、監査・翻訳の用語集の両方に入る (`AppModel.effectiveHint`)
        case .initialPrompt:
            return [.transcription, .audit, .translation]
        // 学習した直しを使うか: 監査の規則に加えて、正しい語が語彙のヒントに足される
        // (`CorrectionLedger.glossary(adding:)`。文字起こし・監査・翻訳のどれもが、そのヒントを使う)
        case .useLedger:
            return [.transcription, .audit, .translation]
        // 監査・翻訳の LLM。チャットの LLM が「監査・翻訳と同じ」(空の文) の時は、チャットもこの LLM を使う。
        // その場合分けは、指紋 (`ModelState.fingerprint(for:)`) が値を見て行う
        case .llmModelID:
            return [.audit, .translation, .chat]
        case .chatLLMModelID, .chatInstructions:
            return [.chat]
        case .auditInstructions, .auditContextCheck:
            return [.audit]
        case .translationInstructions, .reuseTranslationMemory:
            return [.translation]
        // 差分は、監査には監査用、翻訳には翻訳用だけを使う (`AdapterFiles.activePath`)。チャットには使わない
        case .useAdapter:
            return [.audit, .translation]
        // 言いよどみを隠す: 画面と書き出しで隠すだけで、保存する文字は変えない (`FillerFilter`。設定の定義の注釈)
        case .hideFillers:
            return []
        // 仕事の指定 (何語を文字にするか・何語へ訳すか・画面の言語)
        case .uiLanguage, .languageCode, .translationLanguage:
            return []
        // 作業の好み (自動で監査・翻訳するか・文字起こしの途中を見せるか)
        case .autoAudit, .autoTranslate, .livePreview:
            return []
        // 画面
        case .showBilingual, .showNotes, .showOutline, .notesWidth, .practice, .practiceDictation:
            return []
        // 安全の設定: 履歴から戻す時に、決して変えない
        case .chatAutoApply:
            return []
        }
    }

    /// モデルの状態に入る設定 (`modelRoles` が空でない物)。並びは `SettingKey.allCases` の順
    public static var modelStateKeys: [SettingKey] {
        allCases.filter { !$0.modelRoles.isEmpty }
    }
}
