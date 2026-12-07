# でたらめな入力で試す道具 (モンキーテスト)

人が思いつく例だけでなく、「ふつうは来ない値」を入れて、落ちる所・止まる所・黙って失敗する所を探すための道具と、その使い方です。
見つけた事は、直すだけで終わらせず、**同じ入力がもう 1 度来ても止まる見張り**にして残します (下の「見つけた後の手順」)。

## 4 つの層

| 層 | 何を試すか | 道具 | 時間 |
|---|---|---|---|
| 1. 関数 | 画面に頼らない関数 (`KikimimiCore`) に、端の値・壊れた文・長い文を入れる | `Tests/KikimimiCoreTests/MonkeyTests.swift` | 数秒 |
| 2. 保存ファイル | 変な保存ファイルを入れた一時のライブラリで、アプリを起こす | `make_hostile_library.py`・`run_scenes.sh` | 5 分 |
| 3. 命令の引数 | 確認用の起動に、変な引数・変なファイルを渡す | `run_cli_cases.sh` | 1〜10 分 |
| 4. 開いた後の画面 | 変な保存ファイルの結果を開いて、画面の操作 (行・再生・書き出し・履歴・行を直す・メモ・練習・言語) を、でたらめな順に行う | `run_monkey.sh` (`--selftest-monkey`) | 種ごとに数分 |

層 2〜4 は、アプリを作ってから (`make app`) 走らせます。`swift test` は、層 1 だけを走らせます。

CI (`.github/workflows/build.yml` の段「Monkey tools …」) は、層 1 に加えて、層 2 の一部の場面 (`baseline huge-duration same-id long-line line-at-limit key-control future-format real-audio`) と、層 4 の種 1・2 (150 回) と、安全な起動の確かめ (`run_safe_launch.sh`) を走らせます。どれかが失敗したら、ビルドを失敗にします (3 つとも走らせてから、最後に失敗を返す)。macOS 15 で落ちる・止まる所は、ここでしか見つかりません。入れてから 20 本ほどのビルドで、2 列とも通っていたので、参考から関門に変えました (2026-12-01)。
`run_scenes.sh`・`run_monkey.sh`・`run_safe_launch.sh` は、どれかの場面・種が 0 で終わらなければ、最後に 1 で終わります。CI の行は `tools/ci-watch/watch-build.sh` が拾います。

## 層 1: 関数に入れる (`MonkeyTests.swift`)

試験は、どれも `monkey("名前", make: 入力を作る, check: 決まりを見る)` の形です。形は 3 つ:

- **落ちない**: どんな入力でも、関数が戻ってくる (例: `testTimeFormatTakesAnySeconds`)
- **行って戻る**: 書いて読むと、元と同じ (例: `testLibraryDateRoundTrips`)
- **時間の内に終わる**: 入力が長くても、決めた秒数の内に戻る (例: `testWebPageTextFinishesOnHostilePages`。`finishes(within:)` を使う)

決まり:

- 乱数は、必ず `Monkey` (種を決めた乱数) から取る。`Int.random(in:)` をそのまま使うと、失敗した入力を作り直せない。
- 端の値は `MonkeyPool` から選ぶ。足りない値は、試験の中に書かずに `MonkeyPool` へ足す (ほかの試験も、その値を使うようになる)。
- 作る時に直される値 (例: `TranscriptSegment.init` は、終わりを始まりより前にしない) を試す時は、JSON から読んで作る (保存ファイルからは、直しを通らずに入る)。

走らせ方:

```bash
swift test --filter MonkeyTests
```

```bash
KIKIMIMI_MONKEY_ROUNDS=5000 swift test --filter MonkeyTests
```

失敗の読み方:

- 決まりが破れた時は、失敗の文に、試験の名前・種 (seed)・回の番号・入力が出る。同じ入力は `KIKIMIMI_MONKEY_SEED=<種> swift test --filter MonkeyTests/<試験の名前>` で作り直せる。
- 落ちた時 (`Fatal error`。試験の実行ごと止まり、ほかの試験の結果も出ない) は、最後に試していた入力が `$TMPDIR/kikimimi-monkey-last.txt` に残る。

