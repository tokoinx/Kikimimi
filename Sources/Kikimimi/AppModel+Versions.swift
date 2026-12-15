// 窓「育成」のアプリの側の持ち物: 今のモデルの状態を作る・保存する・戻す・消す・名前を変える、
// 一覧と「今との違い」を画面の文にする所。置き場と判定の決まりは KikimimiCore/Growth に在る。
// 戻す時は、どれもアプリが普段使う道を通す (設定はこのモデルの値 = 設定の窓と同じ。台帳と訳の記憶は、その型の保存。
// 差分は、設定の「モデル」で取り込む・外す時と同じ置き場の関数と、LLM の読み直しの合図)。

import Foundation
import KikimimiCore
import KikimimiWhisper
import Observation

/// 差分 (LoRA) のファイル 1 つ (今の状態に入れる物)
struct TrainingAdapterFile: Sendable, Equatable {
    let kind: AdapterKind
    let modelKey: String
    let url: URL
}

/// 窓「育成」の持ち物 (版の一覧・テストの結果の一覧・窓の中の知らせ・作業中の印)。
/// AppModel が 1 つ持つ (`AppModel.training`)
@MainActor
@Observable
final class TrainingStore {
    /// 置き場の親 (台帳 learned-corrections.json と同じフォルダ)。nil = 保存しない
    /// (確認用の起動。確認は `use(root:)` で一時のフォルダにする。本物の置き場には書かない)
    @ObservationIgnored private(set) var root: URL?
    /// 版の一覧 (新しい順)
    var versions: [ModelVersionInfo] = []
    /// テストの結果の一覧 (新しい順)
    var results: [ExamResultSummary] = []
    /// 窓の中に出す知らせ (保存・戻すの結果。閉じると nil)
    var notice: String?
    /// 版を保存している
    var isSaving = false
    /// 版に戻している
    var isRestoring = false
    /// 窓で開いている項目
    var section: TrainingSection = .overview
    /// 窓に出している紙 (保存・戻す確かめ・名前。nil = 出していない)
    var sheet: TrainingSheet?
    /// 版を保存・戻す・消す・名前を変えるたびに増える (画面が「今との違い」を作り直す合図)
    var revision = 0
    /// 差分の SHA-256 を数え終えるたびに増える (画面が今の状態を作り直す合図)
    var digestRevision = 0
    /// 差分の SHA-256 の覚え (道 → 大きさ・日付・SHA-256)。同じファイルを 2 度数えない
    @ObservationIgnored var digests: [String: CachedDigest] = [:]
    /// 数えている途中の道
    @ObservationIgnored var pendingDigests: Set<String> = []
    /// 確認用: 差分のファイルの代わり (nil なら、ふつうの起動は置き場を見て、確認用の起動は差分なしにする)
    @ObservationIgnored var adapterFilesOverride: [TrainingAdapterFile]?
    /// 確認用: 戻す時の差分の手順を、本物の置き場に書かずに覚えた物
    @ObservationIgnored var selfTestAdapterSteps: [TrainingRestoreStep] = []

    struct CachedDigest {
        let size: Int64
        let modified: Date
        let sha256: String
    }

    /// 版の置き場の名前 (台帳と同じ親の下)
    static let versionsFolder = "ModelVersions"
    /// テストの結果の置き場の名前
    static let resultsFolder = "ExamResults"

    var versionStore: ModelVersionStore? {
        root.map { ModelVersionStore(directory: $0.appendingPathComponent(Self.versionsFolder, isDirectory: true)) }
    }

    var resultStore: ExamResultStore? {
        root.map { ExamResultStore(directory: $0.appendingPathComponent(Self.resultsFolder, isDirectory: true)) }
    }

