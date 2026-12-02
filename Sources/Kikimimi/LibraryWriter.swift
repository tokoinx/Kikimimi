import Foundation
import KikimimiCore
import os

/// ライブラリ (保存した結果) の読み書きを、裏の 1 本の列 (シリアルキュー) で、頼まれた順に行う。
/// メインスレッドは、結果の写し (SavedDocument は値) を作って渡すだけにする
/// (数千行の文字起こしを JSON にするのは、メインスレッドでは行わない)
final class LibraryWriter: Sendable {
    let store: LibraryStore
    private let queue = DispatchQueue(label: "local.kikimimi.library", qos: .utility)

    init(store: LibraryStore) {
        self.store = store
    }

    /// 列の最後に積む (すぐに戻る)
    func async(_ work: @escaping @Sendable (LibraryStore) -> Void) {
        let store = store
        queue.async { work(store) }
    }

    /// 列の最後に積み、終わるまで待つ (メインスレッドは止めない)
    func run<T: Sendable>(_ work: @escaping @Sendable (LibraryStore) throws -> T) async -> Result<T, Error> {
        let store = store
        return await withCheckedContinuation { (continuation: CheckedContinuation<Result<T, Error>, Never>) in
            queue.async {
                continuation.resume(returning: Result { try work(store) })
            }
        }
    }

    /// それまでに積んだものが、すべて書き終わるまで待つ (終了の前・確認用)
    func flush() {
        queue.sync {}
    }

    /// ゴミ箱に入れる。入れられなければ投げる (その場では消さない。ゴミ箱の無い場所などで、取り戻せない消し方をしない)。
    /// もう無い物は、何もしない
    static func trash(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        if trashFailsForSelfTest.withLock({ $0 }) {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
        }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    /// 確認用の起動の時だけ効く口: true の間、ゴミ箱に入れられなかった事にする
    /// (ゴミ箱の無い場所を、確認の中で作れないため)。裏の列から読むので、鍵で守る
    private static let trashFailsForSelfTest = OSAllocatedUnfairLock(initialState: false)

    /// 確認用の起動 (--selftest-…) の時だけ、ゴミ箱に入れられなかった事にするかを変える。ふだんの起動では何もしない
    static func setTrashFailsForSelfTest(_ fails: Bool) {
        guard LaunchMode.current.isSelfTest else { return }
        trashFailsForSelfTest.withLock { $0 = fails }
    }
}