### 手探りする時の型 (コミットしない)

どこが遅いか・落ちるかを、まだ知らない時は、一時の試験ファイルで、長さを倍々にして時間を印刷します。4 倍ずつ増えたら、長さの 2 乗です。

```swift
for n in [2_000, 4_000, 8_000, 16_000, 32_000] {
    let input = String(repeating: "<", count: n)
    let start = Date()
    let ok = finishes(within: 8) { _ = WebPageText.extract(html: input) }
    print("PROBE n=\(n): \(ok ? "\(Date().timeIntervalSince(start) * 1000) ms" : "TIMEOUT")")
}
```

`swift test --filter <一時の試験の名前> | grep -a PROBE` で読みます (出力に `\0` が混ざると、`grep` は `-a` が要ります)。

## 層 2: 変な保存ファイルで起こす

```bash
tools/monkey/run_scenes.sh "$TMPDIR/kikimimi-monkey"
```

```bash
tools/monkey/run_scenes.sh "$TMPDIR/kikimimi-monkey" huge-duration same-id
```

場面は `make_hostile_library.py` の `scenes` に在ります (とても大きい時刻、終わりが始まりより前、同じ ID の区間、5 万区間、1 MB の 1 行 (区間の文の上限を超えるので、とっておかれる)、上限ちょうど (10,000 字) の 1 行、変な題名、元の音声が `/dev/zero`、本当に鳴る試験の音声と訳の在る行 (層 4 で再生・練習・訳を直すシートを試すため)、新しすぎる版の番号、壊れた版のファイル、読めない JSON、文字として読めないメモ、など)。場面を足す時は、`scenes` に 1 行足し、`run_scenes.sh` の `ALL` に名前を足します。

読み方: `exit 0 | LAUNCH SELFTEST OK` が、ふつう。読めないファイルは `set aside 1` (名前を変えて、とっておかれる)。区間の文か訳が上限 (`SegmentTextLimit.maxLength`、10,000 字) を超えるファイル (`long-line`) も、読めないファイルと同じに `set aside 1` になる。`exit 133` で報告が空なら、アプリが落ちた。`exit 3` は、メインスレッドが止まった。新しい版のアプリが書いたファイル (`future-format`) は、一覧に入れず、名前も変えずに残すので `set aside 0` (ファイルの中身は変わらない)。道具は、どれかの場面が `exit 0` でなければ、最後に 1 で終わる (全部 0 なら 0)。

分かっている限り: 起動は、結果を選ばない。だから、この層が試すのは「読み込み」と「横の一覧」まで。結果を開いた後の画面は、層 4 が試す。

## 層 3: 変な引数で起こす

```bash
tools/monkey/run_cli_cases.sh "$TMPDIR/kikimimi-monkey" quick
```

```bash
tools/monkey/run_cli_cases.sh "$TMPDIR/kikimimi-monkey" load
```

読み方: `exit N after S s` が、ふつう (引数が足りない時は、使い方を出して exit 2)。`STILL RUNNING after S s (stopped it)` は、終わらなかったので道具が止めた = 見つけた事。

## 層 4: 開いた後の画面を触る

```bash
tools/monkey/run_monkey.sh "$TMPDIR/kikimimi-monkey"
```

```bash
KIKIMIMI_MONKEY_STEPS=1000 tools/monkey/run_monkey.sh "$TMPDIR/kikimimi-monkey" 7 8
```

`make_hostile_library.py` の全部の場面を 1 つの一時のライブラリに入れ (種ごとに新しく作る)、`--selftest-monkey` で起こします。種を渡さなければ 1〜5。アプリは、窓を出してライブラリを読み終えるのを待ち、`Sources/Kikimimi/MonkeySelfTest.swift` の操作の表 (`MonkeyRun.actions`) から、種で決まる順に 1 つずつ行います (既定 300 回)。操作は、画面のボタンやメニューが呼ぶのと同じ `AppModel` の関数を呼びます。シートは、モデルの状態を入れて、本当に画面に出します。

