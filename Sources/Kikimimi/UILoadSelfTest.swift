// 画面の重さの確認 (--selftest-ui-load) の入口: 引数を読み、確認を順に走らせ、終了コードを決めて終わる。
// 確認ごとの中身は UILoad〜.swift に在る。

import AppKit
import Foundation
import KikimimiCore

/// `Kikimimi --selftest-ui-load [行数] [--audio <音声>] [--report <ファイル>] [--screenshots <フォルダ>]`
///
/// ふつうに起動して (画面も出す)、行数 (既定 3000) の結果を出したまま、使っているときと同じ操作を起こし、
/// 操作ごとに、メインスレッドがまた空くまでの時間を測る (長い録音を文字起こししている最中に画面が固まった不具合の確認)。
///
/// 入れるジョブ: 終わったジョブ 2 つ (対訳で出す英語と日本語のもの・ふつうに出す日本語だけのもの、どちらも行数の行)、
/// 文字起こし中のジョブ 1 つ (行数の行から増えていく)。文字起こし中のジョブへの区間は、AppModel.run と同じ入れ物
/// (AppModel.liveFeed) に、認識と同じく別のスレッドから届ける (まとめて足すところも測る)。
///
/// 段階 (それぞれのあいだ、別のスレッドの見張りも 50 ms ごとにメインスレッドの待ちを測る):
/// 1. 終わったジョブ (対訳): ふつうの再生の再生位置 (本当の見張りと同じく 1 秒に 5 回、0.2 秒ずつ進む。いまの行が
///    変わるのは数秒に 1 回で、変わった回は「current row changes」として別に数える)。後半は、1 行だけの再生の開始と
///    停止 (1 秒に 1 回ずつ、0.5 秒鳴らす)。選んでいない文字起こし中のジョブへの区間 (1.5 秒に 1 回、1 つずつ)、
///    その進み具合 (1 秒に 2 回)
/// 2. 終わったジョブ (ふつう): 1 と同じ
/// 3. 文字起こし中のジョブ (1 秒に 10 区間): 初めの 2.5 秒は再生なし (一覧の終わりを追いかける)、
///    そのあとは 1 行だけの再生の開始と停止 (1 秒に 1 回ずつ) と、その行の中の再生位置。進み具合 (1 秒に 2 回)。
///    再生位置・1 行だけの再生は「(while rows are added)」の付いた名前で別に数える (1 秒に 1 回ほど、まとめて足すのと
///    測る間が重なり、その手間も入る)。1・2 の名前の目安は、1・2 の段階で測ったものだけに当てる
/// 4. 文字起こし中のジョブ (いっぺんに届く): 1 つずつの区間 (6 回、まとめる間より長くあけて) と、
///    300 の区間をいっぺんに (3 回)
/// ジョブを選ぶ操作は段階の外で測る (3 回ずつ)。測った数が 20 に足りない操作は、p95 を出すが目安と比べず、最大だけを比べる。
/// ジョブを選ぶ操作は、測った順の値も出す (初めの 1 回だけが遅いのか、あとの回も遅いのかを見分けるため)。
/// 段階 1 のすぐあと (段階の外) に、同じジョブを一覧の始めで出したまま、再生位置を 8 割ほど下の行へ動かして再生し、
/// また始めのほうの行へ戻す (2 回ずつ。再生のつまみを遠くへ動かして再生したとき)。目安は、ジョブを選ぶのと同じく最大だけ。
/// ジョブを選ぶ操作と、再生位置を遠くへ動かす操作は、その 1 回で一覧が作った行の数 (PlayableRow の init) と、body を
/// 動かした行の数を出し、body の数を目安 (600) と比べる (一覧が見える分だけを並べているか。時間だけでは、遅い実行機と
/// 見分けにくい。init は、一覧が終わりへ飛ぶとすべての行の分が呼ばれ、数千になるが、それは軽いので比べない)。
/// 行にマウスを載せたときの色は、行の中だけの状態なので、外から変えられない。
/// 段階の前に、画面を使わずに、一覧の行を作る手間 (TranscriptRowCache: すべてから作り直す / 10 区間を足す) も測る。
///
/// `--audio` を付けると、その音声で 1 行 (5〜7 秒あたり) を本当に再生し、行の終わりで自分で止まるかと、
/// そのあと下の再生ボタンで行の終わりから続くかも確かめる。行は 0 秒から押すときと、ふつうの再生が後ろ (30 秒あたり)
/// にいるときに押すときの 2 回。音を出せるかは先にふつうの再生で確かめ、出せない Mac では、その部分は飛ばす。
///
/// `--screenshots` を付けると、測り終えたあと (測る段階の外で) ウインドウを 1200 x 800 にして、決まった場面の
/// ウインドウの絵を PNG で、そのフォルダに残す (無ければ作る)。絵を残せなくても、終了コードは変えない。
///
/// 測り終えたあと (絵も残すときは、その 06 のあと) に、保存の確認 (LIBRARY CHECK) も行う: 始めにモデルの保存先を
/// 一時フォルダにしておき (終わりに消す)、ふだんと同じ AppModel の関数で、メモ・版の保存・上書き・戻す・消すを行い、
/// フォルダを新しい LibraryStore で読み直して比べる。`--screenshots` なら、そのあとメモの欄 (07) と履歴の画面 (08) の絵も残す。
///
/// 保存の確認のあとに、監査の流れの確認 (AUDIT FLOW CHECK。UILoadAuditFlowCheck.swift) も行う: LLM の代わりを入れて、
/// AppModel の監査 (規則だけの段 → LLM の段) を 2 つの確認用の結果で通し、学習した直しの提案・反映・自動の直しを見る。
/// そのあと、訳し直しの確認 (RETRANSLATE CHECK。UILoadRetranslateCheck.swift) も行う: 訳の付いた確認用の結果を、
/// LLM の代わりで別の言語へ訳し直し、訳し直す前の版 (自動) が 1 つだけ残る事と、訳が新しい言語になる事を見る。
/// そのあと、訳す先の確認 (TARGET CHECK。UILoadTranslateTargetCheck.swift) も行う: 日本語だけの結果で、結果の画面の
/// 「訳す先」で英語を選んで訳せる事 (設定は変えない)・訳の在る結果で別の言語を選ぶと確かめる事・最中は選べない事を見る。
/// そのあと、モデルの名前と役目の確認 (MODELS CHECK。UILoadModelsCheck.swift) も行う: ツールバーの 2 つのピッカー・
/// チャットの窓のピッカー・設定の画面のピッカーが同じ名前を出し、それぞれの設定だけを変える事を見る。
/// そのあと、仕事の間 Mac 本体が自動で眠らないようにする仕組みの確認 (AWAKE CHECK。UILoadAwakeCheck.swift) も行う:
/// 仕事の在り無しを切り替えて、知らせが 1 つだけ始まり、仕事の後に (少しの間だけ持ってから) 終わる事を、アプリの状態と macOS の一覧で見る。
/// チャットの確認のあとに、頼んだ事をすぐ行う確認 (AGENT CHECK。UILoadAgentCheck.swift) も行う。
/// 終わりに、チャットの答えの動作の確認 (ACTIONS CHECK。UILoadActionsCheck.swift) も行う: 要約・訳・質問・ダウンロード・
/// 開く・探す・書き出す・名前を変える札が、頼み方と危うさのとおりに走るか待つかを、LLM・ネットワーク・保存の窓を使わずに見る。
/// 失敗はチャットの組 (終了コード 9) に入れる。
/// オンライン会議の音の確認のあとに、話している言語の確認 (LANGUAGE CHECK。UILoadLanguageCheck.swift。絵 63) も行う:
/// 言語の判定の記録を持つ確認用の結果で、設定の言語と違うようだという知らせと、(i) の詳しい表示を見る。
/// そのあとに、文字にならなかった所の確認 (UNTRANSCRIBED CHECK。UILoadUntranscribedCheck.swift。絵 64・65) も行う:
/// 記録を持つ確認用の結果で、知らせの文・「その時刻へ」のメニュー・やり直すボタンの有る無し・跳ぶ先・閉じた事の保存を見る。
///
/// 終わりに、窓の中身が窓の高さに収まっているかの確認 (LAYOUT CHECK。UILoadLayoutWatch.swift。絵 66) も行う:
/// 落ち着いた場面ごとに見てきた結果と、いちばん小さい窓で画面の言語を全部回した結果 (`--load-only` の時は、後のほうを飛ばす)。
///
/// `--load-only` を付けると、重さの測りと絵だけを行い、機能の確認 (保存〜ACTIONS) を飛ばす (重さだけを早く見る時)。
///
/// 終了コードの数と、複数が失敗した時にどれを返すかは、KikimimiCore の `UILoadExit` (UILoadExit.swift) の表に在る。
///
/// `--audio` のとき、行の確認のあとに練習の確認 (PRACTICE CHECK) も行う: 本当の練習の係 (PracticeController) と
/// 再生の係で、遅くした 1 行・繰り返し・間・自動で次へ・次と前とまた・スペースキー を確かめる (30 秒ほど。音を出せない Mac では飛ばす)。
/// `--screenshots` なら、そのあと練習の絵 (09 隠した行と目のボタン、10 書き取りの欄と答え合わせ) も残す
enum UILoadSelfTest {
    /// 受け付ける、いちばん少ない行の数。これより少ない数は、この数にする。
    /// 確認用の結果 (makeSegments・markEditedTranslations) で、訳の在る行は 0・6・12・18・24・30・36… 番目 (6 行に 1 行)。
    /// その 4 つに 1 つ (0・24…) が直した訳、別の 4 つに 1 つ (12・36…) が「要確認」の印の行になる。
    /// いちばん多くの行を要るのは、保存の確認 (LIBRARY CHECK) の「印の付いた訳に『この訳でよい』」: 印の行を 2 つ要る
    /// (2 つめを確かめ、1 つめは絵 13 のために残す) ので、36 番目の行まで = 37 行。
    /// ほかの確認が要る行は、これより少ない: 行の直し (印の無い訳の行 6 番目と、その次の 7 番目) は 8 行、
    /// 練習の確認 (5 秒の行 = 2 番目と、その次) は 4 行、行の再生の確認 (5 秒の行) は 3 行、絵 02 (3 番目) は 4 行
    static let fewestRows = 37

