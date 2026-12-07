import Foundation

/// 手元に無いモデルを「使う」設定の案を、そのモデルのダウンロードの依頼に置き換える。
/// LLM は「9B を使って」に `[[set llmModelID=qwen3.5-9b]]` (未取得) と書く事が在る。そのままでは「今は変えられない」札で
/// 止まるので、代わりにダウンロードの札 (確認の段) を出す。取り終わった後の「使う」ボタンは、ダウンロードの札に在る
public enum ChatMissingModel {
    /// モデルを選ぶ設定の鍵
    public static let modelKeys: Set<String> = [SettingKey.modelID.rawValue, SettingKey.llmModelID.rawValue,
                                                SettingKey.chatLLMModelID.rawValue]

    /// 案が、手元に無い (一覧に在り、取れる) モデルを使う物なら、そのモデルのダウンロードの依頼。ほかは nil
    /// (手元に在る・空の値 (「監査・翻訳と同じ」)・自分で足したファイルなどは、今までどおり設定の札)
    public static func downloadRequest(key: String, value: String, isInstalled: (String) -> Bool) -> ChatActionRequest? {
        guard modelKeys.contains(key), !value.isEmpty, !isInstalled(value) else { return nil }
        return ChatActions.request(name: "download", value: value)
    }

    /// 案と動作の並びを分け直す: 手元に無いモデルの案を外し、そのダウンロードの依頼を動作の後ろに足す
    /// (同じモデルのダウンロードがもう在れば、足さない)
    public static func split(proposals: [ChatSettingProposal], actions: [ChatActionRequest],
                             isInstalled: (String) -> Bool) -> (proposals: [ChatSettingProposal], actions: [ChatActionRequest]) {
        var kept: [ChatSettingProposal] = []
        var all = actions
        for proposal in proposals {
            guard let download = downloadRequest(key: proposal.key, value: proposal.value, isInstalled: isInstalled) else {
                kept.append(proposal)
                continue
            }
            if !all.contains(where: { $0.normalized == download.normalized }) { all.append(download) }
        }
        return (kept, all)
    }
}