- 行う前に、何をするかを 1 行で出す: `MONKEY: step 12 (seed 3): select "huge time"`。落ちた時は、足あと (`<作業フォルダ>/monkey/<日時>/seed-N.report`) の最後の行が、落ちた操作。
- 1 つ行うたびに、画面が描き終わるのを待ち、いつも成り立つ事を見る: 見えている窓が在る・選んでいる結果は一覧に在る・一覧の結果の数が読み込んだ時から変わらない・同じ結果が 2 つ無い・再生の係が開いているのは選んだ結果の音声 (選んでいなければ何も)・再生位置が 0 以上の数・作業中にならない (文字起こし・LLM を始めていない)・シートの相手が一覧に在る・どの結果の時刻も使える範囲の中で、終わりが始まりより前でない・どの結果の区間の文と訳も上限 (10,000 字) の内。
- 操作の表 (名前は、終わりの行の回数に出る): 結果を選ぶ (`select`)・選ぶのをやめる (`deselect`)・対訳 (`bilingual`)・時刻 (`timestamps`)・メモの欄 (`notes pane`)・検索 (`search`・`clear search`)・履歴の画面 (`open history`・`close history`)・版を削除 (`delete version`)・版を残す (`save version`)・版を戻す (`restore version`)・行を直すシート (`open line edit`・`save line edit`・`cancel line edit`・`revert line edits`)・メモに引用 (`quote to notes`)・メモを打つ (`type notes`)・書き出し (`export`)・再生 (`play or pause`・`seek`・`play line`・`stop`)・練習 (`hide`・`dictation pane`・`dictation`・`next or previous line`)・訳を直すシート (`open translation edit`・`save translation edit`・`close translation edit`)・結果を消す、ゴミ箱が断る形 (`delete (Trash refuses)`)・画面の言語 (`ui language`)。
- 2 つの操作は、行った後に、その操作だけの事も見る。`delete version` (履歴の画面と同じ `AppModel.deleteVersion`): 版の数が 1 つ減り、ほかの版は同じ並びで残る。`delete (Trash refuses)` (確かめの画面の後と同じ `AppModel.delete`。シートが出ていない時だけ): 確認の始めに `LibraryWriter.setTrashFailsForSelfTest(true)` を入れるので、ゴミ箱はいつも断る。結果が一覧の同じ所に 1 つだけ戻り、保存されたまま (`inLibrary`)・`document.json` が残り・知らせの「Finder で表示」の並び (`noticeFiles`) にそのフォルダが入る。
- 知らせの窓 (`errorMessage`) が出たら、`MONKEY: step N notice: "…"` と書いてから消して進む。
- 同じ種・同じライブラリなら、同じ順で同じ操作になる (結果は題名の順から選ぶ)。ただし、裏で終わる仕事 (版の保存・音声の長さの読み込み) の速さで、行える操作が変わり、途中から違う順になる事は在る。
- 行わない操作: ゴミ箱に入る消し方 (結果を消す操作は、ゴミ箱が断る形だけ。macOS のゴミ箱には何も入らない)、文字起こし・監査・翻訳・チャット (LLM を呼ばない)、ネットワーク、ファイルを選ぶ画面、利用者の答えを待つ窓 (消すかの確かめの画面・版を消すかの確かめの窓は出さず、押した後と同じ関数を呼ぶ)。

読み方: `seed N: exit 0 | MONKEY OK (seed N, steps 300, <操作ごとの回数>)` が、ふつう。`exit 3 | MONKEY FAILED: stuck at step N: …` は、メインスレッドが 20 秒止まった (か、1 つの操作が 60 秒終わらない)。`exit 10 | MONKEY FAILED: <訳> at step N: …` は、いつも成り立つ事 (か、上の 2 つの操作だけで見る事) が破れた。`exit 133` などで最後の行が `MONKEY: step …` なら、その操作で落ちた (`~/Library/Logs/DiagnosticReports/` を見る)。`exit 2` は、一時のライブラリが無い・本物の置き場を指す・引数が数でない (始めない)。道具は、どれかの種が `exit 0` でなければ、最後に 1 で終わる (全部 0 なら 0)。