    /// 起動の前に呼ぶ。確認を予約するだけで、すぐに戻る
    static func arm(arguments: [String]) {
        let rows: Int = {
            guard let i = arguments.firstIndex(of: "--selftest-ui-load"), i + 1 < arguments.count,
                  let value = Int(arguments[i + 1]), value > 0 else { return 3000 }
            return min(max(value, fewestRows), 50_000)
        }()
        let reportPath = value(after: "--report", in: arguments)
        let audio = value(after: "--audio", in: arguments).map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
        }
        let screenshots = value(after: "--screenshots", in: arguments).map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true)
        }
        // `--load-only`: 重さを測るだけ (保存の確認から ACTIONS までの、機能の確認を飛ばす)
        let loadOnly = arguments.contains("--load-only")
        // `--chat-model <gguf>`: 最後に、本物の LLM でチャットの本当の道を通す (UILoadRealChatCheck.swift。無ければ飛ばす)
        let chatModel = value(after: "--chat-model", in: arguments)
        // `--exam-model <gguf>`: 本物の LLM で、窓「育成」のテストの道を通す (UILoadRealExamCheck.swift。無ければ飛ばす)
        let examModel = value(after: "--exam-model", in: arguments)
        // `--only <段>`: その段だけを走らせる (今は training と awake)。重さを測らず、ほかの確認も行わない。
        // 途中の確かめ用で、「完了」の証拠には使わない (成功しても UI LOAD OK を出さない)
        let only = value(after: "--only", in: arguments)
        let header = [
            LaunchLog.versionLine + " UI load self-test",
            LaunchLog.environmentLine,
            "rows: \(rows), audio: \(audio?.path ?? "(none)")"
        ] + (loadOnly ? ["UI LOAD: load only (feature checks are skipped)"] : [])
            + (only.map { ["PARTIAL CHECK (only: \($0))"] } ?? [])
        // メインスレッドが止まったまま終わらないなら、別のスレッドから知らせて終わる
        // (8000 行では、段階と、行を作る手間を測るのとで 2 分近くかかることがある)
        // ウインドウの絵も残すときは、場面を出して落ち着くのを待つぶん、長くかかる
        // 保存の確認 (数千行の結果を何回か書く) のぶんも足す
        // 音声があるときは、練習の確認 (30 秒ほど) のぶんも足す。絵のときは、練習の絵 (09・10) のぶんも入れてある
        // チャットの確認 (CHAT CHECK。窓を開け、絵 14〜17 を撮る) のぶんも足す
        // 監査の流れの確認 (AUDIT FLOW CHECK。監査を 2 回、LLM の代わりで) のぶんも足す
        // 訳し直しの確認 (RETRANSLATE CHECK。翻訳を 1 回、LLM の代わりで) のぶんも足す。
        // 絵のときは、狭いウインドウの絵 (21・22) のぶんも足す
        // 終わりの参考の段 (UILoadAppendDetail.swift。追いかけたまま・追いかけずに、300 行を 3 回ずつ足す) のぶんも足す
        // メモと書き取りの欄を 20 回ずつ書き換える段 (typingRound。数秒) のぶんも足す (typing。式が長いと型を決められないので分ける)
        // LLM が途中で失敗した時の段 (監査を 3 回・翻訳を 2 回、LLM の代わりで。数秒) のぶんも足す (llmFailure)
        // 保存の確認の、行を直す画面・訳を直す画面の欄に文を入れる段 (シートを 3 回開く。数秒) のぶんも足す (fieldInput)
        let typing = 10.0 + 15.0
        let llmFailure = 10.0
        // 要約の確認の段 (OUTLINE CHECK。要約を 3 回、LLM の代わりで。ライブラリの読み直し・狭いウインドウ・絵 31。数秒〜十数秒) のぶんも足す (outline)
        let outline = 30.0
        // すべて置き換えると行の色の印の確認の段 (REPLACE・MARK CHECK。ライブラリの読み直し・絵 32・33。数秒) のぶんも足す (editTools)
        let editTools = 20.0
        // 保存した結果の整理の確認の段 (ORGANIZE CHECK。ライブラリの読み直し・絵 34・35。数秒) のぶんも足す (organize)
        let organize = 20.0
        // 文字起こしへの質問の確認の段 (ASK CHECK。質問を 7 回ほど、LLM の代わりで。ライブラリの読み直し・絵 36・37。数秒〜十数秒) のぶんも足す (ask)
        let ask = 30.0
        // 議事録の確認の段 (MINUTES CHECK。議事録を 5 回ほど、LLM の代わりで。ライブラリの読み直し・絵 39・40。数秒〜十数秒) のぶんも足す (minutes)
        let minutes = 30.0
        // 話者分離の確認の段 (SPEAKERS CHECK。子プロセスを 4 回ほど起こす。ライブラリの読み直し・絵 41〜43。十数秒) のぶんも足す (speakers)
        let speakers = 30.0
        // オンライン会議の音の確認の段 (MEETING CHECK。にせ物の音で録音を 5 回、どれも数秒。絵 44・45) のぶんも足す (meeting)
        let meeting = 40.0
        // 声でのやりとりの確認の段 (VOICE CHECK。にせ物のマイク・聞き取り・読み上げで、聞く・送る・読むを 6 回ほど。絵 46・47。30 秒ほど) のぶんも足す (voice)
        let voice = 60.0
        // 訳す先の確認の段 (TARGET CHECK。LLM の代わりで、翻訳を 3 回・訳し直しを 1 回、確かめの窓を 2 回。絵 48・49。十数秒) のぶんも足す (target)
        let target = 40.0
        // モデルの名前と役目の確認の段 (MODELS CHECK。ツールバー・チャットの窓・設定の窓を開いて、ピッカーを 4 回ほど選ぶ。絵 50・52。十数秒) のぶんも足す (models)
        let models = 40.0
        // 仕事の間 Mac 本体を眠らせない仕組みの確認の段 (AWAKE CHECK。仕事の在り無しを切り替えて待つ。十数秒。見直しが遅れた回のやり直しも入れる) のぶんも足す (awake)
        let awake = 60.0
        // 頼んだ事をすぐ行う確認の段 (AGENT CHECK。LLM の代わりの答えで 9 回ほど送る。絵 51。十数秒) のぶんも足す (agent)
        let agent = 40.0
        // チャットの動作の確認の段 (ACTIONS CHECK。LLM の代わりの答えで 20 回ほど送り、要約・翻訳・質問を LLM の代わりで。絵 53〜55。十数秒) のぶんも足す (actions)
        let actions = 60.0
        // 話している言語の確認の段 (LANGUAGE CHECK。確認用の結果を 4 つ選び、ポップオーバーを 2 回出す。絵 63。数秒) のぶんも足す (language)
        let language = 30.0
        // 文字にならなかった所の確認の段 (UNTRANSCRIBED CHECK。確認用の結果を 4 つ選び、1 回跳ぶ。ライブラリの読み直し・絵 64・65。数秒) のぶんも足す (untranscribed)
        let untranscribed = 30.0
        // 窓の中身が窓に収まっているかの確認の段 2 (LAYOUT CHECK。いちばん小さい窓で 13 の言語を回し、言語ごとに 3 つの結果を選ぶ。
        // 絵 66。数十秒) のぶんも足す (layout)
        let layout = 120.0
        // 設定の窓の確認の段 (SETTINGS CHECK。7 つの項目を 13 の画面の言語で選び、「メモリ」の欄に文を入れる。絵 69〜78。百数十秒) のぶんも足す (settings)
        let settings = 240.0
        // 窓「育成」の確認の段 (TRAINING CHECK。3 つの項目を 13 の画面の言語で選び、保存・戻す・名前・消す。絵 79〜83。百秒ほど) のぶんも足す (training)
        let training = 150.0
        let base = (screenshots == nil ? 200.0 : 310.0) + (audio == nil ? 0 : 45.0) + 40.0 + 20.0 + 15.0 + 45.0 + typing
        // 終わりの実験の段 (UILoadExperiment.swift。結果を作って選び、300 行を足すのを 12〜18 回。手元で 30 秒ほど) のぶんも足す (experiment)
        let experiment = LoadRun.experimentEnabled ? 100.0 : 0.0
        // 一覧が終わりへ小刻みに追いつく (macOS 15 以降。burst ごとに 1 秒ほど) のを待つぶんと、止まるかの確かめのぶんも足す (catchUp)
        let catchUp = 20.0
        // 本物の LLM の確認の段 (REAL CHAT CHECK。先読み 300 秒 + 問 10 回ほど、それぞれ 240〜360 秒まで) のぶんも足す (realChat)
        let realChat = chatModel != nil && !loadOnly ? 3600.0 : 0.0
        // 本物の LLM のテストの段 (REAL EXAM CHECK。始めて中止 300 + 60 秒、短いテスト 2 回、それぞれ 900 秒まで) のぶんも足す (realExam)
        let realExam = examModel != nil && !loadOnly ? 2400.0 : 0.0
        let hangLimit = base + llmFailure + experiment + catchUp + outline + editTools + organize + ask + minutes + speakers + meeting + voice + target + models + agent
            + actions + realChat + realExam + language + untranscribed + layout + settings + training + awake
        DispatchQueue.global().asyncAfter(deadline: .now() + hangLimit) {
            finish(header + ["UI LOAD FAILED: the self-test did not finish in \(Int(hangLimit)) s"
                             + " (the main thread may be stuck)"], code: .hang, reportPath: reportPath)
        }
        Task { @MainActor in
            await run(rows: rows, audio: audio, screenshots: screenshots, header: header,
                      reportPath: reportPath, loadOnly: loadOnly, chatModel: chatModel, examModel: examModel, only: only)
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    @MainActor
    private static func run(rows: Int, audio: URL?, screenshots: URL?, header: [String],
                            reportPath: String?, loadOnly: Bool, chatModel: String?, examModel: String?, only: String?) async {
        // 実行機の 1 行 (CI と手元を比べるため)
        var lines = header + [environmentDetailLine]
        // 一覧が、絵を残すときに動かす口を入れる (一覧が出る前に)
        UILoadHooks.isActive = true
        // 1. メインのウインドウと、その中のモデルを待つ
        var found: AppModel?
        for _ in 0..<80 {
            if let model = AppDelegate.shared?.model, MainWindow.all().contains(where: { $0.isVisible }) {
                found = model
                break
            }
            await sleep(0.25)
        }
        guard let model = found else {
            finish(lines + ["UI LOAD FAILED: no main window after 20 s"], code: .noWindow, reportPath: reportPath)
        }
        AppDelegate.shared?.keepRunningWithoutWindows = true
        // 保存先を、空の一時フォルダにする (ふだんのライブラリには書かない。終わりに消す)
        let libraryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-ui-load-library-\(UUID().uuidString)", isDirectory: true)
        model.useLibrary(at: libraryRoot)

        // 2. 終わったジョブ 2 つと、文字起こし中のジョブを入れる。
        // 音声が無いときは、無いファイルを開く (行の再生の印は出て、再生しても音は出ない)
        let url = audio ?? URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("kikimimi-ui-load-no-audio.wav")
        let load = LoadRun(model: model, rows: rows, url: url)
        load.insertJobs()
        // `--only`: 下ごしらえ (確認用の結果を入れる) だけを行い、その段を走らせて終わる
        if let only {
            await runOnly(only, load: load, model: model, libraryRoot: libraryRoot, screenshots: screenshots,
                          lines: lines, reportPath: reportPath, examModel: examModel)
        }
        // 画面を使わずに、一覧の行を作る手間を測る
        lines += load.costReport()
        lines.append("shown bilingual: finished (bilingual) \(load.isShownBilingual(load.doneBilingual)),"
                     + " finished (plain) \(load.isShownBilingual(load.donePlain)), running \(load.isShownBilingual(load.running))")

        // 3. 操作を起こしながら測る
        await load.drive()
        lines += load.report()
        let failures = load.limitFailures()
        for failure in failures {
            lines.append("UI LOAD: SLOW (\(failure))")
        }
        let slow = !failures.isEmpty

        // 測り終えたあとで、ウインドウの絵を残す (測る段階の外。見張りも止めてある)
        if let screenshots {
            lines += await load.takeScreenshots(into: screenshots)
        }

        // 機能の確認 (LIBRARY から ACTIONS まで)。`--load-only` の時は飛ばす
        var failed: Set<UILoadExit> = []
        if !loadOnly {
            failed = await featureChecks(load: load, model: model, libraryRoot: libraryRoot, audio: audio,
                                         screenshots: screenshots, lines: &lines)
        }
        // 参考の段: 一覧の終わりを追いかけていない時に 300 行を足す (目安と比べず、終了コードにも入れない)。
        // 文字起こし中の結果の行が増えるので、ほかの測り・絵・確認がすべて終わったあとに置く
        lines += await load.notFollowingRound()
        // 一覧が終わりへ小刻みに追いつくのが、追いかけるのをやめると止まるか (UILoadTailCatchUp.swift。使っている時だけ)
        lines += await load.tailCatchUpStopCheck()
        // 実験の段 (UILoadExperiment.swift): 重くなる行の数で、足し方を変えて比べる (目安と比べず、終了コードにも入れない)
        lines += await load.experimentRound()
        // 参考の段 (UILoadTailJump.swift): 小刻みに追いつかない道 (「末尾へ」で頭から跳ぶ、600 行より多くいっぺんに増える)
        // の重さ。目安と比べず、終了コードにも入れない。文字起こし中の結果の行が増えるので、いちばん後ろに置く
        lines += await load.tailJumpReference()
        // 本物の LLM の確認 (REAL CHAT CHECK。UILoadRealChatCheck.swift。絵 56〜62): 今在る確認が全部終わった後に。
        // `--chat-model` が無い時は SKIPPED の 1 行だけ。失敗した時の終了コードは、チャットの確認と同じ (UILoadExit.chat)
        if loadOnly {
            lines.append("REAL CHAT CHECK SKIPPED (load only)")
        } else {
            let realChat = await load.realChatCheck(modelPath: chatModel, screenshots: screenshots)
            lines += realChat.lines
            if realChat.failed { failed.insert(.chat) }
        }
        // 本物の LLM のテストの確認 (REAL EXAM CHECK。UILoadRealExamCheck.swift。絵 88・89): REAL CHAT の後に。
        // `--exam-model` が無い時は SKIPPED の 1 行だけ。失敗した時の終了コードは、育成の確認と同じ (UILoadExit.library)
        if loadOnly {
            lines.append("REAL EXAM CHECK SKIPPED (load only)")
        } else {
            let realExam = await load.realExamCheck(modelPath: examModel, screenshots: screenshots)
            lines += realExam.lines
            if realExam.failed { failed.insert(.library) }
        }
        // 窓の中身が窓の高さに収まっているかの確認 (LAYOUT CHECK。UILoadLayoutWatch.swift。絵 66): ここまでの落ち着いた場面の全部と、
        // いちばん小さい窓で画面の言語を全部回した時 (`--load-only` の時は飛ばす)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        let layout = await load.layoutCheck(screenshots: screenshots, loadOnly: loadOnly)
        lines += layout.lines
        if layout.failed { failed.insert(.library) }
        // 設定の窓の確認 (SETTINGS CHECK。UILoadSettingsCheck.swift。絵 69〜78): 7 つの項目・13 の画面の言語・「メモリ」の欄。
        // `--load-only` の時は飛ばす。失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        if loadOnly {
            lines.append("SETTINGS CHECK SKIPPED (load only)")
        } else {
            let settingsCheck = await load.settingsCheck(screenshots: screenshots)
            lines += settingsCheck.lines
            if settingsCheck.failed { failed.insert(.library) }
        }
        // 窓「育成」の確認 (TRAINING CHECK。UILoadTrainingCheck.swift。絵 79〜83): 3 つの項目・保存と戻す・13 の画面の言語。
        // `--load-only` の時は飛ばす。失敗した時の終了コードは、設定の確認と同じ (UILoadExit.library)
        if loadOnly {
            lines.append("TRAINING CHECK SKIPPED (load only)")
        } else {
            let trainingCheck = await load.trainingCheck(screenshots: screenshots)
            lines += trainingCheck.lines
            if trainingCheck.failed { failed.insert(.library) }
        }
        // 失敗した確認を集め、返す 1 つを UILoadExit の表 (順) で決める
        if slow { failed.insert(.slow) }
        let code = UILoadExit.decide(failed: failed)
        // 落ちたのが「重い」だけの時は、そう 1 行で言う (CI は、この行が在る時だけ、重さを測る所を測り直す)
        if UILoadExit.isSlowOnly(failed: failed) { lines.append(UILoadExit.slowOnlyLine) }
        // 確認の間に、人の本物の入力がアプリに届いていたら、その数を 1 行出す (合否・終了コードは変えない)
        if let note = SelfTestInput.shared.summaryLine { lines.append(note) }
        // 確かめの窓のボタンが遅れて出ていたら、その数を 1 行出す (合否・終了コードは変えない)
        if let note = SelfTestUI.lateSheetButtonsLine { lines.append(note) }
        if code == .ok { lines.append("UI LOAD OK") }
        // 書きかけを待ってから、確認用のライブラリの一時フォルダを消す
        model.flushLibrary()
        try? FileManager.default.removeItem(at: libraryRoot)
        finish(lines, code: code, reportPath: reportPath)
    }

    /// `--only <段>` の時: その段だけを走らせて終わる。成功は `PARTIAL CHECK OK (<段>)` と終了コード 0
    /// (UI LOAD OK は出さない。全部の確認と取り違えないため)。失敗は、その段の今の決まりの終了コード
    @MainActor
    private static func runOnly(_ only: String, load: LoadRun, model: AppModel, libraryRoot: URL, screenshots: URL?,
                                lines: [String], reportPath: String?, examModel: String?) async -> Never {
        var lines = lines
        var code = UILoadExit.ok
        switch only {
        case "training":
            await load.settle()
            let check = await load.trainingCheck(screenshots: screenshots)
            lines += check.lines
            if check.failed { code = .library }
            // 育成の段の後に、本物の LLM のテストの確認 (`--exam-model` が無い時は SKIPPED の 1 行だけ)
            let realExam = await load.realExamCheck(modelPath: examModel, screenshots: screenshots)
            lines += realExam.lines
            if realExam.failed { code = .library }
        case "awake":
            await load.settle()
            let check = await load.awakeCheck()
            lines += check.lines
            if check.failed { code = .library }
        default:
            lines.append("PARTIAL CHECK FAILED: unknown part “\(only)” (known: training, awake)")
            code = .library
        }
        if let note = SelfTestInput.shared.summaryLine { lines.append(note) }
        let okLine = "PARTIAL CHECK OK (\(only))"
        if code == .ok { lines.append(okLine) }
        model.flushLibrary()
        try? FileManager.default.removeItem(at: libraryRoot)
        finish(lines, code: code, reportPath: reportPath, okLine: okLine)
    }

    /// 機能の確認 (保存の確認から、チャットの動作の確認 ACTIONS まで)。出力の行を足し、失敗した確認の組を返す
    @MainActor
    private static func featureChecks(load: LoadRun, model: AppModel, libraryRoot: URL, audio: URL?, screenshots: URL?,
                                      lines: inout [String]) async -> Set<UILoadExit> {
        // 保存の確認 (ふだんと同じ AppModel の関数で)。絵を残すときは、そのあとメモの欄・履歴の画面・ゴミ箱に入れるかの確かめの画面も撮る
        let library = await load.libraryCheck(root: libraryRoot)
        lines += library.lines
        if let screenshots {
            lines += await load.takeLibraryScreenshots(into: screenshots)
        }
        // 監査の流れの確認 (AUDIT FLOW CHECK): アプリの監査の呼び方を、LLM の代わりで最後まで通す。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        let auditFlow = await load.auditFlowCheck(root: libraryRoot, screenshots: screenshots)
        lines += auditFlow.lines
        // 訳し直しの確認 (RETRANSLATE CHECK): 「〇〇語で訳し直す」の道を、LLM の代わりで最後まで通す。
        // 失敗した時の終了コードは、監査の流れの確認と同じ (UILoadExit.library)
        let retranslate = await load.retranslateCheck(root: libraryRoot, screenshots: screenshots)
        lines += retranslate.lines
        // 訳す先の確認 (TARGET CHECK。UILoadTranslateTargetCheck.swift。絵 48・49): 結果の画面の「訳す先」と「〇〇に翻訳」を、
        // LLM の代わりで最後まで通す。失敗した時の終了コードは、訳し直しの確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        let targetCheck = await load.translateTargetCheck(root: libraryRoot, screenshots: screenshots)
        lines += targetCheck.lines
        // モデルの名前と役目の確認 (MODELS CHECK。UILoadModelsCheck.swift。絵 50・52): ツールバーの 2 つのピッカー、
        // チャットの窓のピッカー、設定の画面の 3 つのピッカーが同じ名前を出し、それぞれの設定だけを変える事を見る。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        let modelsCheck = await load.modelsCheck(screenshots: screenshots)
        lines += modelsCheck.lines
        // 仕事の間 Mac 本体を眠らせない仕組みの確認 (AWAKE CHECK。UILoadAwakeCheck.swift。絵なし): 知らせが 1 つだけ始まり、
        // 仕事の後に (少しの間だけ持ってから) 終わる事を見る。失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        let awakeCheck = await load.awakeCheck()
        lines += awakeCheck.lines
        // 横断検索の確認 (LIBRARY SEARCH CHECK。絵 30) と、フィラーを隠す確認 (FILLER CHECK)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library。終了コードの表は変えていない)
        let librarySearch = await load.librarySearchCheck(screenshots: screenshots)
        lines += librarySearch.lines
        let filler = await load.fillerCheck()
        lines += filler.lines
        // 要約の確認 (OUTLINE CHECK。UILoadOutlineCheck.swift。絵 31)。失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let outline = await load.outlineCheck(root: libraryRoot, screenshots: screenshots)
        lines += outline.lines
        // すべて置き換えると行の色の印の確認 (REPLACE CHECK・MARK CHECK。UILoadEditToolsCheck.swift。絵 32・33)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let editTools = await load.editToolsCheck(root: libraryRoot, screenshots: screenshots)
        lines += editTools.lines
        // 保存した結果の整理の確認 (ORGANIZE CHECK。UILoadOrganizeCheck.swift。絵 34・35)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let organize = await load.organizeCheck(root: libraryRoot, screenshots: screenshots)
        lines += organize.lines
        // 文字起こしへの質問の確認 (ASK CHECK。UILoadAskCheck.swift。絵 36・37)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let ask = await load.askCheck(root: libraryRoot, screenshots: screenshots)
        lines += ask.lines
        // 議事録の確認 (MINUTES CHECK。UILoadMinutesCheck.swift。絵 39・40)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let minutesCheck = await load.minutesCheck(root: libraryRoot, screenshots: screenshots)
        lines += minutesCheck.lines
        // 話者分離の確認 (SPEAKERS CHECK。UILoadSpeakersCheck.swift。絵 41〜43)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let speakersCheck = await load.speakersCheck(root: libraryRoot, screenshots: screenshots)
        lines += speakersCheck.lines
        // オンライン会議の音の確認 (MEETING CHECK。UILoadMeetingCheck.swift。絵 44・45)。
        // 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let meetingCheck = await load.meetingCheck(screenshots: screenshots)
        lines += meetingCheck.lines
        // 話している言語の確認 (LANGUAGE CHECK。UILoadLanguageCheck.swift。絵 63): 言語の判定の記録を持つ結果で、
        // 食い違いの知らせと、(i) の詳しい表示を見る。失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let languageCheck = await load.languageCheck(screenshots: screenshots)
        lines += languageCheck.lines
        // 文字にならなかった所の確認 (UNTRANSCRIBED CHECK。UILoadUntranscribedCheck.swift。絵 64・65): 記録を持つ結果で、
        // 知らせ・「その時刻へ」・閉じた事の保存を見る。失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)
        let untranscribedCheck = await load.untranscribedCheck(root: libraryRoot, screenshots: screenshots)
        lines += untranscribedCheck.lines

        // 4. 音声があれば、1 行を本当に再生して、行の終わりで止まるかを見る
        var lineFailed = false
        var practiceFailed = false
        if let audio {
            model.select(load.doneBilingual)
            let line = await checkLinePlayback(player: model.player, segments: load.doneBilingual.transcript?.segments ?? [],
                                               audio: audio, lines: &lines)
            lineFailed = line.failed
            // 5. 練習 (続けて流す・速さ・繰り返し・間・自動で次へ・キー) を、本当の練習の係と再生の係で確かめる。音を出せない Mac では飛ばす
            if line.played {
                practiceFailed = await PracticeCheck.run(model: model, job: load.doneBilingual, lines: &lines)
            } else {
                lines.append("PRACTICE: skipped (no audio playback here)")
            }
        }
        // 練習の絵 (09 隠した行、10 書き取り)。音声がなくても撮れる
        if let screenshots {
            lines += await load.takePracticeScreenshots(into: screenshots)
            // 前の起動が終わりまで行かなかった時の窓の絵 (28)
            lines += await load.takeSafeLaunchScreenshot(into: screenshots)
        }
        // 6. チャットの確認 (LLM もネットワークも使わない)。設定の画面の「追加学習」の、GGUF でない差分のお知らせも見る
        let chatFailed = await ChatCheck.run(model: model, screenshots: screenshots, lines: &lines)
        // 声でのやりとりの確認 (VOICE CHECK。UILoadVoiceCheck.swift。絵 46・47)。
        // 失敗した時の終了コードは、チャットの確認と同じ (UILoadExit.chat。終了コードの表は変えていない)
        let voiceCheck = await load.voiceCheck(screenshots: screenshots)
        lines += voiceCheck.lines
        // 頼んだ事をすぐ行う確認 (AGENT CHECK。UILoadAgentCheck.swift。絵 51)。
        // 失敗した時の終了コードは、チャットの確認と同じ (UILoadExit.chat。終了コードの表は変えていない)
        let agentCheck = await ChatCheck.agentRun(model: model, screenshots: screenshots)
        lines += agentCheck.lines
        let adapterMessageFailed = ChatCheck.adapterMessageCheck(lines: &lines)
        // チャットの動作の確認 (ACTIONS CHECK。UILoadActionsCheck.swift。絵 53〜55)。
        // 失敗した時の終了コードは、チャットの確認と同じ (UILoadExit.chat。終了コードの表は変えていない)
        let actionsCheck = await load.actionsCheck(screenshots: screenshots)
        lines += actionsCheck.lines
        var failed: Set<UILoadExit> = []
        if lineFailed { failed.insert(.line) }
        if library.failed || adapterMessageFailed || auditFlow.failed || retranslate.failed || targetCheck.failed || modelsCheck.failed
            || librarySearch.failed || filler.failed
            || outline.failed || editTools.failed || organize.failed || ask.failed
            || minutesCheck.failed || speakersCheck.failed || meetingCheck.failed || languageCheck.failed
            || untranscribedCheck.failed || awakeCheck.failed {
            failed.insert(.library)
        }
        if practiceFailed { failed.insert(.practice) }
        if chatFailed || voiceCheck.failed || agentCheck.failed || actionsCheck.failed { failed.insert(.chat) }
        return failed
    }

    private static func finish(_ lines: [String], code: UILoadExit, reportPath: String?, okLine: String = "UI LOAD OK") -> Never {
        // macOS が確認のあいだに本物の設定へ書いた物を元に戻し、戻した鍵を合格の行の前に出す (合否・終了コードは変えない)
        let restored = SettingsWriter.putBackAfterSelfTest().map { SettingsSnapshot.reportLines(restored: $0) } ?? []
        let lines = SettingsSnapshot.insert(restored, into: lines, before: okLine)
        let text = lines.joined(separator: "\n") + "\n"
        FileHandle.standardError.write(Data(text.utf8))
        LaunchLog.note("UI load self-test finished with code \(code.rawValue)")
        if let reportPath {
            try? text.write(toFile: (reportPath as NSString).expandingTildeInPath, atomically: true, encoding: .utf8)
        }
        exit(code.rawValue)
    }
}
