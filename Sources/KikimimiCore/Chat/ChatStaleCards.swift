import Foundation

/// チャットの札のうち、利用者が次の発言を送った時に閉じる (「変更なし」にする) 物の決め (画面に頼らない所)。
///
/// 閉じるのは、まだ押すのを待っていて、その時点で変えられない札 (「変える」が出ず、理由と「キャンセル」だけの札) だけ。
/// 変えられる札 (「変える」が出ている札) は残す。変えられないかは、アプリの `AppModel.unavailableReason(for:)` で見る
public enum ChatStaleCards {
    /// 決めに要る、札 1 つの様子
    public struct Card: Equatable, Sendable {
        public let id: UUID
        /// 設定の鍵 (`ChatSettingProposal.key`)
        public let key: String
        /// まだ押すのを待っている (`.pending`)
        public let isPending: Bool

        public init(id: UUID, key: String, isPending: Bool) {
            self.id = id
            self.key = key
            self.isPending = isPending
        }
    }

    /// 閉じる札の id。isUnavailable は、その鍵の設定が今は変えられない時に true を返す
    public static func idsToClose(_ cards: [Card], isUnavailable: (String) -> Bool) -> Set<UUID> {
        Set(cards.filter { $0.isPending && isUnavailable($0.key) }.map(\.id))
    }
}