各歩の時間と、止まった時の記録:
- `MONKEY OK (…)` の行の終わりの `slowest: step N <操作> 3.4 s` は、いちばん遅かった歩 (操作を行ってから、描き直しが済むまで)。1 秒を超えた歩は、その時に `MONKEY: slow step N (seed S): <操作> took 3.4 s` の行が出る。
- 乱数の歩の前に、決まった測りの場面を 1 回行う (乱数を使わないので、歩の並びは変わらない): `MONKEY: probe language switch on 50000 rows (ja → ru → back): without speakers 0.4 s / 0.3 s, with speakers 1.2 s / 0.9 s; select …, put speakers …, take off …; default speaker name in ru "Говорящий 1" (expected …)`。いちばん大きい結果を選び、画面の言語を変えて戻す時間を、話者なし・話者あり (確認用にじかに付け、終わりに戻す) で測る。続けて `MONKEY: probe notes pane (light editor above 100000 characters; ja → ru → back): "odd notes" 5000014 characters: light (expected light), switch …, select …; "<結果>" 100000 characters: TextEditor (expected TextEditor), switch …, select …` の行。メモの欄は、メモが 10 万字を超える結果だけ軽い入力欄 (light)、それ以下は TextEditor (どちらを選んだかを、選んだ直後と言語を戻した後に見る。違えば `exit 10 | MONKEY FAILED: the notes of … in the probe`)。境ちょうどのメモは、行の少ない結果に一時に入れ、終わりに戻す。道具は、種ごとの行の次に、この 2 行も出す。
- `exit 3` (止まった) の時は、終わる前に、メインの糸に合図を送って、その場の呼び出しの並びを記録に出し (`  bt: …` の行。報告の隣の `<報告>.backtrace.txt` にも全部)、続けて `/usr/bin/sample` で 1 秒採ったメインの糸の所を出す (`  sample: …` の行。全部の糸は `<報告>.sample.txt`)。sample が採れない Mac では、その旨の 1 行だけになる。
- 道具は、`exit 0` でない種について、種の行の次に、(1) 終わりの 25 歩 (遅い歩の行も)、(2) 採った物を除いた報告の終わりの 5 行 (落ちた理由の `MONKEY FAILED` の行)、(3) `  bt:` の行、(4) `  sample:` の初めの 30 行、を `--- seed N: last 25 steps, … ---` と `--- end of seed N ---` で囲んで出す。CI の記録だけで、何をしていて止まったかが分かる。全部は、報告と、その隣の `.backtrace.txt`・`.sample.txt` に在る。
- 止まった時の記録が出るかを確かめる口: 環境変数 `KIKIMIMI_MONKEY_STALL_STEP=<歩>` を付けると、その歩の後で、メインの糸を 25 秒止める (確認用の起動の時だけ効く。ふだんは使わない)。

止まると分かっている場面を外して先を試す時は、`KIKIMIMI_MONKEY_SKIP="many odd-notes"` のように、外す場面の名前を空白で区切って渡します (出力の頭に `SCENES LEFT OUT: …` が出る。外した事は、必ず報告に書く)。

操作を足す時は、`MonkeyRun.actions` に 1 つ足します (「何をするかを決める」`prepare` では状態を変えず、乱数はそこでだけ使う。足あとに書く文と、行う中身を返す)。変な値は `KikimimiCore` の `HostileValues` から取ります (試験の `MonkeyPool` と同じ値)。

## 安全な起動を確かめる (`run_safe_launch.sh`)

保存ファイル 1 つが原因で、起動のたびにアプリが落ちる形が、また起きても、利用者がアプリを開けて、原因の結果を取りのけられる事を確かめます。
アプリは、保存した結果を読む間、保存先のフォルダに印 (`launch-state.json`。段階 `reading` と、いま読んでいる結果の ID、一覧に入れた後は `showing`) を書き、一覧に入れて 3 秒後と、ふつうの終了の時に消します。次の起動で印が残っていれば、読み込む前に窓を出します (`Sources/Kikimimi/AppModel+SafeLaunch.swift`)。確認用の起動は、窓で待たずに、環境変数 `KIKIMIMI_SAFE_LAUNCH_CHOICE` (`load`・`skip`・`set-aside`) で選んだ事にして進みます。わざと落ちる口が 2 つ在ります (確認用の起動の時だけ効く): `KIKIMIMI_SELFTEST_CRASH_ON_READ=<結果の ID>` (その結果を読む直前)、`KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD=1` (一覧に入れた直後)。

