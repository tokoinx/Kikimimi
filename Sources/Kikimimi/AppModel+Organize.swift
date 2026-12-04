// 保存した結果を整理する所: 名前を変える・フォルダに入れる・タグを付ける・タグで左の一覧を絞る。
// 整える決まりと一覧の並びは KikimimiCore の LibraryLabels に在る。ここは、ジョブに入れて保存させる所だけ。

import Foundation
import KikimimiCore

/// 名前を入れる画面 (NameSheet) で入れている物
struct NameRequest: Identifiable, Equatable {
    enum Kind: Equatable {
        /// 結果の名前を変える
        case rename
        /// 新しいフォルダを作って、結果を入れる
        case newFolder
        /// 新しいタグを作って、結果に付ける
        case newTag
        /// 話者 (番号) の名前を変える (行の右クリックの「話者の名前を変える…」)
        case speaker(Int)
    }

    let id = UUID()
    let kind: Kind
    let jobID: UUID
}

extension AppModel {
    /// 名前・フォルダ・タグを変えられるか (右クリックのメニューに出すか)。保存した結果だけ。
    /// 文字起こし中・保存していない結果は出さない (変えても、終わって保存する時に書かれるだけで、
    /// 失敗・中止した結果では何も残らないので、出さないほうが分かりやすい)
    func canOrganize(_ job: Job) -> Bool {
        job.inLibrary
    }

    /// 結果の名前を変える。整えて空になる名前は断る (false)。長い名前は上限で切る。
    /// 横断検索の当たりの見出しにも、すぐ入れる (探し直さなくても、新しい名前が出る)
    @discardableResult
    func rename(_ job: Job, to text: String) -> Bool {
        guard let name = LibraryLabels.title(text) else { return false }
        guard name != job.name else { return true }
        job.name = name
        if let i = librarySearchResults.firstIndex(where: { $0.id == job.id }) {
            librarySearchResults[i].name = name
        }
        return true
    }

    /// 結果をフォルダに入れる (nil・空ならフォルダから出す)。大文字と小文字だけが違う、在るフォルダが在れば、そちらに入れる
    func setFolder(_ text: String?, for job: Job) {
        let folder = LibraryLabels.folder(text).map { name in
            libraryFolders.first { LibraryLabels.key($0) == LibraryLabels.key(name) } ?? name
        }
        if job.folder != folder { job.folder = folder }
    }

    /// 結果のタグを置き換える (整えて、重なりを除き、並べる)。ほかの結果に在るタグと大文字と小文字だけが違う時は、在る書き方にする
    func setTags(_ list: [String], for job: Job) {
        let existing = libraryTags
        let spelled = list.map { raw in
            LibraryLabels.tag(raw).map { tag in existing.first { LibraryLabels.key($0) == LibraryLabels.key(tag) } ?? tag } ?? raw
        }
        let tags = LibraryLabels.tags(spelled)
        if job.tags != tags { job.tags = tags }
        clearTagFilterIfUnused()
    }

    /// タグを付ける・外す (付いていれば外す)
    func toggleTag(_ tag: String, for job: Job) {
        guard let name = LibraryLabels.tag(tag) else { return }
        let key = LibraryLabels.key(name)
        if job.tags.contains(where: { LibraryLabels.key($0) == key }) {
            setTags(job.tags.filter { LibraryLabels.key($0) != key }, for: job)
        } else {
            setTags(job.tags + [name], for: job)
        }
    }

    /// 名前を入れる画面の「OK」: 頼みの種類に合わせて入れる。入れられない (空の名前・結果が無い) 時は false
    @discardableResult
    func applyName(_ text: String, for request: NameRequest) -> Bool {
        guard let job = jobs.first(where: { $0.id == request.jobID }) else { return false }
        switch request.kind {
        case .rename:
            return rename(job, to: text)
        case .newFolder:
            guard LibraryLabels.folder(text) != nil else { return false }
            setFolder(text, for: job)
            return true
        case .newTag:
            guard let tag = LibraryLabels.tag(text) else { return false }
            if !job.tags.contains(where: { LibraryLabels.key($0) == LibraryLabels.key(tag) }) {
                setTags(job.tags + [tag], for: job)
            }
            return true
        case .speaker(let number):
            renameSpeaker(number, to: text, in: job)
            return true
        }
    }

    /// 左の一覧の絞り込みのタグを決める (nil で全部の結果)
    func setLibraryTagFilter(_ tag: String?) {
        let next = tag.flatMap { name in libraryTags.first { LibraryLabels.key($0) == LibraryLabels.key(name) } }
        if libraryTagFilter != next { libraryTagFilter = next }
    }

    /// 絞り込みのタグを、どの結果も持たなくなったら、絞るのをやめる
    func clearTagFilterIfUnused() {
        guard let filter = libraryTagFilter else { return }
        let key = LibraryLabels.key(filter)
        if !jobs.contains(where: { $0.tags.contains { LibraryLabels.key($0) == key } }) {
            libraryTagFilter = nil
        }
    }

    /// 一覧の結果 (一覧の順) の、フォルダとタグ
    private var libraryEntries: [LibraryLabels.Entry] {
        jobs.map { LibraryLabels.Entry(id: $0.id, folder: $0.folder, tags: $0.tags) }
    }

    /// 左の一覧に出すまとまり (フォルダに入っていない結果、次にフォルダごと。絞り込みのタグが在れば、その結果だけ)。
    /// 読むのは、一覧の結果の並びと、各結果のフォルダとタグと、絞り込みのタグだけ (行の状態・進み具合では作り直さない)
    var libraryGroups: [LibraryLabels.Group] {
        LibraryLabels.groups(libraryEntries, tagFilter: libraryTagFilter)
    }

    /// 使われているタグの全部 (並べた物)
    var libraryTags: [String] {
        LibraryLabels.allTags(libraryEntries)
    }

    /// 使われているフォルダの全部 (並べた物)
    var libraryFolders: [String] {
        LibraryLabels.allFolders(libraryEntries)
    }
}
