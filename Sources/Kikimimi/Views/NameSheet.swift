import AppKit
import KikimimiCore
import SwiftUI

/// 名前を 1 つ入れる画面 (右クリックの「名前を変える…」「新しいフォルダ…」「新しいタグ…」で使い回す)。
/// 題・入力欄 1 つ (名前を変える時は今の名前を入れ、全部を選んでおく)・長さの上限の説明・キャンセルと OK。
/// Return で OK、Esc でキャンセル。空になる名前では OK を押せない。長すぎる名前は、上限で切って入れる
struct NameSheet: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let request: NameRequest
    @State private var text = ""
    @State private var started = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            TextField(L("Name"), text: $text, prompt: Text(L("Name")))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .frame(width: 360)
            // 説明は 1 行 (空の時・長すぎる時だけ。出ない時も高さを取っておき、画面の大きさを変えない)
            Text(caption ?? " ")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 360, alignment: .leading)
            HStack {
                Spacer()
                Button(L("Cancel")) { close() }
                    .keyboardShortcut(.cancelAction)
                Button(L("OK")) { commit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isUsable)
            }
        }
        .padding(20)
        .onAppear {
            guard !started else { return }
            started = true
            if request.kind == .rename { text = job.name }
            if case .speaker(let number) = request.kind { text = job.transcript?.speakerName(number) ?? "" }
            focused = true
            // 名前を変える時は、今の名前の全部を選んでおく (打つと置き換わる)
            if request.kind != .newFolder && request.kind != .newTag {
                DispatchQueue.main.async { NSApp.keyWindow?.firstResponder.flatMap { $0 as? NSText }?.selectAll(nil) }
            }
        }
    }

    private var title: String {
        switch request.kind {
        case .rename: return L("Rename")
        case .newFolder: return L("New Folder")
        case .newTag: return L("New Tag")
        case .speaker: return L("Rename Speaker")
        }
    }

    /// 長さの上限
    private var limit: Int {
        switch request.kind {
        case .rename: return LibraryLabels.maxTitleLength
        case .newFolder: return LibraryLabels.maxFolderLength
        case .newTag: return LibraryLabels.maxTagLength
        case .speaker: return SpeakerMark.maxNameLength
        }
    }

    /// 整えた後の名前 (空なら nil)
    private var normalized: String? {
        switch request.kind {
        case .rename: return LibraryLabels.title(text)
        case .newFolder: return LibraryLabels.folder(text)
        case .newTag: return LibraryLabels.tag(text)
        case .speaker:
            // 空にすると、既定の名前 (「話者 1」など) に戻る
            let name = SpeakerMark.cleanName(text)
            return name.isEmpty ? "" : name
        }
    }

    private var isUsable: Bool { normalized != nil }

    /// 空の時・長すぎる時の説明 (どちらでもなければ nil)
    private var caption: String? {
        if case .speaker = request.kind {
            if SpeakerMark.cleanName(text).isEmpty { return L("Leave it empty to use the default name.") }
            if text.count > limit {
                return LPlural(limit, one: "Up to %d character. The rest will be cut.",
                               other: "Up to %d characters. The rest will be cut.")
            }
            return nil
        }
        guard normalized != nil else { return L("Enter a name.") }
        if LibraryLabels.wouldCut(text, limit: limit, isTag: request.kind == .newTag) {
            return LPlural(limit, one: "Up to %d character. The rest will be cut.",
                           other: "Up to %d characters. The rest will be cut.")
        }
        return nil
    }

    private func commit() {
        guard model.applyName(text, for: request) else { return }
        close()
    }

    private func close() {
        model.nameRequest = nil
    }
}