```bash
tools/monkey/run_safe_launch.sh "$TMPDIR/kikimimi-monkey"
```

場面 A〜C は、どれも、ふつうの結果 3 件の、新しい一時のライブラリで、`--selftest-launch 8` を続けて起こします。

- A: 1 回目 = 2 件目 (フォルダの名前の順) を読む直前に落ちる → 印が残り、ID がその結果。2 回目 = `set-aside` → その 1 件だけ `document.unreadable-…` になり、2 件を読む。3 回目 = 何も付けない → `SAFE LAUNCH: no leftover state`。
- B: 1 回目 = 一覧に入れた直後に落ちる → 印が残る (段階 `showing`)。2 回目 = `skip` → 0 件を読み、どのファイルも名前が変わらない。3 回目 = 何も付けない → 3 件を読む。
- C: 1 回目は A と同じ。2 回目 = `load` → 3 件を読み、何もとっておかない。

場面 D〜J は、確認用の起動の中で、本物の窓 (安全な起動のシートと、知らせの窓) の本物のボタンを、機械に押させます (`NSButton.performClick`。`Sources/Kikimimi/SelfTestUI.swift`)。`KIKIMIMI_SAFE_LAUNCH_CHOICE` の `press-default` (既定のボタン)・`press-load`・`press-skip`・`press-set-aside` で押し、`wait` で押さずに待ちます。`KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1` は、一覧に入れた 1 秒後 (`wait` では窓を出した 1 秒後) に、ふつうの終了 (`NSApp.terminate`) をします。安全な起動のシートのボタン (SwiftUI) は、NSButton の題が空で、題では探せないので、並び (横なら左から右、縦なら上から下。いちばん前が「ききみみを終了」、その後ろが `SafeLaunchPrompt.choices` の順。`SafeLaunchPrompt.buttonIndex`) で探し、報告に `buttons found by their order` と書きます。`press-quit` は「ききみみを終了」を押し、`key-return`・`key-quit` は、アプリの中で作った Return・⌘Q のキーの出来事 (`NSEvent.keyEvent`) を、シートへ送ります (利用者のキー入力は作らない。シートが入力を受ける窓なら `NSApp.sendEvent`、そうでなければ、シートの `performKeyEquivalent` へじかに渡す。どちらの道かは、報告の `sent the key … through …` に出る)。知らせの窓 (NSAlert) のボタンは、題で探します。

- D: 1 回目は A と同じ。2 回目 = `press-default` → 既定のボタンが「その結果をとっておいて、読み込む」で、2 件を読み、1 件をとっておく。
- E: 1 回目は B と同じ。2 回目 = `press-default` → 既定のボタンが「保存した結果を読み込む」で、3 件を読む。
- F: 1 回目は A と同じ。2 回目 = `press-skip` → 0 件。ファイルは元のまま。
- G: 印なし。`KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1` → 終わった後、印が無い (`SAFE LAUNCH: quit normally; launch mark left no`)。次の起動は `no leftover state`。
- H: 1 回目は A と同じ。2 回目 = `wait` と `KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1` → 印が残る。macOS は、シートが出ている間、ふつうの終了を断る (`the normal quit returned without ending the app`) ので、終了の時に呼ぶ印の始末 (`endLaunchGuard`) をじかに呼び、印が残る事を見る (`ran the quit hook (endLaunchGuard) directly; launch mark left yes`)。
- I: 結果 2 件と、読めないファイル 1 つ (JSON でない `document.json`。名前の順でいちばん後ろ)。1 回目 = 初めの結果を読む直前に落ちる。2 回目 = `press-load` → 知らせの窓が、メインの窓の上に出て (`NOTICE: text kept yes; shown over the main window yes`)、その「Finder で表示」を押すと、見せようとしたファイルが、とっておいた読めないファイルで、知らせが消える (`NOTICE: pressed "…"; revealed 1 file(s) […]; notice closed yes`)。
- J: I と同じライブラリ。2 回目 = `press-set-aside` → 知らせが 2 つの段で、「Finder で表示」の並びに 2 つのファイルが入る。