    /// 戻す前の案を作っている (戻すボタンを押してから、確かめの紙が出るまで。重ねて作らない)
    var isPreparingRestore = false
    /// テストを走らせている (テストの間は戻せない・戻す間はテストを始めない)
    var isTesting = false
    /// 選んでいる問題集
    var examChoice: TrainingExamChoice = .short
    /// テストの進み (走らせている間だけ)
    var examProgress: TrainingExamProgress?
    /// テストを止める印 (走らせている間だけ)
    @ObservationIgnored var examCancel: CancelFlag?
    /// テストの最中に、文字起こし・録音が始まって止めた理由
    @ObservationIgnored var examInterrupted: String?
    /// 項目「テスト」の知らせ (始められなかった・止めた・保存できなかった。閉じると nil)
    var examNotice: String?
    /// 項目「テスト」で出している結果 (nil = 始める前の形)
    var shownResultID: String?
    /// 比べる相手に選び直した結果 (nil = 同じ問題集の、いちばん新しい前の結果)
    var compareResultID: String?
    /// 「あなたの問題集」(作った物。nil = まだ作っていない)
    var ownExam: TrainingOwnExam?
    /// この起動で走らせた結果の、結果の無い役目と、その訳 (結果の id → 役目の名前 → 文)
    var missingRoles: [String: [String: String]] = [:]
    /// 一覧の行の判定 (結果の id → 役目ごとの判定。前の結果が無い時は空)。結果を消した時は、全部捨てて作り直す
    var verdicts: [String: [TrainingRoleVerdict]] = [:]
    /// LLM のファイルの大きさ (パス → バイト。見積もりに使う。画面が描く時にディスクを読まないため、ここに覚える)
    var llmFileBytes: [String: Int64] = [:]
    /// 見積もりに使う、実測の秒/行 (LLM の名前 + 役目 → 秒) と、その結果の日付
    @ObservationIgnored var measuredSecondsPerLine: [String: Double] = [:]
    @ObservationIgnored var measuredDates: [String: Date] = [:]

    /// 保存か戻すの途中
    var isWorking: Bool { isSaving || isRestoring }

    /// 置き場の親を決めて、一覧を読む (nil なら保存しない)
    func use(root: URL?) {
        self.root = root
        reload()
    }

    /// 一覧を置き場から読み直す。読めない index をよけた時は、窓に 1 行知らせる
    func reload() {
        guard let versionStore, let resultStore else {
            versions = []
            results = []
            return
        }
        let listing = versionStore.list()
        versions = listing.versions
        if let aside = listing.setAside {
            notice = L("Could not read the list of saved states, so it was made again. The original file is kept as “%@”.",
                       aside.lastPathComponent)
        }
        let resultListing = resultStore.list()
        results = resultListing.results
        if let aside = resultListing.setAside {
            notice = L("Could not read the list of test results, so it was made again. The original file is kept as “%@”.",
                       aside.lastPathComponent)
        }
    }
}

/// 戻す前に、確かめの紙に出す案
struct TrainingRestoreProposal: Identifiable {
    var id: String { info.id }
    let info: ModelVersionInfo
    let target: ModelState
    let plan: RestorePlan
    /// LLM が違い、どちらかに差分が在る (差分は比べず、戻す時も今のまま。`TrainingAdapterRule.notCompared`)
    let adaptersNotCompared: Bool
}

extension AppModel {
    // MARK: 今の状態

    /// 状態に入る設定の、今の値 (状態に入らない設定は nil)。
    /// 設定を足したら、ここで決める (決め忘れは、コンパイルが止める。default を書かない)
    func modelStateValue(_ key: SettingKey) -> SettingValue? {
        switch key {
        case .modelID: return .string(modelID)
        case .preferAccuracy: return .bool(preferAccuracy)
        case .useVAD: return .bool(useVAD)
        case .autoVADOff: return .bool(autoVADOff)
        case .filterHallucinations: return .bool(filterHallucinations)
        case .autoMixedLanguage: return .bool(autoMixedLanguage)
        case .initialPrompt: return .string(initialPrompt)
        case .useLedger: return .bool(useLedger)
        case .llmModelID: return .string(llmModelID)
        case .chatLLMModelID: return .string(chatLLMModelID)
        case .chatInstructions: return .string(chatInstructions)
        case .auditInstructions: return .string(auditInstructions)
        case .auditContextCheck: return .bool(auditContextCheck)
        case .translationInstructions: return .string(translationInstructions)
        case .reuseTranslationMemory: return .bool(reuseTranslationMemory)
        case .useAdapter: return .bool(useAdapter)
        case .hideFillers, .uiLanguage, .languageCode, .translationLanguage, .autoAudit, .autoTranslate, .livePreview,
             .showBilingual, .showNotes, .showOutline, .notesWidth, .practice, .practiceDictation, .chatAutoApply:
            return nil
        }
    }

