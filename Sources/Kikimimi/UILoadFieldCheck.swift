// 保存の確認 (LIBRARY CHECK) の段 7: 行を直す画面・訳を直す画面の、本物の入力欄に、人が打つ・貼るのと同じ道
// (欄の field editor の insertText) で文を入れ、本物の「保存」のボタンを機械に押させる (SelfTestUI.swift)。
// 終わりに、結果・訳の記憶・台帳を、始める前と同じに戻す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 入れる長い文の字の数 (区間の文の上限 `SegmentTextLimit.maxLength` = 1 万字より多い)
    static let overLongLength = 12_000

    /// 上限より長い文 (語と空白の繰り返し。英語の行なので、英語の語にする)
    static func overLongText() -> String {
        let word = "kikimimi "
        let text = String(repeating: word, count: overLongLength / word.count + 1)
        return String(text.prefix(overLongLength))
    }

    func fieldInputSteps(job: Job, step: (String, Bool, String) -> Void) async {
        guard let window = MainWindow.all().first(where: { $0.isVisible }) else {
            step("type into the line edit field", false, "no visible main window")
            return
        }
        Self.live("library check: typing into the edit sheets")
        guard let before = job.transcript,
              let original = before.segments.first(where: { s in
                  s.translation != nil && (s.translationCovers ?? []).isEmpty && !before.coveredIDs.contains(s.id)
                      && before.audit?.change(forSegment: s.id) == nil && before.translationNote(for: s.id) == nil
              }) else {
            step("type into the line edit field", false, "no translated row without an audit change or a note")
            return
        }
        let id = original.id
        let ledgerBefore = model.ledger
        let memoryBefore = model.translationMemory
        // 結果を、始める前と同じに戻す (直しを戻し、訳を置き直す)
        func putBack() {
            if job.transcript?.lineEdit(forSegment: id) != nil { model.revertLineEdit(id, in: job) }
            job.transcript = before
        }

        // 1. 改行とタブを含む文を入れて、「保存」を押す → 保存された文は、空白 1 つずつ
        let mixed = "first line\nsecond\tthird"
        let typed = await typeIntoSheet(open: { model.requestLineEdit([id], in: job) },
                                        isOpen: { model.lineEdit != nil },
                                        close: { model.lineEdit = nil },
                                        label: L("Edit this line"), text: mixed, window: window)
        let saved1 = job.transcript?.segments.first { $0.id == id }?.text
        step("typed newline and tab become single spaces when saved",
             typed.problem == nil && saved1 == "first line second third",
             typed.problem ?? "field \(Self.show(typed.field)), pressed Save \(typed.pressed), saved \(Self.show(saved1))"
                + " (expected \"first line second third\")")
        putBack()

        // 2. 1 万 2 千字を入れる → 欄の文も、保存した文も、1 万字を超えない
        let long = Self.overLongText()
        let typedLong = await typeIntoSheet(open: { model.requestLineEdit([id], in: job) },
                                            isOpen: { model.lineEdit != nil },
                                            close: { model.lineEdit = nil },
                                            label: L("Edit this line"), text: long, window: window)
        let saved2 = job.transcript?.segments.first { $0.id == id }?.text ?? ""
        let fieldCount2 = typedLong.field?.count ?? -1
        step("a \(Self.overLongLength)-character paste into the line edit field stays within \(SegmentTextLimit.maxLength)",
             typedLong.problem == nil && fieldCount2 >= 0 && fieldCount2 <= SegmentTextLimit.maxLength
                && saved2.count <= SegmentTextLimit.maxLength,
             typedLong.problem ?? "field \(fieldCount2) characters, pressed Save \(typedLong.pressed),"
                + " saved \(saved2.count) characters (limit \(SegmentTextLimit.maxLength))")
        putBack()
        // 2b. 長い文を貼った後に、短い文を入れる → 断った 1 行は消え、短い文が保存される
        let shortLine = "a short line"
        let typedAgain = await typeIntoSheet(open: { model.requestLineEdit([id], in: job) },
                                             isOpen: { model.lineEdit != nil },
                                             close: { model.lineEdit = nil },
                                             label: L("Edit this line"), text: long, then: shortLine, window: window)
        let saved2b = job.transcript?.segments.first { $0.id == id }?.text
        step("the next accepted input after a refusal clears the refusal note",
             typedAgain.problem == nil && typedAgain.noticeShown && typedAgain.noticeAfterThen == false && saved2b == shortLine,
             typedAgain.problem ?? "after the paste \(typedAgain.noticeShown), after the short text"
                + " \(String(describing: typedAgain.noticeAfterThen)), saved \(Self.show(saved2b))")
        putBack()
        // シートを閉じた後も、閉じたシートの中身 (と 1 行) は、次にシートを出すまで残る事が在る (2026-12-02 に、閉じて 2 秒
        // 待っても数が 1 のままだった)。画面には出ていないので、「次に開いた時に出ていない」で見る
        step("the line edit sheet shows the refusal note under the field after the over-long paste (not after an ordinary edit),"
                + " and the note is not there when the sheet is opened again",
             typedLong.problem == nil && typedLong.noticeShown && !typed.noticeShown && typedAgain.noticesAtOpen == 0,
             "after the paste \(typedLong.noticeShown), after the ordinary edit \(typed.noticeShown),"
                + " notes when opened again \(typedAgain.noticesAtOpen)")

        // 3. 訳を直す画面でも、1 万 2 千字を入れる → 欄も、保存した訳も、1 万字を超えない
        let typedTranslation = await typeIntoSheet(open: { model.requestTranslationEdit(id, in: job) },
                                                   isOpen: { model.translationEdit != nil },
                                                   close: { model.translationEdit = nil },
                                                   label: L("Your translation"), text: long, window: window)
        let saved3 = job.transcript?.segments.first { $0.id == id }?.translation ?? ""
        let fieldCount3 = typedTranslation.field?.count ?? -1
        step("a \(Self.overLongLength)-character paste into the translation field stays within \(SegmentTextLimit.maxLength)",
             typedTranslation.problem == nil && fieldCount3 >= 0 && fieldCount3 <= SegmentTextLimit.maxLength
                && saved3.count <= SegmentTextLimit.maxLength,
             typedTranslation.problem ?? "field \(fieldCount3) characters, pressed Save \(typedTranslation.pressed),"
                + " saved \(saved3.count) characters (limit \(SegmentTextLimit.maxLength))")
        putBack()
        model.translationMemory = memoryBefore
        step("the translation edit sheet shows the refusal note under the field after the over-long paste,"
                + " and no note is there when the sheet opens",
             typedTranslation.problem == nil && typedTranslation.noticeShown && typedTranslation.noticesAtOpen == 0,
             "after the paste \(typedTranslation.noticeShown), notes when the sheet opened \(typedTranslation.noticesAtOpen)")

        step("the job, the translation memory and the ledger are the same as before the typing steps",
             job.transcript == before && model.translationMemory == memoryBefore && model.ledger == ledgerBefore,
             "job same \(job.transcript == before), memory same \(model.translationMemory == memoryBefore),"
                + " ledger same \(model.ledger == ledgerBefore)")
    }

    /// 入れた結果: 欄に残った文 (入れた後に、欄の field editor が持っていた文)・「保存」を押せたか・出来なかった訳
    struct TypedField {
        var field: String?
        var pressed = false
        var problem: String?
        /// 文を入れた後に、欄の下の「断った」1 行が出ていたか (UILoadHooks.fieldRefusalNotices で見る)
        var noticeShown = false
        /// then の文を入れた後に、その 1 行が出ていたか (then が無ければ nil)
        var noticeAfterThen: Bool?
        /// シートを開いて、文を入れる前に出ていた 1 行の数 (0 のはず。前に閉じたシートの 1 行を持ち込まない)
        var noticesAtOpen = 0
    }

    /// シートを開き、名前が label の欄 (無ければ初めの欄) に入力の的を移し、文を全部入れ替え、「保存」(既定のボタン) を押す。
    /// 押せない (変わっていないので押せない、など) 時は、閉じる。どちらでも、閉じきるまで待つ。
    /// then が在れば、text を入れた後に、もう 1 度、文を全部 then に入れ替えてから「保存」を押す
    private func typeIntoSheet(open: () -> Void, isOpen: () -> Bool, close: () -> Void,
                               label: String, text: String, then: String? = nil, window: NSWindow) async -> TypedField {
        var result = TypedField()
        open()
        await settle()
        let shown = await SelfTestUI.wait(seconds: 3) { window.attachedSheet != nil && isOpen() }
        guard shown, let sheet = window.attachedSheet else {
            close()
            result.problem = "the sheet is not shown"
            return result
        }
        guard let field = SelfTestUI.field(labeled: label, in: sheet) else {
            close()
            await settle()
            result.problem = "no editable field on the sheet"
            return result
        }
        // 入れる前から出ている 1 行の数 (0 のはず)。出たかは、これより増えたかで見る
        let noticesBefore = UILoadHooks.fieldRefusalNotices
        result.noticesAtOpen = noticesBefore
        guard SelfTestUI.focus(field), SelfTestUI.replaceFocusedText(with: text, in: sheet) else {
            close()
            await settle()
            result.problem = "could not focus the field or insert the text (first responder \(String(describing: sheet.firstResponder.map { type(of: $0) })))"
            return result
        }
        await settle()
        result.noticeShown = UILoadHooks.fieldRefusalNotices > noticesBefore
        if let then {
            guard SelfTestUI.replaceFocusedText(with: then, in: sheet) else {
                close()
                await settle()
                result.problem = "could not insert the second text"
                return result
            }
            await settle()
            result.noticeAfterThen = UILoadHooks.fieldRefusalNotices > noticesBefore
        }
        result.field = SelfTestUI.focusedEditor(in: sheet)?.string ?? field.stringValue
        if let save = SelfTestUI.defaultButton(in: sheet), SelfTestUI.press(save) {
            result.pressed = true
        }
        await settle()
        if isOpen() { close() }
        // 閉じきるまで待つ (次のシートを出せるように)
        _ = await SelfTestUI.wait(seconds: 3) { window.attachedSheet == nil }
        await settle()
        return result
    }

    /// 絵 29: 行を直す画面の欄に上限より長い文を入れ、断った 1 行が出たところを撮る。保存せずに閉じる (結果は変わらない)
    func refusedPasteScreenshot(of job: Job, window: NSWindow, into directory: URL) async -> String {
        let name = "29-line-edit-refused"
        guard let before = job.transcript,
              let segment = before.segments.first(where: { s in
                  s.translation != nil && (s.translationCovers ?? []).isEmpty && !before.coveredIDs.contains(s.id)
                      && before.audit?.change(forSegment: s.id) == nil && before.translationNote(for: s.id) == nil
              }) else {
            return "UI LOAD: screenshot failed \(name).png: no translated row without an audit change or a note"
        }
        model.requestLineEdit([segment.id], in: job)
        await settle()
        _ = await SelfTestUI.wait(seconds: 3) { window.attachedSheet != nil && model.lineEdit != nil }
        var line: String
        if let sheet = window.attachedSheet, model.lineEdit != nil,
           let field = SelfTestUI.field(labeled: L("Edit this line"), in: sheet),
           SelfTestUI.focus(field), SelfTestUI.replaceFocusedText(with: Self.overLongText(), in: sheet) {
            await settle()
            await UILoadSelfTest.sleep(0.6)
            await settle()
            if UILoadHooks.fieldRefusalNotices > 0 {
                line = shot(name, in: sheet, to: directory)
            } else {
                line = "UI LOAD: screenshot failed \(name).png: the refusal note is not shown"
            }
        } else {
            line = "UI LOAD: screenshot failed \(name).png: the line edit sheet or its field is not shown"
        }
        model.lineEdit = nil
        await settle()
        _ = await SelfTestUI.wait(seconds: 3) { window.attachedSheet == nil }
        await UILoadSelfTest.sleep(0.6)
        await settle()
        if job.transcript != before {
            line += " (the job was not left as it was)"
        }
        return line
    }

    /// 報告に出す、短くした文 (長い文は、初めの 40 字と字の数)
    static func show(_ text: String?) -> String {
        guard let text else { return "none" }
        let escaped = text.replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\t", with: "\\t")
        return escaped.count > 40 ? "\"\(escaped.prefix(40))…\" (\(text.count) characters)" : "\"\(escaped)\""
    }
}