- K: 結果 2 件と、読めないファイル 1 つ (名前の順でいちばん前)。1 回目 = その次の結果を読む直前に落ちる (読めないファイルは、落ちる前に `document.unreadable-…` にとっておかれる)。2 回目 = `press-load` → 前の回にとっておいたファイルが、知らせ (`unreadable 1`) と「Finder で表示」に入る。3 回目 = 何も付けない → もう入らない。アプリは、とっておいたファイルを、印 (`launch-state.json` の `setAside`) に書いておき、印が消えるまで引き継ぐ。

- L: 1 回目は A と同じ。2 回目 = `press-quit` (窓の「ききみみを終了」) → ふつうに終わり (終了コード 0。`SAFE LAUNCH: … quit without choosing` と `quit normally; launch mark left yes`)、印は残り (段階と ID もそのまま)、どのファイルも変わらない。3 回目 = `press-load` → 窓がまた出て、3 件を読む。
- M: 1 回目は A と同じ。2 回目 = `key-return` → 既定のボタンが押された事になり (`choice set-aside`)、2 件を読み、1 件をとっておく。
- N: 1 回目は A と同じ。2 回目 = `key-quit` → 「ききみみを終了」が押された事になり、ふつうに終わり、印は残る。

H は、ボタンを使わずに `NSApp.terminate` を呼ぶと、シートが出ている間は断られる、という今の作りの事実を見る場面として残してあります (利用者が終える道は、L・N の「ききみみを終了」と ⌘Q)。

環境変数 `KIKIMIMI_MONKEY_UI_LANGUAGE=<コード>` を付けると、アプリの画面の言語を変えて起こします (例: `de`。安全な起動の窓のボタンが、縦に並ぶ言語。報告の `buttons in a column`)。

2 つ目からの引数で、走らせる場面を選べます (例: `tools/monkey/run_safe_launch.sh "$TMPDIR/kikimimi-monkey" D E`)。

読み方: 場面ごとに `A: ok | run 1 exit 133, mark reading 1234ABCD | run 2 exit 0, loaded 2, set aside 1, mark none | …` の 1 行。思ったとおりでない時は `A: FAILED (<訳>) | …` で、道具は最後に 1 で終わる。回ごとの報告とログは `<作業フォルダ>/safe-launch/<日時>/` に在る (`A-2.report` など)。報告の `SAFE LAUNCH:` の行は、印が残っていたか (`no leftover state`・`the last launch did not finish (stage …, result …); choice …`) と、`loaded N result(s), set aside M (K by the choice)`、知らせの段の `notice: set aside by the choice yes|no, unreadable N, newer N; files for Show in Finder N` (読み込まずに開いた時は `notice: not loaded this time; …`)。自分でとっておいた 1 件は、読めなかった件数に数えず、知らせの別の段で言う。わざと落とす回 (A〜F・H〜N の 1 回目) は、`~/Library/Logs/DiagnosticReports/` に記録が 1 つずつ残り、窓の分け方の鍵が前と違う値で残る事が在ります (下の「後片付け」)。

## 手で確かめる (`manual_check.sh`)

機械では見られない事を、利用者が、1 つの命令と短い手順で確かめる道具です。エージェントは、利用者の OK が無ければ走らせません (窓を人が触る道具なので。OK が無くても走らせてよいのは、用意だけをする `prepare` だけ。OK を受けて、エージェントが画面を操作して確かめる時の注意は、下の節)。

確かめられる事: 安全な起動の窓 (4 つのボタンの文が切れていない)、本物のキーの Return で既定のボタンが選ばれる事、知らせの窓の「Finder で表示」で Finder が本当に開く事、「監査」のボタンにマウスを乗せると説明が出る事、「行を直す…」に改行を含む文を貼ると空白になる事、本物のキーの ⌘Q で「ききみみを終了」が選ばれ、印が残って、次の起動でまた窓が出る事。

