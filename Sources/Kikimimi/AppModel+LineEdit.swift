// 聞き取った文を、利用者が手で直す所 (行の右クリックの「この行を直す…」・原文の「直した」の印)。
// 中身の決まりは KikimimiCore の LineEdit.swift (Transcript.setLineText・revertLineEdit・LineEdit.ledgerUpdate)。

import Foundation
import KikimimiCore

extension AppModel {
    /// 行を直す画面を開く (文字起こしが終わった結果だけ。訳を直す画面と同じ守り)。
    /// ids は行が持つ区間の全部 (対訳の行は、訳のまとまりの区間の全部。画面は区間ごとに入力欄を出す)
    func requestLineEdit(_ ids: [UUID], in job: Job) {
        guard job.status == .done, job.transcript != nil, !ids.isEmpty else { return }
        lineEdit = LineEditRequest(jobID: job.id, segmentIDs: ids)
    }

    /// 区間ごとの文を、利用者の文に直す (行を直す画面の「保存」)。何か変えたら true。
    /// 結果への代入は 1 回だけ (保存と一覧の作り直しが 1 回で済むように)。
    /// learning は、区間ごとの「学習した直しの台帳に覚えさせる組」。texts に在って learning に無い区間は、覚えない
    /// (前に覚えさせていれば取り消す)。ただし keepLearned なら、learning に無い区間は、前に覚えさせた組をそのまま残す
    /// (すべて置き換えるが使う。置き換えた行の、前の直しで覚えた組を取り消さないため)。
    /// 学習した直しを使わない設定 (useLedger が切) の時は、台帳にも組にも触らない。
    /// 文は変わらず、組だけが変わった区間も、組を置き換える。
    /// 保存は、結果に入れれば自動 (`Job.transcript` の didSet)。翻訳は自動では走らせない
    /// (監査の直しを反映した時と同じ: 行に「訳」が出る)
    @discardableResult
    func setLineTexts(_ texts: [UUID: String], learning: [UUID: AuditChange.Pair] = [:], keepLearned: Bool = false,
                      in job: Job) -> Bool {
        applyLineTexts(texts, learning: learning, keepLearned: keepLearned, in: job) != nil
    }

    /// 台帳に当てた 1 つの変更 (元に戻す時に、逆に当てるため)
    struct LedgerChange: Equatable {
        var update: LineEdit.LedgerUpdate
        /// 覚えさせた時の言語 (その行の言語)
        var language: String?
    }

    /// `setLineTexts` の中身。何も変えなければ nil。変えたら、台帳に当てた変更 (無ければ空) を返す
    func applyLineTexts(_ texts: [UUID: String], learning: [UUID: AuditChange.Pair] = [:], keepLearned: Bool = false,
                        in job: Job) -> [LedgerChange]? {
        guard job.status == .done, var transcript = job.transcript else { return nil }
        // 何行もまとめて直す (1 行ずつ直すと、行ごとに全部の区間をなめるので、5 万行の置き換えで数十秒固まった)。
        // 行の順と結果は、1 行ずつ直していた時と同じ (Transcript.setLineTexts の決まり)
        var items: [Transcript.LineTextItem] = []
        items.reserveCapacity(texts.count)
        for (id, text) in texts {
            if !useLedger || (keepLearned && learning[id] == nil) {
                // 前に覚えさせた組を、そのまま残す (直しを聞き取った文に戻した時だけ、下で取り消す)
                items.append(Transcript.LineTextItem(id: id, text: text))
            } else {
                items.append(Transcript.LineTextItem(id: id, text: text, learned: .set(learning[id]), relearnWhenTextIsSame: true))
            }
        }
        let outcomes = transcript.setLineTexts(items, date: Date())
        guard !outcomes.isEmpty else { return nil }
        var ledgerChanges: [LedgerChange] = []
        if useLedger {
            // 区間の言語を引く表 (台帳に当てる時に、行ごとに区間をなめないように)
            let segmentByID = Dictionary(transcript.segments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for outcome in outcomes {
                // 直しを聞き取った文に戻した時は、記録が無くなるので、覚えた組も無い (取り消す)
                let update = LineEdit.ledgerUpdate(old: outcome.oldLearned, new: outcome.edit?.learned)
                if let change = apply(update, segment: outcome.id, heard: outcome.edit?.heard, in: transcript,
                                      segmentByID: segmentByID) {
                    ledgerChanges.append(change)
                }
            }
        }
        job.transcript = transcript
        if !ledgerChanges.isEmpty { saveLedger() }
        return ledgerChanges
    }

    /// 1 つの区間の文を直す (`setLineTexts` の 1 区間の形)
    @discardableResult
    func setLineText(_ text: String, segment id: UUID, learning pair: AuditChange.Pair? = nil, in job: Job) -> Bool {
        setLineTexts([id: text], learning: pair.map { [id: $0] } ?? [:], in: job)
    }

    /// 区間 ids の直しを元に戻す (行を直す画面の「聞き取った文に戻す」)。結果への代入は 1 回だけ。戻したら true。
    /// 学習した直しの台帳に覚えさせていた組は、取り消す (useLedger が切の時は、台帳に触らない)
    @discardableResult
    func revertLineEdits(_ ids: [UUID], in job: Job) -> Bool {
        guard job.status == .done, var transcript = job.transcript else { return false }
        var changed = false
        var ledgerChanged = false
        for id in ids {
            let old = transcript.lineEdit(forSegment: id)?.learned
            guard transcript.revertLineEdit(forSegment: id) else { continue }
            changed = true
            if useLedger, apply(LineEdit.ledgerUpdate(old: old, new: nil), segment: id, heard: nil, in: transcript) != nil {
                ledgerChanged = true
            }
        }
        guard changed else { return false }
        job.transcript = transcript
        if ledgerChanged { saveLedger() }
        return true
    }

    /// 1 つの区間の直しを元に戻す (`revertLineEdits` の 1 区間の形)
    @discardableResult
    func revertLineEdit(_ id: UUID, in job: Job) -> Bool {
        revertLineEdits([id], in: job)
    }

    /// 台帳に、取り消す組と覚える組を当てる (監査の一覧で決めた時と同じ形: 言語はその行の言語、例は聞き取った文)。
    /// 台帳を変えたら、その変更を返す (保存は呼ぶ側)
    private func apply(_ update: LineEdit.LedgerUpdate, segment id: UUID, heard: String?,
                       in transcript: Transcript, segmentByID: [UUID: TranscriptSegment]? = nil) -> LedgerChange? {
        guard !update.isEmpty else { return nil }
        let segment = segmentByID.map { $0[id] } ?? transcript.segments.first { $0.id == id }
        let language = segment.flatMap { transcript.language(of: $0) }
        if let old = update.retract {
            ledger.retract(wrong: old.wrong, right: old.right)
        }
        if let new = update.record {
            ledger.record(wrong: new.wrong, right: new.right, language: language, example: heard, accepted: true)
        }
        return LedgerChange(update: update, language: language)
    }

    /// 台帳に当てた変更を、逆に当てる (すべて置き換えるを元に戻す時)。覚えさせた組は取り消し、取り消した組は覚え直す。
    /// 台帳を変えたら true (保存は呼ぶ側)
    func reverse(_ changes: [LedgerChange]) -> Bool {
        for change in changes.reversed() {
            if let recorded = change.update.record {
                ledger.retract(wrong: recorded.wrong, right: recorded.right)
            }
            if let retracted = change.update.retract {
                ledger.record(wrong: retracted.wrong, right: retracted.right, language: change.language, example: nil,
                              accepted: true)
            }
        }
        return !changes.isEmpty
    }
}
