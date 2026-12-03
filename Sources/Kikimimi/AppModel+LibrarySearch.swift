// 横断検索の所: 左の列の検索の欄から、ライブラリ全部の結果を探し、当たりを押すと、その結果のその行へ跳ぶ。

import Foundation
import KikimimiCore

extension AppModel {
    /// 打ってから探し始めるまでの待ち (秒)。続けて打つ間は、前の探しを取り消す
    static let librarySearchDelay: Double = 0.25

    /// 左の列で、結果の一覧の代わりに当たりの一覧を出しているか (検索語が空でない間)
    var isShowingLibrarySearch: Bool {
        !librarySearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 検索語が変わった: 前の探しを取り消し、少し待ってから探す。空になったら、当たりを消す
    func scheduleLibrarySearch() {
        librarySearchTask?.cancel()
        let query = librarySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            librarySearchTask = nil
            librarySearchResults = []
            librarySearchQuery = ""
            return
        }
        librarySearchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.librarySearchDelay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            await self.runLibrarySearch(query)
        }
    }

    /// 探す。結果の写し (id・名前・区間) をメインで作り、探すのは裏で行う。取り消されたら、答えを捨てる
    private func runLibrarySearch(_ query: String) async {
        let sources = jobs.compactMap { job in
            job.transcript.map { LibrarySearch.Source(id: job.id, name: job.name, segments: $0.segments) }
        }
        let worker = Task.detached(priority: .userInitiated) {
            LibrarySearch.search(sources, query: query, shouldStop: { Task.isCancelled })
        }
        let results = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled,
              librarySearchText.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        librarySearchResults = results
        librarySearchQuery = query
    }

    /// 当たりを押した: その結果を選び (結果の中の検索語は空になる = 前後の文も見える)、その区間の行が一覧の中ほどに
    /// 見える所まで動かす。音声が読み込めていれば、再生位置もその区間の始まりへ動かす (再生はしない。再生位置の行に色が付く)。
    /// 当たりの一覧は、出したまま (続けて別の当たりを押せる)
    func openLibrarySearchHit(jobID: UUID, hit: LibrarySearch.Hit) {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return }
        select(job)
        if job.url != nil, player.url == job.url {
            player.seek(to: hit.start)
        }
        practice.requestListJump(jobID: job.id, segmentID: hit.segmentID, start: hit.start)
    }

    /// 当たりの見出し (結果の名前) を押した: その結果を選ぶだけ (行は動かさない)
    func openLibrarySearchResult(jobID: UUID) {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return }
        select(job)
    }
}