```bash
make app
tools/monkey/manual_check.sh "$TMPDIR/kikimimi-monkey"          # 新しい一時のライブラリで起こす
tools/monkey/manual_check.sh "$TMPDIR/kikimimi-monkey" again    # 同じ一時のライブラリで、もう 1 度起こす (⌘Q の確かめ)
tools/monkey/manual_check.sh "$TMPDIR/kikimimi-monkey" prepare  # 一時のライブラリを作って中身を見せるだけ (起こさない)
```

- 確かめる手順は、道具が、アプリを起こす前に番号つきで印刷します。アプリは 600 秒 (10 分) で自分で終わります。
- 一時のライブラリ (`<作業フォルダ>/manual/<日時>/library`): ふつうの結果 2 件・訳の在る結果 1 件 (`real-audio`。音声つき)・読めないファイル 1 つ・「前の起動が、ふつうの結果の 2 件目を読んでいる途中で終わった」印 (`launch-state.json` を、じかに書く。わざと落とす起動は使わない)。消さずに残します。
- アプリは確認用の起動 (`--selftest-launch 600`、`KIKIMIMI_SAFE_LAUNCH_CHOICE=wait`・`KIKIMIMI_SELFTEST_REAL_FINDER=1`) で起こします。本物の設定には書かず、本物のライブラリは開きません。動いているききみみが在る時は、何もせずに終わります。
- アプリが終わった後に、報告の `SAFE LAUNCH:`・`NOTICE:` の行と、印が残っているかと、`REAL SETTINGS DIFF: N lines` を出します。違いが窓の分け方の鍵だけの時は、その鍵を前の値に戻して、もう 1 度比べた行を出します (ほかの鍵も違う時は、戻さずに、違いを出す)。設定の比べには `settings_key.py` を使います (読むだけ)。

### 画面を操作するエージェントが確かめる時 (利用者の OK が在る時だけ)

2026-12-01 に、利用者の OK を受けて、エージェントが画面を操作して確かめました。その時に分かった、見誤りやすい所:

- **写っていない窓が、マウスをさえぎる**: エージェントの画面写しには、許可していないアプリの窓が写りません。その窓がききみみの窓の上に重なっていると、下のボタンにマウスが届かず、説明 (`.help`) が出ません (クリックは届くので、気づきにくい)。**アプリを起こして、画面を操作し始めた後に** `swift tools/monkey/list_windows.swift` で窓の一覧を出し (Claude の窓は、画面を操作している間だけ出る。操作を始める前に出した一覧には無かった。2026-12-02 に、同じ見誤りをもう 1 度した)、「ききみみ」より上の行の窓と重なる所を避けます (ききみみの窓を、タイトルバーを持って動かす。動かしても、本物の設定の違いは 0 行でした)。
- **マウスは、少しずつ近づけて、少しずつ離す**: いっぺんに跳ばすと、説明が出ない事と、前の説明が画面に残ったままになる事が在りました。3〜4 回に分けて近づけ、4 秒待ち、離す時も 2〜3 回に分けます。残った時は、一覧の空いた所を 1 度クリックすると消えます。
- **説明が出ない時は、先に、出るはずの物で確かめる**: 同じ回で、近くのボタン (「履歴」など) に説明が出るかを見ます。出る物と出ない物が、場所で分かれる時は、窓の重なりを疑います。付け方 (`.help` の順など) を疑うのは、その後です。
- **ほかのアプリの窓が隠れる**: 画面を操作している間、許可していないアプリ (利用者が開いているブラウザなど) の窓は、隠される。始める前に、利用者に伝える。
- **字の長い言語で見る**: `KIKIMIMI_MONKEY_UI_LANGUAGE=de tools/monkey/manual_check.sh …` で、画面の言語を変えて起こせる。操作の列が印だけになる並びは、日本語では出ない (幅 880 pt でも、字つきの 2 行に収まる)。ドイツ語の幅 880 pt で、音声の在る結果を選ぶと出る。
- **送れないキー**: ⌘Q と貼り付けは、エージェントからは送れません (許可が要る)。終わらせる時は、メニューの「ききみみを終了」を使います。

## 守る事 (層 2〜4)