    /// 状態に入る設定 1 つを、設定の窓と同じ道 (このモデルの値を変える。didSet が保存し、後始末も同じに働く) で当てる。
    /// 当てたら true。状態に入らない設定 (chatAutoApply など) と、種類の違う値は、決して当てない
    @discardableResult
    func applyModelStateValue(_ key: SettingKey, _ value: SettingValue) -> Bool {
        func bool(_ path: ReferenceWritableKeyPath<AppModel, Bool>) -> Bool {
            guard case .bool(let v) = value else { return false }
            if self[keyPath: path] != v { self[keyPath: path] = v }
            return true
        }
        func string(_ path: ReferenceWritableKeyPath<AppModel, String>) -> Bool {
            guard case .string(let v) = value else { return false }
            if self[keyPath: path] != v { self[keyPath: path] = v }
            return true
        }
        switch key {
        case .modelID: return string(\.modelID)
        case .preferAccuracy: return bool(\.preferAccuracy)
        case .useVAD: return bool(\.useVAD)
        case .autoVADOff: return bool(\.autoVADOff)
        case .filterHallucinations: return bool(\.filterHallucinations)
        case .autoMixedLanguage: return bool(\.autoMixedLanguage)
        case .initialPrompt: return string(\.initialPrompt)
        case .useLedger: return bool(\.useLedger)
        case .llmModelID: return string(\.llmModelID)
        case .chatLLMModelID: return string(\.chatLLMModelID)
        case .chatInstructions: return string(\.chatInstructions)
        case .auditInstructions: return string(\.auditInstructions)
        case .auditContextCheck: return bool(\.auditContextCheck)
        case .translationInstructions: return string(\.translationInstructions)
        case .reuseTranslationMemory: return bool(\.reuseTranslationMemory)
        case .useAdapter: return bool(\.useAdapter)
        case .hideFillers, .uiLanguage, .languageCode, .translationLanguage, .autoAudit, .autoTranslate, .livePreview,
             .showBilingual, .showNotes, .showOutline, .notesWidth, .practice, .practiceDictation, .chatAutoApply:
            return false
        }
    }

    /// 今の差分のファイル (選んでいる LLM の、監査用・翻訳用で入っている物)。確認用の起動では、本物の置き場を見ない
    func trainingAdapterFiles() -> [TrainingAdapterFile] {
        if let files = training.adapterFilesOverride { return files }
        if LaunchMode.current.isSelfTest { return [] }
        let key = adapterKey
        return AdapterKind.allCases.compactMap { kind in
            llmStore.hasAdapter(forModelKey: key, kind: kind)
                ? TrainingAdapterFile(kind: kind, modelKey: key, url: llmStore.adapterURL(forModelKey: key, kind: kind)) : nil
        }
    }

    /// ファイルの大きさと日付 (無ければ nil)
    nonisolated static func fileStamp(_ url: URL) -> (size: Int64, modified: Date)? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let modified = (attributes[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
        return (size, modified)
    }

    /// 覚えた SHA-256 (大きさと日付が同じ時だけ)
    private func cachedReference(_ file: TrainingAdapterFile) -> AdapterReference? {
        guard let stamp = Self.fileStamp(file.url), let cached = training.digests[file.url.path],
              cached.size == stamp.size, cached.modified == stamp.modified else { return nil }
        return AdapterReference(kind: file.kind, modelKey: file.modelKey, fileName: file.url.lastPathComponent,
                                size: stamp.size, sha256: cached.sha256)
    }

    /// 差分の SHA-256 を、裏で数えて覚える (画面を固めない)。数え終えたら digestRevision を増やす
    private func digest(_ file: TrainingAdapterFile) async -> AdapterReference? {
        if let ready = cachedReference(file) { return ready }
        guard let stamp = Self.fileStamp(file.url) else { return nil }
        let url = file.url
        training.pendingDigests.insert(url.path)
        defer { training.pendingDigests.remove(url.path) }
        guard let sha = try? await Task.detached(priority: .utility, operation: { try ModelDigest.sha256(fileAt: url) }).value else {
            return nil
        }
        training.digests[url.path] = TrainingStore.CachedDigest(size: stamp.size, modified: stamp.modified, sha256: sha)
        training.digestRevision += 1
        return AdapterReference(kind: file.kind, modelKey: file.modelKey, fileName: url.lastPathComponent, size: stamp.size,
                                sha256: sha)
    }

    /// 土台のモデルの名前と大きさ (戻さない。指紋と表示にだけ使う)
    func trainingBaseModels() -> BaseModels {
        func reference(_ selection: LLMSelection) -> ModelFileReference? {
            guard isInstalled(selection) else { return nil }
            return ModelFileReference(fileName: selection.url.lastPathComponent, size: Self.fileStamp(selection.url)?.size ?? 0)
        }
        var chat: ModelFileReference?
        if !chatLLMModelID.isEmpty {
            let selection = llmSelection(id: chatLLMModelID)
            chat = reference(selection) ?? ModelFileReference(fileName: selection.url.lastPathComponent, size: 0)
        }
        return BaseModels(llm: reference(currentLLM), chatLLM: chat, whisperModelID: modelID)
    }

    private func makeModelState(adapters: [AdapterReference]) -> ModelState {
        var settings: [SettingKey: SettingValue] = [:]
        for key in SettingKey.modelStateKeys {
            if let value = modelStateValue(key) { settings[key] = value }
        }
        return ModelState(settings: settings, ledger: ledger, memory: translationMemory, adapters: adapters,
                          base: trainingBaseModels())
    }

    /// 今の状態。差分の SHA-256 がまだ無ければ、裏で数え終えるまで待つ
    func currentModelState() async -> ModelState {
        var references: [AdapterReference] = []
        for file in trainingAdapterFiles() {
            if let reference = await digest(file) { references.append(reference) }
        }
        return makeModelState(adapters: references)
    }

    /// 今の状態 (画面から呼ぶ。待たない)。差分の SHA-256 がまだ無ければ、裏で数え始めて nil を返す
    /// (数え終えると digestRevision が増え、画面が作り直される)
    func readyModelState() -> ModelState? {
        _ = training.digestRevision
        var references: [AdapterReference] = []
        var missing: [TrainingAdapterFile] = []
        for file in trainingAdapterFiles() {
            if let reference = cachedReference(file) {
                references.append(reference)
            } else if Self.fileStamp(file.url) != nil {
                missing.append(file)
            }
        }
        guard missing.isEmpty else {
            for file in missing where !training.pendingDigests.contains(file.url.path) {
                // body の中から呼ばれるので、数え始めるのは、少し後 (body の外) にする
                Task { @MainActor [weak self] in _ = await self?.digest(file) }
            }
            return nil
        }
        return makeModelState(adapters: references)
    }

    /// 差分の SHA-256 → 今のファイルの道 (保存の時に、履歴の置き場へ写す元)
    func adapterFileMap(for state: ModelState) -> [String: URL] {
        var map: [String: URL] = [:]
        for file in trainingAdapterFiles() {
            if let reference = cachedReference(file), state.adapters.contains(reference) { map[reference.sha256] = file.url }
        }
        return map
    }

    // MARK: 保存・戻す・消す・名前

    /// 戻せない理由のうち、ほかの仕事 (録音・文字起こし・監査・翻訳・モデルの取得・テスト)。無ければ nil。
    /// 戻す途中にも見直す (保存の間・差分を写す間に、ほかの仕事が始まったら、そこで止める)
    var trainingOtherWorkReason: String? {
        if isRecording || isStartingRecording { return L("You cannot go back while recording.") }
        if jobs.contains(where: { $0.isActive }) { return L("You cannot go back during transcription.") }
        if jobs.contains(where: { $0.isPostActive }) { return L("You cannot go back during audit or translation.") }
        if !downloads.isEmpty || !llmDownloads.isEmpty || importingLLM || importingAdapter || diarizerDownload != nil {
            return L("You cannot go back while a model is being downloaded or added.")
        }
        if training.isTesting { return L("You cannot go back during a test.") }
        return nil
    }

    /// 戻せない理由 (ほかの仕事、または、この窓の保存・戻すの途中)。戻せる時は nil
    var trainingBlockedReason: String? {
        if let reason = trainingOtherWorkReason { return reason }
        if training.isWorking { return L("Wait until saving or going back finishes.") }
        return nil
    }

    /// 今の状態を、手で保存する (札は 80 字まで)。保存したら true
    @discardableResult
    func saveTrainingVersion(label: String) async -> Bool {
        guard !training.isWorking, let store = training.versionStore else { return false }
        training.isSaving = true
        defer { training.isSaving = false }
        let state = await currentModelState()
        let files = adapterFileMap(for: state)
        let cleaned = ModelVersionInfo.cleanedLabel(label)
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try store.save(state, label: cleaned, origin: .manual, adapterFiles: files)
            }.value
            training.reload()
            if let aside = result.setAside {
                training.notice = L("Could not read the list of saved states, so it was made again. The original file is kept as “%@”.",
                                    aside.lastPathComponent)
            }
        } catch {
            training.notice = L("Could not save the state: %@", error.localizedDescription)
            return false
        }
        training.revision += 1
        return true
    }

    /// 戻す前の案を作る (何が変わるか・当てられない物)。作れない時は、窓に知らせて nil
    func prepareTrainingRestore(_ info: ModelVersionInfo) async -> TrainingRestoreProposal? {
        if let reason = trainingBlockedReason {
            training.notice = reason
            return nil
        }
        // 重ねて作らない (ボタンを続けて押した時)
        guard !training.isPreparingRestore, let store = training.versionStore else { return nil }
        training.isPreparingRestore = true
        defer { training.isPreparingRestore = false }
        let target: ModelState
        do {
            // 読むのは裏で (版の state.json は大きい事が在る。画面を固めない)
            let id = info.id
            target = try await Task.detached(priority: .userInitiated) { try store.load(id) }.value
        } catch {
            training.notice = L("Could not read this state: %@", error.localizedDescription)
            return nil
        }
        let current = await currentModelState()
        let plan = store.restorePlan(current: current, target: target, installedLLMs: Set(installedLLMValues),
                                     installedWhisperModels: installedModelIDs)
        return TrainingRestoreProposal(info: info, target: target, plan: plan,
                                       adaptersNotCompared: TrainingAdapterRule.notCompared(current, target))
    }

    /// 戻す時の誤り
    private enum TrainingRestoreError: LocalizedError {
        case adapterMissing(String)
        /// 戻す途中で、ほかの仕事が始まった (理由の文)
        case interrupted(String)

        var errorDescription: String? {
            switch self {
            case .adapterMissing(let name): return L("The adapter “%@” is not in the history.", name)
            case .interrupted(let reason): return reason
            }
        }
    }

    /// 差分の LLM の鍵から、その LLM のファイルの道 (取り込みの検査に使う)
    private func modelURL(forAdapterKey key: String) -> URL {
        if let spec = LLMCatalog.spec(id: key) { return llmStore.url(for: spec) }
        if let name = customLLMFiles.first(where: { ($0 as NSString).deletingPathExtension == key }) {
            return llmStore.url(forFile: name)
        }
        return llmStore.url(forFile: key + ".gguf")
    }

    /// 版に戻す。順: 仕事中なら止める → 今の状態を「戻す前」で残す (残せなければ何も変えない) →
    /// 差分 → 台帳と訳の記憶 → 設定。当てられない物は今のままにし、知らせに書く。戻したら true
    @discardableResult
    func restoreTrainingVersion(_ proposal: TrainingRestoreProposal) async -> Bool {
        if let reason = trainingBlockedReason {
            training.notice = reason
            return false
        }
        guard let store = training.versionStore else { return false }
        training.isRestoring = true
        defer {
            training.isRestoring = false
            training.reload()
            training.revision += 1
        }
        // 今の状態を残す (残せなければ、何も変えずに止める)
        let current = await currentModelState()
        let files = adapterFileMap(for: current)
        do {
            try await Task.detached(priority: .userInitiated) {
                // 版の情報は使わない (保存できた事だけを見る)
                _ = try store.save(current, origin: .beforeRestore, adapterFiles: files)
            }.value
        } catch {
            training.notice = L("Could not save the current state, so nothing was changed: %@", error.localizedDescription)
            return false
        }
        // 保存している間に、ほかの仕事が始まったら、何も変えずに止める
        if let reason = trainingOtherWorkReason {
            training.notice = L("Stopped before changing anything: %@", reason)
            return false
        }
        // 案は、残した今の状態から作り直す (確かめの紙を出している間に、設定が変わったかもしれないため)
        let plan = store.restorePlan(current: current, target: proposal.target, installedLLMs: Set(installedLLMValues),
                                     installedWhisperModels: installedModelIDs)
        let steps = plan.steps(current: current, target: proposal.target)
        var done: [String] = []
        // 差分に 1 度でも触ったか (途中で失敗しても、LLM の読み直しの合図と、有無の読み直しを必ず行う)
        var adapterTouched = false
        let isSelfTest = LaunchMode.current.isSelfTest
        func finishAdapters() {
            guard adapterTouched, !isSelfTest else { return }
            // 設定の「モデル」で差分を取り込む・外す時と同じ: 読み込み済みの差分を捨てさせ、有無を読み直す
            llm.adapterChanged()
            refreshAdapters()
        }
        do {
            // 1. 差分 (大きいファイルなので、写すのは裏で。確認用の起動では、本物の置き場に書かない)。
            // 手順は、LLM が同じ時だけ在る (RestorePlan.steps)
            let adapterSteps = steps.filter {
                if case .installAdapter = $0 { return true }
                if case .removeAdapter = $0 { return true }
                return false
            }
            if !adapterSteps.isEmpty {
                // 途中で失敗しても、変わったかもしれない物として「変えた物」に数える
                adapterTouched = true
                done.append(L("Adapters (LoRA)"))
                if isSelfTest {
                    training.selfTestAdapterSteps += adapterSteps
                } else {
                    let llmStore = llmStore
                    for step in adapterSteps {
                        switch step {
                        case .installAdapter(let reference):
                            guard let blob = store.adapterURL(sha256: reference.sha256) else {
                                throw TrainingRestoreError.adapterMissing(reference.fileName)
                            }
                            let baseURL = modelURL(forAdapterKey: reference.modelKey)
                            try await Task.detached(priority: .userInitiated) {
                                try llmStore.importAdapter(from: blob, forModelKey: reference.modelKey, kind: reference.kind,
                                                           modelURL: baseURL)
                            }.value
                        case .removeAdapter(let kind, let modelKey):
                            try llmStore.deleteAdapter(forModelKey: modelKey, kind: kind)
                        default:
                            break
                        }
                    }
                }
                finishAdapters()
                adapterTouched = false
                // 差分を写している間に、ほかの仕事が始まったら、台帳・設定の前で止める
                if let reason = trainingOtherWorkReason { throw TrainingRestoreError.interrupted(reason) }
            }
            // 2. 台帳と訳の記憶 (先にファイルを書き、書けてから、アプリが持っている物を入れ替える)
            if steps.contains(.ledger) {
                let newLedger = proposal.target.ledger
                if let url = ledgerFileURL { try newLedger.save(to: url) }
                ledger = newLedger
                done.append(L("Learned corrections"))
            }
            if steps.contains(.memory) {
                let newMemory = proposal.target.memory
                if let url = translationMemoryURL { try newMemory.save(to: url) }
                translationMemory = newMemory
                done.append(L("Remembered translations"))
            }
            // 3. 設定 (設定の窓と同じ道)
            var settingsChanged = false
            for step in steps {
                if case .setting(let key, let value) = step, applyModelStateValue(key, value) { settingsChanged = true }
            }
            if settingsChanged { done.append(L("Settings")) }
        } catch {
            finishAdapters()
            training.notice = L("Could not go back all the way: %1$@. Already changed: %2$@. The state before going back is kept in “History”.",
                                error.localizedDescription, done.isEmpty ? L("Nothing") : done.joined(separator: ", "))
            refreshLLMInstalled()
            return false
        }
        refreshLLMInstalled()
        // 戻した後の状態を作り直し、戻す先と比べる (まだ違う所が在れば、知らせに書く)
        let after = await currentModelState()
        let remaining = ModelState.diff(from: after, to: proposal.target)
        let title = trainingTitle(of: proposal.info)
        var lines: [String]
        if remaining.isEmpty {
            lines = [L("Went back to “%@”.", title)]
        } else {
            let notCompared = TrainingAdapterRule.notCompared(after, proposal.target)
            lines = [L("Went back to “%@”, but some parts are still different:", title)]
            lines += trainingDiffLines(remaining, adaptersNotCompared: notCompared).prefix(5)
            // 差分が残り、LLM が今は戻す先と同じ (= 前は LLM が違ったので差分を比べなかった) 時は、もう 1 度で戻る
            if !remaining.adapters.isEmpty && TrainingAdapterRule.sameLLM(after, proposal.target) {
                lines.append(L("Press “Go back to this state…” once more to also bring back the adapters (LoRA)."))
            }
        }
        lines += plan.blocked.map(trainingBlockedText)
        training.notice = lines.joined(separator: "\n")
        return true
    }

    /// 版を消す。消したら true
    @discardableResult
    func deleteTrainingVersion(_ id: String) -> Bool {
        guard !training.isWorking, let store = training.versionStore else { return false }
        do {
            try store.delete(id)
        } catch {
            training.notice = L("Could not delete: %@", error.localizedDescription)
            return false
        }
        training.reload()
        training.revision += 1
        return true
    }

    /// 版の札を変える (80 字まで)。変えたら true
    @discardableResult
    func renameTrainingVersion(_ id: String, label: String) -> Bool {
        guard !training.isWorking, let store = training.versionStore else { return false }
        do {
            try store.rename(id, label: label)
        } catch {
            training.notice = L("Could not rename: %@", error.localizedDescription)
            return false
        }
        training.reload()
        training.revision += 1
        return true
    }

    // MARK: 画面の文

    /// 版の呼び名 (札。無ければ出どころの名前)
    func trainingTitle(of info: ModelVersionInfo) -> String {
        info.label.isEmpty ? TrainingText.originName(info.origin) : info.label
    }

    /// 設定の名前 (設定の窓と同じ鍵。メモリは「メモリ (役目)」)
    func trainingSettingName(_ raw: String) -> String {
        guard let key = SettingKey(rawValue: raw) else { return raw }
        switch key {
        case .chatInstructions: return L("Memory (%@)", MemoryRole.chat.title)
        case .translationInstructions: return L("Memory (%@)", MemoryRole.translation.title)
        case .auditInstructions: return L("Memory (%@)", MemoryRole.audit.title)
        default: return key.chatPresentation.map { L10n.lookup($0.labelKey) } ?? raw
        }
    }

    /// 設定の値の文 (入・切、モデルの名前、文は頭の 40 字と字数)
    func trainingValueText(_ raw: String, _ value: SettingValue?) -> String {
        guard let value else { return "-" }
        let key = SettingKey(rawValue: raw)
        switch value {
        case .bool(let on):
            return on ? L("On") : L("Off")
        case .double(let number):
            return String(number)
        case .string(let text):
            switch key {
            case .llmModelID?:
                return llmName(id: text)
            case .chatLLMModelID?:
                return text.isEmpty ? L("Same as audit & translation") : llmName(id: text)
            case .modelID?:
                return ModelCatalog.spec(id: text)?.productName ?? text
            case .chatInstructions?, .translationInstructions?, .auditInstructions?, .initialPrompt?:
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return L("Empty") }
                return L("“%1$@” (%2$@)", TrainingText.head(text),
                         LPlural(text.count, one: "%d character", other: "%d characters"))
            default:
                return text
            }
        }
    }

    /// 当てられない物の 1 行
    func trainingBlockedText(_ blocked: RestorePlan.Blocked) -> String {
        switch blocked {
        case .modelNotInstalled(let key, let value):
            if key == SettingKey.modelID.rawValue {
                let name = ModelCatalog.spec(id: value)?.productName ?? value
                return L("The transcription model “%@” is not on this Mac, so it stays as it is.", name)
            }
            return L("The LLM “%@” is not on this Mac, so the LLM stays as it is.", llmName(id: value))
        case .adapterMissing(let reference):
            return L("The adapter “%@” is not in the history, so the adapter stays as it is.", reference.fileName)
        }
    }

    /// 差分の種類の名前
    func trainingAdapterKindName(_ kind: AdapterKind) -> String {
        kind == .audit ? L("Audit adapter") : L("Translation adapter")
    }

    /// 「今との違い」の行 (diff は 今 → この版。前の値 → 後の値の形)。
    /// `adaptersNotCompared` の時 (LLM が違い、どちらかに差分が在る) は、差分の行の代わりに、比べない事を 1 行で言う
    func trainingDiffLines(_ diff: ModelStateDiff, adaptersNotCompared: Bool) -> [String] {
        var lines: [String] = []
        for change in diff.settings {
            lines.append(L("%1$@: %2$@ → %3$@", trainingSettingName(change.key),
                           trainingValueText(change.key, change.before), trainingValueText(change.key, change.after)))
        }
        if diff.ledgerAdded + diff.ledgerRemoved + diff.ledgerChanged > 0 {
            lines.append(L("Learned corrections: %1$d to add, %2$d to remove, %3$d to change",
                           diff.ledgerAdded, diff.ledgerRemoved, diff.ledgerChanged))
            for sample in diff.ledgerSamples.prefix(3) {
                let kind: String
                switch sample.change {
                case .added: kind = L("to add")
                case .removed: kind = L("to remove")
                case .changed: kind = L("to change")
                }
                lines.append(L("Example (%1$@): %2$@ → %3$@", kind, sample.wrong, sample.right))
            }
        }
        if diff.memorySentencesAdded + diff.memorySentencesRemoved + diff.memorySentencesChanged > 0 {
            lines.append(L("Remembered translations: %1$d to add, %2$d to remove, %3$d to change",
                           diff.memorySentencesAdded, diff.memorySentencesRemoved, diff.memorySentencesChanged))
        }
        if diff.memoryTermsAdded + diff.memoryTermsRemoved + diff.memoryTermsChanged > 0 {
            lines.append(L("Terms: %1$d to add, %2$d to remove, %3$d to change",
                           diff.memoryTermsAdded, diff.memoryTermsRemoved, diff.memoryTermsChanged))
        }
        if diff.memoryRulesAdded + diff.memoryRulesRemoved > 0 {
            lines.append(L("Learned rules: %1$d to add, %2$d to remove", diff.memoryRulesAdded, diff.memoryRulesRemoved))
        }
        if diff.gateChanged {
            lines.append(L("Checks that no longer mark lines: different"))
        }
        if adaptersNotCompared {
            lines.append(L("Adapters (LoRA): the LLM is different, so they are not compared. Going back also leaves them as they are."))
        } else {
            for change in diff.adapters {
                lines.append(L("%1$@: %2$@ → %3$@", trainingAdapterKindName(change.kind),
                               change.before?.fileName ?? L("None"), change.after?.fileName ?? L("None")))
            }
        }
        if diff.baseBefore.llm != diff.baseAfter.llm {
            lines.append(L("LLM file (not changed by going back): %1$@ → %2$@",
                           diff.baseBefore.llm?.fileName ?? L("None"), diff.baseAfter.llm?.fileName ?? L("None")))
        }
        // チャットの LLM と文字起こしのモデルも、戻す事では変えない (違いが残る事を、行で出す)
        if diff.baseBefore.chatLLM != diff.baseAfter.chatLLM {
            lines.append(L("Chat LLM file (not changed by going back): %1$@ → %2$@",
                           diff.baseBefore.chatLLM?.fileName ?? L("Same as audit & translation"),
                           diff.baseAfter.chatLLM?.fileName ?? L("Same as audit & translation")))
        }
        if diff.baseBefore.whisperModelID != diff.baseAfter.whisperModelID {
            lines.append(L("Transcription model (not changed by going back): %1$@ → %2$@",
                           diff.baseBefore.whisperModelID ?? L("None"), diff.baseAfter.whisperModelID ?? L("None")))
        }
        return lines
    }

    /// 「その後に変えた所」(概要の、最後に保存した状態の節): 変わった部品の名前の一覧
    func trainingChangedParts(_ diff: ModelStateDiff) -> [String] {
        var parts = diff.settings.map { trainingSettingName($0.key) }
        if diff.ledgerAdded + diff.ledgerRemoved + diff.ledgerChanged > 0 { parts.append(L("Learned corrections")) }
        if diff.memorySentencesAdded + diff.memorySentencesRemoved + diff.memorySentencesChanged > 0 || diff.gateChanged {
            parts.append(L("Remembered translations"))
        }
        if diff.memoryTermsAdded + diff.memoryTermsRemoved + diff.memoryTermsChanged > 0 { parts.append(L("Terms")) }
        if diff.memoryRulesAdded + diff.memoryRulesRemoved > 0 { parts.append(L("Learned rules")) }
        if !diff.adapters.isEmpty { parts.append(L("Adapters (LoRA)")) }
        if diff.baseBefore.llm != diff.baseAfter.llm || diff.baseBefore.chatLLM != diff.baseAfter.chatLLM {
            parts.append(L("Base models"))
        }
        return parts
    }
}