- アプリは、`--selftest-` で始まる引数 (か、窓を出さない道具の引数) と、一時のライブラリでだけ起こす。ふつうの起動はしない。利用者の本物のライブラリ・設定・モデルのフォルダに書かない。
- 動いているアプリが在る時は、道具はその場面を飛ばす (アプリを止めない)。飛ばした数は、終わりに `NOT TRIED: N …` の行で出す。ふだんは、飛ばした物を失敗に数えない (利用者がアプリを使っている時に、道具が邪魔をしない為)。環境変数 `KIKIMIMI_MONKEY_STRICT=1` を付けると、失敗に数える。CI は付けている (試していない物を「通った」にしない為。2026-12-07 に、CI で場面と種が全部飛ばされたのに、結果が success だった)。
- 道具は、前と後で `defaults read local.kikimimi.app` を比べ、`REAL SETTINGS DIFF: N lines` を出す。0 でない時は、変わった鍵の名前を `REAL SETTINGS DIFF KEY: …` の行で出し (値は出さない)、下の後片付けをする。

### 後片付け

アプリが落ちた回・道具が止めた回は、アプリ自身の「戻す」処理まで行かないので、macOS が書いた窓の分け方の鍵 (`NSSplitView Subview Frames main-AppWindow-1, SidebarNavigationSplitView`) が、前と違う値で残る事があります。
`diff <作業フォルダ>/defaults-before.txt <作業フォルダ>/defaults-after.txt` で違いを見て、**その鍵だけ**を、前の値に書き戻します (ほかの鍵が違っていたら、書き戻さずに報告する)。

```bash
defaults write local.kikimimi.app "NSSplitView Subview Frames main-AppWindow-1, SidebarNavigationSplitView" -array "<前の 1 行目>" "<前の 2 行目>"
```

落ちた回は、`~/Library/Logs/DiagnosticReports/` に `Kikimimi-<日時>.ips` が 1 つ残ります (落ちた場所が読める。消さなくてよい)。
わざと落とす回の後に、macOS の「予期しない理由で終了しました」の窓 (問題レポーター) が画面に残る事が在ります (2026-12-01 に、窓の一覧で見つけた。エージェントの画面写しには写らない)。道具は閉じません。利用者が閉じてかまいません。

## 見つけた後の手順 (直して、見張りにする)

1. **小さくする**: 落ちる・止まる入力を、いちばん小さい形にする (どの値が効いているか。長さは、どこから遅いか)。
2. **層 1 の試験にする**: その入力を `MonkeyPool` に足すか、`MonkeyTests` に試験を 1 つ足す。**直す前に、その試験が落ちる事を見る** (落ちない試験は、見張りにならない)。
3. **入口で直す**: 外から来る値 (保存ファイル・Web ページ・LLM の答え・引数) は、入ってくる所で 1 度だけ直す・断る。使う所ごとに守りを足さない (足し忘れる)。加えて、落ちた関数そのものも、変な値で落ちないようにする (二重の守り)。
4. **層 2・層 3 でも見る**: アプリで起きた事なら、その場面をもう 1 度走らせ、ふつうの結果になった事を見る。
5. **記録**: 何を入れて、何が起きて、どう直したかを `docs/HANDOFF-ARCHIVE.md` に書く。試して何も起きなかった物も、1 行で残す (次の人が、同じ所を試さずに済む)。

### 例 (2026-11-28)

- 入力: 保存ファイルの `"duration": 1e300`。起きた事: 横の一覧が長さを `mm:ss` にする所 (`TimeFormat.short` の `Int(…)`) で落ち、アプリが起動のたびに落ちる。
- 小さくする: `TimeFormat.short(1e300)` の 1 行で落ちる。`9.3e15` 秒から上が落ちる (ミリ秒にして `Int` に入らない)。
- 試験: `MonkeyPool.doubles` に端の値を置き、`testTimeFormatTakesAnySeconds` と `testExportTakesHostileSegments` が、直す前に `Fatal error` で止まる事を見た。
- 直し: 読み込んだ結果の時刻と長さを、入口で 1 度だけ、使える範囲に直す。`TimeFormat` も、範囲の外の値を端の値にしてから整数にする。
- アプリで見る: `tools/monkey/run_scenes.sh <作業フォルダ> huge-duration` が `exit 0 | LAUNCH SELFTEST OK` になる。
