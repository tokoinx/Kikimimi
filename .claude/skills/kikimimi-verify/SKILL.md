---
name: kikimimi-verify
description: ききみみの変更を確かめる手順 (ビルド → 試験 → アプリを作る → アプリの確認 → 出力・終了コード・絵の読み方)。Swift のコードや画面を変えた後、完了と報告する前に使う。指示ファイル・Skill・門の設定だけの変更には使わない。
---

# ききみみの変更を確かめる

決まり (Swift 6.0・末尾のカンマ・macOS 14・一覧の 4 つの決まり・push・命令の書き方・「完了」の条件) は `CLAUDE.md` に在る。ここには手順と読み方だけを書く。

## 1. どこまで行うか

- `Sources/KikimimiCore` や `Tests` だけを変えた → 2 の 1〜2 (ビルドと試験) まで。
- 画面 (`Sources/Kikimimi`) を変えた → 2 の 1〜4 (アプリの確認) まで。
- 結果の一覧 (`Sources/Kikimimi/Views/TranscriptListView.swift`・`TranscriptListSupport.swift` と、呼ぶ側と行の部品の `TranscriptDetailView.swift`) に触った → 必ず 3000 行のアプリの確認まで行い、4 の「重い」の読み方を見る。

## 2. 命令 (作業フォルダはプロジェクトの根。1 行に 1 命令)

1. `swift build`
2. `swift test` (Bash の timeout は 600000 にしておく)
3. `make app` (`build/Kikimimi.app` ができる)
4. `make check-ui` (ウインドウが開き、音が鳴る。数分かかるので run_in_background で走らせる)

- 4 が走らせる命令は `Makefile` の `check-ui` に在る。CI (`.github/workflows/build.yml` の「UI load self-test (3000 lines, …)」の段) と同じ確認。アプリは作らないので、先に 3 を行う。違いは 1 つ: CI は、「重い」(終了コード 5) の時だけ、もう 1 回だけ測り直し、2 回続けて「重い」の時に失敗にする (実行機が一時止まった時の跳ねのため。1 回目の SLOW の行は、警告として残る)。手元の `make check-ui` は測り直さない。
- `make` を通すので、アプリの終了コード N は `make: *** [check-ui] Error N` の行に出る (`make` 自身は 2 を返す)。この行が無く `make` が 0 で終われば、アプリの終了コードは 0。
- 結果の行は標準エラーへ、終わりにまとめて出る。途中では `UI LOAD (live): …` の行だけが出る。
- `--selftest-…` の時は、ふだんのライブラリに保存しない (確認は一時フォルダで行い、終わりに消す)。
- `--selftest-…` の時の画面の言語は、引数 `--ui-language <コード>` で決まる (無ければ日本語。設定は読まず・書かない)。下の「絵の見方」は日本語の画面の文で書いてある。ほかの言語の見た目 (字が切れていないか) を見る時は、`build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-ui-load 300 --audio Tests/Fixtures/mixed-en-ja.wav --ui-language de --screenshots <置き場>` のように、言語と絵の置き場を変えて走らせる (ドイツ語は語が長いので、切れを見つけやすい)。
- `make app` が `PCH was compiled with module cache path '…'` で失敗した時は、フォルダの名前が変わる前の release の成果物が残っている。`.build/arm64-apple-macosx/release` を、まだ無い別の名前へ `mv` でよけて (`rm -r` は門で拒まれる) から、もう一度 `make app`。よけた物を消すのは利用者に頼む。

## 3. 出力の読み方

`swift test`:
- 出力は長いので、終わりの 2 行だけを抜き出すとよい: `swift test 2>&1 | rg -A 1 "Test Suite 'All tests' (passed|failed)"`。終わりの `Test Suite 'All tests' passed at …` (失敗があれば `failed at`) と、その次の `Executed N tests, with M failures (0 unexpected) in …` を見る。件数 N と失敗 M をここから写す。
- そのさらに後に出る `✔ Test run with 0 tests passed …` は Swift Testing の分で、ここの試験は XCTest なので 0 件と出る。件数として写さない。

アプリの確認: `LIBRARY CHECK OK` (保存)・`PRACTICE CHECK OK` (練習。`--audio` の時だけ)・`CHAT CHECK OK` (チャットの窓。LLM もネットワークも使わない)・`UI LOAD OK` (終了コード 0 の時だけ、最後の行) の 4 つが出て、終了コードが 0 である事を見る。`ADAPTER MESSAGE CHECK OK` (設定の「追加学習」の、GGUF でない差分のお知らせ) と、`AUDIT FLOW CHECK OK` (監査の流れ。LLM の代わりを入れて、アプリの監査を、行を直して覚える → 提案 → 反映 → 自動の直し → LLM の段の後も直ったまま、まで通す。2026-11-26 に足した) も出る。`RETRANSLATE CHECK OK` (「〇〇で訳し直す」の道。LLM の代わりを入れて、訳の付いた確認用の結果を別の言語へ訳し直し、LLM が無い時は何も変わらない事・訳し直す前の版 (自動) が 1 つだけ残る事・訳が新しい言語になる事・「いちばん新しい版に上書き」の相手が自分で残した版のままである事を見る。段ごとに `RETRANSLATE: <段の名前>: ok (…)` か `FAILED (…)` の行が出る。2026-11-27 に足した) も出る。
2026-12-03 から、`LIBRARY SEARCH CHECK OK` (横断検索。当たりの数と、当たりを押した時に、その行が一覧に見えている事) と、`FILLER CHECK OK` (フィラーを隠す設定。行と書き出しから消え、保存した文は変わらない事) も出る。どちらも、落ちた時の終了コードは 7 (保存の確認と同じ)。
同じ日から、`OUTLINE CHECK OK` (要約とチャプター。身代わりの LLM で作る・保存・読み戻し・見出しを押した時に行が見えている事・失敗と中止で前の要約が残る事・300 章でも重くない事) も出る。落ちた時の終了コードは 7。行へ跳ぶ段 (`LIBRARY SEARCH`・`OUTLINE`) は、`tries N`・`rows shown A…B` (動かした回数と、いま出ている行の番号の幅) を、通った時も出す。
同じ日から、`REPLACE CHECK OK` (すべて置き換える。3000 行の結果で 250 行を置き換え、代入が 1 回・訳の消え方・元に戻す・覚えた組) と、`MARK CHECK OK` (ハイライト。行に出る・印の行だけ表示・保存と読み戻し・書き出し) も出る。落ちた時の終了コードは 7。
同じ日から、`ORGANIZE CHECK OK` (結果の名前の変更・フォルダ・タグ。保存・区切り・絞り込み・読み戻し、確認が変えた物を全部戻す事) も出る。落ちた時の終了コードは 7。
同じ日から、`ASK CHECK OK` (文字起こしへの質問。身代わりの LLM で、質問・保存と読み戻し・時刻を押した時に行が見えている事・「書かれていない」・読む順・途中の要点・中止で途中の答えが残る事・失敗の知らせ・削除・30 個の上限・書き出し、質問しても一覧の body が走らない事) も出る。落ちた時の終了コードは 7。
同じ日から、`MINUTES CHECK OK` (議事録の型。身代わりの LLM で、作る・保存と読み戻し・時刻を押した時に行が見えている事・「(なし)」・型を変えて作り直す・失敗と中止で前の議事録が残る事・書き出し、作っても一覧の body が塊ごとには走らない事) も出る。落ちた時の終了コードは 7。
2026-12-04 から、`SPEAKERS CHECK OK` (話者分離。本物の子プロセスを確認用の口で起こす (モデルは使わない): 3000 行に話者が付く・子プロセスが落ちてもアプリが残る・中止・手での操作・`speakers.json` からの分け直しで子プロセスを起こさない・保存と版・書き出し・話者の無い行が前と同じ) も出る。音声つきの確認が、再生の所だけ遅くて終了コード 5 になった時は、先に `afplay -v 0 -t 1 Tests/Fixtures/mixed-en-ja.wav` を走らせる (MacBook のふたが閉じていると、音の再生は 15 秒待って失敗する。`ioreg -r -k AppleClamshellState -d 4` で見られる)。
同じ日から、`MEETING CHECK OK` (オンライン会議の音。にせ物の 2 つの音で: 会議の録音に、2 つの音が合う時刻で入る・保存した WAV・Mac の音だけ・許可が無い時に始まらない・Mac の音が途中で止まってもマイクが続く・マイクだけの録音が前と同じ・時刻が別の時計の物でも、長い無音で埋めない。`MEETING:` の行は 9 つ) も出る。本物のマイクも、本物の画面収録も使わない (macOS の許可の窓は出ない)。
2026-12-05 から、`TARGET CHECK OK` (結果の画面の「訳す先」。にせ物の LLM で: 日本語の結果でボタンが押せず理由が出る・英語を選ぶとその結果だけが変わる・訳すと英語の訳が入る・訳の在る結果では確認が出る・最中は選べない。`TARGET:` の行は 7 つ。落ちた時の終了コードは、保存の確認と同じ 7 で、`TARGET CHECK FAILED: …` が出る) と、`VOICE CHECK OK` (チャットの声でのやりとり。にせ物のマイク・聞き取り・読み上げで: 聞き始める・黙ると送る・答えを文ごとに読む・また聞く・切になる条件・録音中は使えない。`VOICE:` の行は 10。落ちた時の終了コードは、チャットと同じ 9 で、`VOICE CHECK FAILED: …` が出る) も出る。本物のマイクも、本物の読み上げの音も使わない。OK の行は、全部で 19 個。確認の最中に、マウスが結果の一覧の上を通ると、行の描き直しの数を見る段 (ASK・OUTLINE・MINUTES) が落ちる事が在る (12-05 に 1 回。マウスを窓の外に置いて、もう 1 度走らせる)。
2026-12-07 から、`MODELS CHECK OK` (モデルの欄。にせ物の置き場で: ツールバーに文字起こし (「Whisper …」) と監査・翻訳の LLM の 2 つの欄・LLM の欄で選ぶと `llmModelID` だけが変わる・監査や翻訳の最中は押せない・幅 880 でも 2 つの欄がツールバーに残る・チャットの窓の欄は `chatLLMModelID` だけを変える・「同じ」に戻せる・設定の 2 つのタブが同じ名前。`MODELS:` の 9 行。落ちると終了コード 7) と、`AGENT CHECK OK` (頼んだ設定をすぐ変える。にせ物の LLM で: 確かめが yes なら押さずに変わる・「元に戻す」で戻る・no や読めない答えは押すのを待つ札・ページを読んだ後の会話は札と知らせ・読んだ回は札なし・切なら札で確かめも走らない・`chatAutoApply` とリサーチの鍵は断る・確かめの文は履歴に出ない。`AGENT:` の 9 行。落ちると終了コード 9) も出る。OK の行は、全部で 21 個。

| 終了コード | 意味 | 出力に出る文 |
|---|---|---|
| 0 | 成功 | `UI LOAD OK` |
| 1 | メインのウインドウが出ない | `UI LOAD FAILED: no main window after 20 s` |
| 3 | 終わらない (メインスレッドが止まった) | `UI LOAD FAILED: the self-test did not finish in … s` |
| 5 | 重い | `UI LOAD: SLOW (…)` |
| 6 | 1 行だけの再生が行の終わりで止まらない・続きから再生しない | `UI LOAD: LINE DID NOT STOP …`・`LINE STOPPED TOO EARLY …`・`LINE STOPPED AWAY FROM …`・`PLAY AFTER THE ROW DID NOT CONTINUE …` |
| 7 | 保存の確認に失敗 | `LIBRARY CHECK FAILED: …` |
| 8 | 練習の確認に失敗 | `PRACTICE CHECK FAILED: …` |
| 9 | チャットの確認に失敗 | `CHAT CHECK FAILED: <段の名前>` (段ごとに `CHAT CHECK: <段> ok` / `NG (…)` の行も出る) |

- 終了コードの数と順の元は `Sources/KikimimiCore/UILoadExit.swift`。この表や下の「5 > 6 > … の順」と合わない時は、`swift test` の `UILoadExitTests` が落ちる。
- 保存の確認 (LIBRARY CHECK) の各段は `LIBRARY: <段の名前>: ok (…)` か `FAILED (…)` の 1 行で出る。訳に関わる段 (2026-11-16 に足した):
  - `rows with edited and flagged translations`: 対訳のジョブに、直した行と要確認の行が両方在る (3000 行なら、それぞれ 125)。
  - `count rows that need review`: 「要確認 N」の数 (行を作る時に数えた物) と、結果の覚えの数が同じ。
  - `confirm a flagged translation through the model`: 「この訳でよい」で印が消え、覚えの出どころが `confirmed` になる (符号は残る)。
  - `the self-test does not use the real translation memory`: 確認用の起動は、利用者の本物の訳の記憶 (`translation-memory.json`) を読まず・書かない。
  - `edit a translation through the model` → `reuse a remembered translation without the LLM` → `restore the machine translation through the model`: 一時の記憶で、訳を直すと記憶が 1 件、記憶に在る文が LLM なしで入る (覚えが `memory`)、機械の訳に戻すと記憶が 0 件。
  - `count “this translation is fine” for the check` (256f8de で足した): 「この訳でよい」で、その印の検査 (数の抜け) の「この訳でよい」の数が 1 以上になり、覚えの判定が `confirmed` になる。
  - `a check stops after five “this translation is fine”` (同): 一時の記憶で「この訳でよい」を 5 回数えると、その検査が、その訳す先で止まる (止めた検査の一覧に 1 つ)。
  - `undo a stopped check` (同): [元に戻す] で、止めた検査が無くなり、保存した記憶の数も消える。
- 聞き取った文を直す段 (2026-11-22 に足した。訳の在る 1 行で、終わりに結果を直す前と同じに戻す):
  - `edit a line through the model`: 文が変わり、聞き取った文 (直す前の文) が記録に残る。
  - `editing a line removes its translation`: 直した行の訳が消える。
  - `reload an edited line with a fresh LibraryStore`: 新しい LibraryStore で読み直すと、結果と記録が同じ。
  - `the list row shows the edited line`: 一覧の行 (単言語・対訳) に聞き取った文が入り、行の「訳」が出る。
  - `restore the heard text through the model` → `the job is the same as before the line edit`: 戻すと文が元どおりで記録が無い。確認用に訳を置き直すと、結果が直す前と同じ。
  - `a bilingual row of two segments lists both` → `edit the second segment of a bilingual row through the model` → `restore the second segment and put the job back`: 確認用の結果には、いくつかの区間から成る訳のまとまりが無いので、確かめる間だけ 2 つの区間を 1 つの訳にする。行が 2 つの区間を持ち、2 つ目だけを直すと行の文が変わって印が出て、戻してまとまりを外すと結果が前と同じ。
  - 直した組を、学習した直しの台帳に覚えさせる段 (2026-11-22 に足した。台帳は、確かめる間だけ一時のファイル):
    - `learned corrections are on and have no file before the learning steps`: 学習した直しが入で、台帳の保存先が無い (確認用の起動は、本物の `learned-corrections.json` を読まず・書かない)。
    - `remember an edited pair in the learned corrections` → `saving the same pair again does not count it twice` → `restoring the heard text takes the pair back`: 1 語を「Kikimimi」に直して覚えさせると、台帳に 1 件・反映 1 回 (一時のファイルにも)。同じ組で保存し直しても 1 回のまま。戻すと 0 回。
    - `the job and the ledger are the same as before the learning steps`: 結果と台帳が、始める前と同じ。
  - `the self-test does not use the real learned corrections` (保存の確認の最後): 台帳の保存先が無く、本物の `learned-corrections.json` の有無・大きさ・更新の時刻が、保存の確認の前後で同じ。
- LLM が失敗した時の段 (2026-11-28 に足した。偽の LLM が、失敗 `decodeFailed(-1)` を投げる・答えを途中で切る・空の答えを返す): `AUDIT FLOW: LLM fails at once: …`・`LLM fails partway: …`・`LLM fails with a previous LLM audit: …`・`the LLM answer is cut off: …`、`RETRANSLATE: LLM fails while translating: …`・`the next translation with a working LLM finishes`・`a failed translate-again keeps the edited translation and its Edited mark`、`CHAT CHECK: an empty reply shows a notice`・`an LLM failure shows the error`・`a normal reply works after the failure`。どれも `ok` のはず。`FAILED`・`NG` なら、その確認の `… CHECK FAILED` の行と終了コード (7・9) になる。知らせの文・結果が変わっていない事・仕事が残っていない事を見ている。
- 知らせの文を見る 2 つの段 (`RETRANSLATE: without the LLM nothing changes and a message is shown`・`a notice that comes while the history sheet is shown is kept until it is read`。2026-11-29 に見方を変えた): 頼んだ直後に知らせが入り、待った後も残っていれば `message kept`。待つ間に消えていても、消える直前 (0.3 秒の内) に人の本物のキーかマウスがアプリに届いていれば、人が知らせの窓を閉じたとみて ok にし、`closed by a key press from a person during the check (keyCode 36)` のように書く (知らせの窓の「OK」は、Return とマウスで閉じる。Space・Esc では閉じなかった)。人の入力が無いのに消えた時は `message cleared with no input from a person (the app cleared it)` で FAILED になり、`RETRANSLATE: notice history: …` の行が続く (知らせが nil になった記録に、直前の人の入力が在れば `after a key press 0.00 s before (keyCode 36)` が付く)。
- `UI LOAD: note: N key press(es) and M mouse click(s) from a person reached the app during the self-test (the results can be affected)` (`UI LOAD OK` の前): 確認の間に、人の本物の入力がアプリに届いた数 (確認が自分で送るキーは数えない。打った文字は残さない)。0 の時は出ない。合否・終了コードは変えない。利用者が Mac を使っている時に出る事が在る。出たら、その行を報告する。
- 複数が失敗しても、返る終了コードは 1 つだけ (5 > 6 > 7 > 8 > 9 の順。`ADAPTER MESSAGE CHECK FAILED`・`AUDIT FLOW CHECK FAILED`・`RETRANSLATE CHECK FAILED` は 7 に入る)。終了コードが 5 でも、7 や 8 の失敗が隠れている事がある。`FAILED` の行を全部探す。
- 音を出せない Mac (ふつうの再生で位置が進まない・音声を開けない) では、`UI LOAD: no audio playback here (…)` と `PRACTICE: skipped (no audio playback here)` が出て、1 行の再生と練習の確認は飛ばされる。この時 `PRACTICE CHECK OK` は出ないが、終了コードは 0 になりうる。「練習の確認は走らなかった」と報告する。
- 絵を残せなくても終了コードは変わらない。`UI LOAD: screenshot failed …` の行で分かる。
- 狭い窓の絵 (21・22) を撮る時は、`UI LOAD: narrow window: asked 880, got <実際の横幅> (<絵の名前>)` の行が出る。実際の横幅が 880 より 1 pt を超えて広い時 (中身が窓を押し広げた時) は、`screenshot failed` の行も出る。この時も終了コードは変わらないので、行を見て報告する。
- 測りの行 (2026-11-27 に足した。どれも参考で、目安・「重い」・終了コードには入らない):
  - `UI LOAD: environment: …`: 走らせた Mac の macOS・コアの数・メモリ・画面の倍率。
  - `UI LOAD: append detail "<操作>" k of n: rows A -> B, crosses …, apply … ms, scrollTo calls …, idle after … ms, turns …, row inits …, row bodies …, longest wait before the next append … ms`: 文字起こし中の結果に区間を足す操作ごとの内わけ。`row bodies` が、その操作で作り直した行の数。
  - 3000 行・8000 行の確認の後に、参考の段が走る: `"burst (following, extra)"` 3 回 → 追いかけるのをやめて `"burst (not following)"` 3 回 → `"follow again after 900 rows"`。まとめは `UI LOAD: burst idle after: following median …, following extra median …, not following median …`。
  - `UI LOAD: tail catch-up: on|off (macOS 15 or later: …, KIKIMIMI_TAIL_STEPS: …); bursts caught up in steps k of n; total median … ms, max … ms; longest wait max … ms` (2026-11-28 に足した): 終わりを追いかけている時に 11 行以上がいっぺんに増えると、macOS 15 以降では、末尾へ 10 行ずつ動かして追いつく。`on` の時、追いかけ中の 300 行の回は、内わけの行に `catch-up steps 30, catch-up total … ms` が付き、**目安 (1.5 秒) と比べる値は、合わせた時間ではなく、その間のメインスレッドのいちばん長い待ち** になる。手元 (macOS 14) は `off` で、今までどおり。手元で小刻みの道を通す時は、確認の命令の前に `KIKIMIMI_TAIL_STEPS=1` を付ける (確認の最中だけ効く。`0` は、macOS 15 でも切る)。`UI LOAD: tail catch-up stop check: as expected: …` は、追いつく途中で追いかけをやめると止まる事の確認 (参考。`on` の時だけ走る)。
  - `UI LOAD: reference (not compared with any limit): …` (2026-11-29 に足した。いちばん後ろの段): 小刻みに追いつかない道の重さ。`To the end from the top` (一覧の頭から「末尾へ」と同じ道で跳ぶ)、`burst of 700 / 2000 while following` (600 行より多くいっぺんに増える)。見るのは `longest wait` (メインがいちばん長く止まった長さ) と `row bodies`。目安と比べず、合否にも入らない。終わりに `tail jumps took … s` (この段が延ばした時間)。
  - 300 行の回の内わけの行の終わりの `counted X ms (idle|longest wait|longest wait during the catch-up)` (2026-11-28 に足した) は、目安と比べる値と、その元。`idle` = 足してから、メインが空くまでの時間。`longest wait` = その回の始めから、次に足すまでの、メインスレッドのいちばん長い待ち (空いた後に来た重い仕事も、ここに入る)。値は、この 2 つの長いほう。`longest wait during the catch-up` = 小刻みに追いついた回の、いちばん長い待ち。
  - `UI LOAD: note: "burst" k of n at N rows built M row bodies (…)`: 300 行をいっぺんに足した 1 回で、行の body を 100 以上作った時だけ出る。GitHub の Mac (macOS 15) の 8000 行で時々出る (この回が長いと、8000 行の `UI LOAD: SLOW` になる)。手元 (macOS 14) では出ていない。出たら、行の数・body の数・待ちを報告する。調べた事は `docs/HANDOFF-ARCHIVE.md` の 2026-11-27・11-28。
- `REAL SETTINGS:` の行 (`UI LOAD OK`・`LAUNCH SELFTEST OK` の直前): 確認の始めに取った本物の設定の写しと比べ、macOS が確認のあいだに書いた鍵 (ウインドウの位置・大きさ、左の一覧の幅など) を元に戻した結果。`unchanged` は戻す物が無かった事、`put back N keys the system wrote …: <鍵>` は戻した鍵 (どちらも、ふつうの事)。
- `REAL SETTINGS: APP SETTINGS CHANGED DURING THE SELF-TEST (put back): <鍵>` は、アプリの設定 (`SettingKey`) が確認のあいだに書かれた印 (確認用の起動はアプリの設定を書かない決まりが破れている)。元には戻してあり、終了コードは変わらないが、必ず報告し、書いた所を探す。

## 4. 「重い」(SLOW) の読み方

- 目安を超えた物は 1 つにつき 1 行、`UI LOAD: SLOW ("<操作の名前>" p95 … ms >= … ms)` や `max … ms >= … ms` の形で出る。どの値がどの目安を超えたかは、この行の中に在る。目安の値は `Sources/Kikimimi/UILoadLimits.swift` の `Limits`、比べ方は `Sources/Kikimimi/UILoadRun+Measure.swift` の `limitFailures()`。
- 操作ごとの値は `UI LOAD: action "<名前>": n …, median …, p95 …, max …` の行。`n < 20: p95 not checked` と付いた操作は最大だけを比べている。
- 一覧に関わる値: ジョブを選ぶ操作 (`select finished job …`・`select running job`) と再生位置を遠くへ動かす操作 (`jump …`) には `UI LOAD: rows built "<名前>": inits …; bodies …` の行が出る。比べるのは bodies (行の body が動いた数) で、目安は `Limits.selectRowsBuiltMax`。inits は一覧が終わりへ飛ぶと数千になってよく、比べない。bodies が数千なら、一覧が見える分だけを並べていない (CLAUDE.md の一覧の決まりを破った時の形)。
- `UI LOAD: rows built during the measured part: inits …, bodies …` は測った間すべての合計で、目安 (1 回あたり) と比べない。合計が目安の数を超えていても `SLOW` にはならない。
- そのすぐ後の `UI LOAD: row bodies by phase: …`・`row inits by phase: …`・`row bodies by action: …`・`row inits by action: …` は、上の合計の内わけ (段階ごと・操作ごと。終わりの `outside …` は、名前の付いた分を引いた残り)。操作が重なった時は、後から始まった操作に入れている。どの目安とも比べない。
- `UI LOAD: list bodies by action: …` は、一覧そのもの (`TranscriptListView`) の body が動いた回数の、操作ごとの内わけ (2026-11-27 に足した)。
- 一覧の決まり 4 を、回数で見る (2026-11-27 に足した): `time tick`・`current row changes`・`notes edit` (メモを 20 回書き換える)・`practice dictation typing` (練習の書き取りの欄を 20 回書き換える) の 4 つの操作で、一覧の body が 1 回でも動くと `UI LOAD: SLOW ("<操作>" re-ran the list (list bodies N, row inits …, row bodies …; list bodies must be 0): the list body reads …)`、行を作り直すと `UI LOAD: SLOW ("<操作>" rebuilt rows (…))` が出て、終了コード 5 になる。時間ではなく回数なので、測り直しても同じ行が出る。この行が出たら、一覧の body か行が、再生位置・メモ・練習を読んでいる所を探す (別のファイルの関数を通して読む形は、`TranscriptListRulesTests` は見逃すが、ここで止まる)。
- `UI LOAD: row hover changes N (the mouse pointer was inside the main window at k of 9 checks +++…; the app was active at k +++…, the main window was key at k +++…)` は、マウスが行に載った・行から出た回数と、測る部分の始め・各段階の始めと終わり (9 回) で、マウスがウインドウの枠の中に在ったか・アプリが前面 (active) だったか・メインのウインドウがキーだったか (`+` = そうだった、`-` = 違った)。
- **bodies の合計は、「アプリが前面でない」と「マウスが一覧の行の上に在る」の 2 つが重なった時に、高い山になる** (2026-11-22 に手元で確かめた。3000 行・音声つきの 6 回)。前面でなく (`the app was active at 0 ---------`)、`row hover changes` が 113・119 の回は 924・926。前面で、87 の回は 648。前面でなくても、0 の回は 579。差は、どれも `outside the measured actions`・`outside the phases` に出る (測った操作の中の数と、操作ごとの時間は変わらない)。裏の命令から起こした確認用のアプリは、何も触らないと前面にならなかった (この日の 13 回とも)。**合計を前の回と比べる時は、先に、この行の `row hover changes` と `active` を見る** (確認の間、マウスを一覧の上に置かなければ、低い山にそろう)。前面でない時に、マウスが載るたびの描き直しが、なぜ 3 倍ほどになるのかは、調べていない。
- `UI LOAD: samples "<名前>": …` は測った順の値。初めの 1 回だけが遅いのか、毎回遅いのかを見分ける。
- `UI LOAD: stall 1..5` は長かった待ちと、その直前の操作。どの操作が重いかの手がかり。

## 5. 絵の見方 (`build/ui-shots`)

各絵は 1200 x 800 pt のウインドウ (タイトルバーつき。Retina の Mac では 2400x1600 画素)。08・11・12・13・19・20・28・29 はシートそのものを撮るので小さく、ウインドウは写らない。21・22 は、窓の横幅をいちばん狭い 880 pt にして撮る (880 x 800 pt。撮った後、窓は元の大きさに戻る)。出力の `UI LOAD: screenshot <名前>.png <幅>x<高さ> (…)` の行で、できたかが分かる。

| 絵 | 写っているべき物 |
|---|---|
| `01-finished-bilingual.png` | 終わったジョブ (英語と日本語の対訳)、一覧の始め |
| `02-line-playing.png` | 同じジョブで、4 行目を 1 行だけ再生している色と止める印 |
| `03-finished-plain.png` | 終わったジョブ (日本語だけ)、一覧の始め |
| `04-running-job.png` | 文字起こし中のジョブ、一覧の終わりと進み具合 |
| `05-running-scrolled-up.png` | 同じジョブを 15 行ほど上へ動かし、右下に「末尾へ」が出ている |
| `06-auto-mixed-notice.png` | 自動で「日本語＋英語」にしたジョブの案内と「…だけでやり直す」、英語の行の「訳」 |
| `07-notes-pane.png` | メモの欄 (引用した行を 1 つ含むメモ) |
| `08-history-sheet.png` | 履歴の画面 (版が 3 つ以上、1 つは自動で残したもの) |
| `09-practice-hidden.png` | 英語の原文が灰色の帯で隠れ、目のボタンで 1 行だけ見えている。「練習」のボタンに色 |
| `10-dictation.png` | 下に書き取りの欄。答え合わせで 1 語が赤の取り消し線、1 語が抜け (`[…]`)、右に「n / m 語」 |
| `11-delete-confirm.png` | ゴミ箱に入れるかの確認の画面 (07・08 の後に撮る)。「ゴミ箱に入れるもの」に保存のフォルダのパス、「残るもの」に元の音声ファイルのパス、「キャンセル」と「ゴミ箱に入れる」 |
| `12-translation-edit.png` | 訳を直す画面 (直した訳の行を開いたところ。08 の後、11 の前に撮る)。機械の訳と「機械の訳に戻す」 |
| `13-translation-check.png` | 要確認の行を開いた、訳を直す画面。上に理由の行と「この訳でよい」 |
| `19-line-edit.png` | 行を直す画面 (13 の後、11 の前に撮る。直した後に訳し直した形の行を開いたところ)。題「この行を直す」、「聞き取った文」の下に元の文、入力の欄に、初めの 5 字以上の語を「Kikimimi」に置き換えた文、その下に「この直しを覚える」(入) と 2 つの欄 (聞き間違えた語 → Kikimimi)、説明の 1 行、訳が消える注意の 1 行、「聞き取った文に戻す」「キャンセル」「保存」 (保存は押せない形) |
| `20-line-edit-two-segments.png` | 2 つの区間から成る対訳の行の、行を直す画面 (19 の後に撮る。2 つ目の区間を直して訳し直した形)。区間ごとに青い時刻と入力欄、2 つ目の区間だけに「聞き取った文」と元の文、入力欄の末尾が「（確認用に直した）」。訳が消える注意の 1 行と「聞き取った文に戻す」 |
| `21-narrow-bilingual.png` | 横 880 pt の窓 (06 の後に撮る)。終わった対訳のジョブ。2 段目のボタン (やり直す・履歴・監査・残りを翻訳・コピー・書き出す) とチェック (時刻・対訳・メモ) が全部見え、窓の外へ出た物・重なった物が無い。ツールバーの右端は `>>` (入りきらない項目のメニュー) でよい |
| `22-narrow-notes.png` | 横 880 pt の窓で、メモの欄を開いたところ。一覧は 360 pt ほどで、行は縦に長い。訳の列の見出しは、名前 (「日本語訳」) と「要確認 N」が縦に 2 段で、名前が 1 字ずつ折れていない |

| `14-chat-empty.png` | チャットの窓 (480 x 640 pt)。上に灰色の「リサーチ … 切」の帯と「入れる…」、空の案内と例のボタン 3 つ、下に入力の欄と小さな 1 行 |
| `15-chat-research-confirm.png` | リサーチの確認のシート (シートそのもの)。題「自己責任で、リサーチを入れますか？」、Prompt Injection の説明、「キャンセル」(既定) と「自己責任で入れる」 |
| `16-chat-research-on.png` | チャットの窓の上の帯が橙色の「リサーチが入っています (自己責任)…」と「切る」 |
| `17-chat-proposal.png` | 答えの下の札「無音を飛ばす (VAD): オン → オフ」と「変える」「キャンセル」 |
| `18-chat-unavailable.png` | 同じ答えの札 2 枚。1 枚目「無音を飛ばす (VAD): オフ → オン」に「変える」「キャンセル」、2 枚目 (自動でやり直す) は「変える」が無く、理由「先に「無音を飛ばす (VAD)」をオンにしてください。」と「キャンセル」 |
| `23-audit-unread-note.png` | メインの窓。AUDIT FLOW の、答えが切れた結果 (「Audit flow check E (self-test)」) を選んだところ。進み具合の所に、知らせ「LLM の答えを 2 か所で読めなかったため、そこの問題を見落としたかもしれません。」 |
| `24-translate-failed-note.png` | メインの窓。RETRANSLATE の、訳せなかった結果 (「Translate failure check (self-test)」) を選んだところ。知らせ「翻訳できませんでした: …」(`-1` を含む) |
| `25-chat-empty-answer.png` | チャットの窓。終わりの発言「Hello」の下に、知らせ「LLM の答えが空でした。」 |
| `26-chat-cut-off.png` | チャットの窓。終わりの答え「The first step is」の下に、知らせ「答えが、終わる前に切れました。」 |
| `27-paused-while-chat-answers.png` | メインの窓。選んでいる結果の後の仕事が進んでいる事にし、チャットを「答えている」にしたところ。左の一覧の行と、進み具合の所の文が「チャットが答えている間、止めています」(進み具合の棒は 4 割ほど) |
| `28-safe-launch-prompt.png` | 前の起動が終わりまで行かなかった時の窓 (シートだけを撮る。読んでいる途中だった結果が分かる形)。題「前回、ききみみは起動の途中で終わりました」、本文、「読み込まずに開く」「保存した結果を読み込む」「その結果をとっておいて、読み込む」(既定。青) が切れずに並ぶ |
| `29-line-edit-refused.png` | 「この行を直す」のシートで、上限 (1 万字) を超える文を入れて断られた後 (シートだけを撮る)。入力の欄は元の文のまま、欄のすぐ下に、小さい薄い字で「この欄は 10,000 字までなので、入力した分は入っていません。」|
| `30-library-search.png` | メインの窓。左の列の上の検索の欄に「グラフ」、その下に、結果ごとの見出し (結果の名前と「N 件」) と、当たりの行 (時刻と、切り出した文。「グラフ」に黄色)。下の「音声・動画のファイルを…」の案内と重なっていない。右は、3000 行の対訳の結果 |
| `31-outline-pane.png` | メインの窓。チェック「要約」が入。右の欄の題「要約」、その下に「要点」(3 行)、「チャプター」(青い時刻と太字の見出し 6 つ、その下に薄い点つきの要点)。欄の下に「Qwen3.5 4B で作成 · 日付」と、ボタン「作り直す」「コピー」。左の一覧の行は、欠けていない |
| `32-replace-sheet.png` | 「すべて置き換える」のシート (シートだけを撮る)。「探す語」に caching、「置き換える語」に buffering、チェック「大文字と小文字を区別する」、太字の「250 行の中に 250 か所」、その下の枠に、青い時刻・薄い字の前の文 (caching に黄色)・矢印の後ろに後の文。下に、訳が消える注記、チェック「この直しを覚える caching → buffering」、ボタン「キャンセル」「置き換える」 |
| `33-highlights.png` | メインの窓。3000 行の対訳の結果。00:02 の行の左の端に黄色、00:05 に緑、00:10 に青の、縦の色の帯。行の文と訳の位置は、ほかの行と同じ。検索の欄の右に「…」のボタン |
| `34-folders-tags.png` | メインの窓。左の一覧に、フォルダの無い結果 2 つ、その下に小さい見出し「会議」と結果 1 つ (2 行目の終わりに `#会議`)、見出し「授業」と選ばれた結果 1 つ (2 行目の終わりに `#English #復習`。状態の文は「…」で切れてよい)。検索の欄の右にタグのボタン |
| `35-rename-sheet.png` | 名前を変えるシート (シートだけを撮る)。題「名前を変える」、今の名前が入って全部が選ばれた欄、ボタン「キャンセル」「OK」。欄とボタンの間の 1 行は、空いている (知らせの文が出る所) |
| `36-ask-answer.png` | メインの窓 (3000 行の結果)。右の欄の上に切り替え「要約 | 質問」(質問が選ばれている)、その下に答え 2 つ: 太字の質問、要点 2 つ (それぞれの下に青い時刻のボタン)、小さい字のモデルと日時 (2 行に折り返してよい)、「コピー」「削除」。欄の下に、入力の欄と「送る」、小さい字の注意 2 行 |
| `37-ask-not-found.png` | 36 と同じ窓で、答えが 3 つ。3 つ目は、質問の下に「文字起こしには書かれていないようです。」の 1 行 (時刻のボタンは無い) |
| `38-ask-reading.png` | 360 行の結果 (音声が無いので、再生の帯は出ない)。右の欄に、太字の質問、その下に、回る印・「読んでいます 1/3」・右端に「中止」、その下に、見つかった要点 1 つと青い時刻 `12:00` |
| `39-minutes-meeting.png` | メインの窓 (3000 行の結果)。右の欄の切り替えは「要約 | 質問 | 議事録」(議事録が選ばれている)。その下に「議事録: 会議」、太字の見出し 4 つ (決まったこと・宿題 (誰が・何を・いつまでに)・話し合ったこと・決まらなかったこと・次回へ)、見出しの下に項目と青い時刻。最後の見出しの下は、薄い字の「(なし)」。欄の下に、小さい字のモデルと日時、「議事録の型」の選び・「作り直す」・「コピー」、注意の 2 行 |
| `40-minutes-empty.png` | 39 と同じ窓で、議事録がまだ無い時。「議事録」の見出し、説明の 2 行、「議事録の型」の選び (会議) と「議事録を作る」 |
| `41-speakers-rows.png` | メインの窓 (3000 行の結果)。どの行にも、時刻の次に、小さい色つきの話者の名前 (橙の「話者 1」と、緑の「Bo (guest)」)。名前の長さが違っても、文の頭は、どの行も同じ位置に揃う。再生の下に、話者分離の知らせは出ていない |
| `42-speakers-sheet.png` | シート「話者を分ける」。説明の 2 行、「モデルは入っています。」、使用条件の小さい字、話者の一覧 3 行 (色の点・名前の欄 (話者 1・Bo (guest)・話者 3)・行の数・「…にまとめる」)、「話者の数」の選び、注意の 1 行、下に「話者の印を全部消す」「閉じる」「話者の数を変える」 |
| `43-speakers-model.png` | 同じシートで、モデルが無い時。「話者分離のモデルが入っていません。」と「取得 (約 13 MB)」のボタン、橙の「先に、話者分離のモデルを取得してください。」、「始める」は押せない |
| `44-meeting-recording.png` | メインの窓。まん中に、赤い点と「マイクとこの Mac の音を録音中」、その下に小さい字の「相手の同意を得てから録ってください。」、大きい時間、緑のレベルの帯、プレビューの欄、赤い「停止して文字起こし」。ツールバーの録音ボタンは、赤い停止の形 |
| `45-meeting-permission.png` | お知らせの窓。「ききみみに、この Mac の音を録る許可がありません。…」の文と、「OK」「システム設定を開く」の 2 つのボタン |
| `46-voice-listening.png` | チャットの窓。入力欄の上に、うすい青の帯: 波の印・レベルの帯・「聞いています…」・右に「送る」「やめる」。入力欄には打ちかけの字 (half-typed) が残り、マイクのボタンが青い |
| `47-voice-speaking.png` | チャットの窓。利用者の発言 (How do I turn the switch on?) と答えの吹き出し、設定の札。入力欄の上の帯は、スピーカーの印・「答えを読み上げています…」・右に「読み上げを止める」「やめる」 |
| `48-target-nothing-to-translate.png` | メインの窓。日本語だけの 3 行の結果。操作の列に「訳す先: 日本語」のメニューと、灰色で押せない「日本語に翻訳」。その下に右寄せの小さい字「この結果は日本語なので、訳す所がありません。訳す先を変えると訳せます。」。行に「訳」は無い |
| `49-target-chosen.png` | メインの窓。同じ結果が対訳で出ている: 見出しは「原文 (日本語)」と「英語訳」、右の列に英語の訳が 3 行。操作の列は「訳す先: 英語」と、灰色の「英語に翻訳」(全部訳し終えたため)。「対訳」のチェックが入 |
| `50-toolbar-model-pickers.png` | メインの窓 (幅 1200)。ツールバーに、話す言語・小さい字の「文字起こし」と「Whisper Large v3 Turbo」・緑の印・小さい字の「監査・翻訳」と「Qwen3.5 4B (…」。チャットと録音のボタンも見えている |
| `51-chat-agent-applied.png` | チャットの窓。答えの下の札に「無音を飛ばす (VAD): オン → オフ」、緑の「変えました」と「元に戻す」のボタン。入力の欄の下に「チャット」の欄 (「監査・翻訳と同じ (Qwen3.5 4B)」) と、「頼んだ設定をすぐ変える」のチェック |
| `52-settings-llm-tab.png` | 設定の「監査・翻訳」のタブ。「監査・翻訳の LLM」と「チャットの LLM」の 2 つの Picker、灰色の説明 2 行、「頼んだ設定をすぐ変える」の切り替え、その下に LLM の一覧 |

- 12・13 のシートには、23f94f8 (U5) から、下に訳語の 1 行「語を、いつもこう訳す (任意)」が在る (シートのコードでは、いつも出す)。

- 変えた画面に関わる絵を Read で開いて見る。絵の場面ごとの注意 (`… may show no playing tint` など) が出力に在れば、その絵は特に見る。
- 絵に写らない画面 (設定の画面など) を、手で触って確かめる時: ふつうに起動しない (触った設定が、本物の設定に書かれる)。確認用の起動 `build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-launch 60` を使う (本物の設定に書かない。60 秒で自分で終わる。上限は 600 秒。2026-11-29 に 60 から上げた)。値を入れた状態から始めたい時は、`-鍵 値` の引数で渡す (例: `-initialPrompt "…"`。その起動のあいだだけ効く)。入・切の設定は、`-鍵 NO` では切り替わらない (文字列として入り、決まりの値になる)。`-useLedger '<false/>'` のように、真偽の形で渡す (2026-11-24 に、この形で切になる事を画面で見た)。ライブラリとモデルの置き場は、`KIKIMIMI_LIBRARY_DIR`・`KIKIMIMI_MODELS_DIR` で一時フォルダにする。終わったら、`defaults read local.kikimimi.app` の前と後の違いが 0 行である事を見る (2026-11-22、設定の欄の 400 字の上限を、この形で確かめた)。確認用の起動は、macOS が自分で書いた物 (ウインドウの位置・大きさなど) を、終わりに元に戻す。戻した鍵は、出力の `REAL SETTINGS:` の行に出る (`--report <ファイル>` を付けると、ファイルにも残る)。
- 行の画面 (右クリックのメニュー・行の印・直す画面など) を、手で触って確かめる時: 上の確認用の起動は、ライブラリを読まない。**一時フォルダに写した結果を見せたい時は、`KIKIMIMI_LIBRARY_DIR=<一時フォルダ>` を付けて `--selftest-launch 60` で起こす** (ほかの確認用の引数を付けない。その場所を開いて、そこへ保存する。本物の置き場を指している時は、開かない)。順を守る: (1) 確認用の起動を裏で始める → (2) `pgrep -lf "Kikimimi.app/Contents/MacOS/Kikimimi"` で、動いている物が 1 つで、引数に `--selftest-launch` が在る事を見る → (3) それから `open_application` を呼ぶ → (4) 最初の絵で、横の一覧が一時フォルダの結果である事を見てから、触る。**(1) と (3) を同時に送らない**: 起動がまだ動き出していないと、`open_application` が、ききみみをふつうの形で起こし、本物のライブラリが開く (2026-11-22 に、実際に起きた)。引数の無い ききみみ が動いていたら、触らずに、利用者に伝える。終わったら、設定の前後の違いが 0 行である事と、`find "$HOME/Library/Application Support/Kikimimi" -newer <始める前に作ったファイル> -not -type d` が 0 個である事を見る。

- 開いた後の画面を、でたらめな順に触る確認 `--selftest-monkey` (2026-11-29 に足した。手元だけ、CI には無い): `tools/monkey/run_monkey.sh "$TMPDIR/kikimimi-monkey" [種 ...]` で走らせる (変な保存ファイルの一時のライブラリで、種ごとに 300 回。使い方は `tools/monkey/README.md` の「層 4」)。終了コード: 0 = `MONKEY OK (…)`、2 = 一時のライブラリ (`KIKIMIMI_LIBRARY_DIR`) が無い・本物の置き場を指す・引数が数でない (始めない)、3 = `MONKEY FAILED: stuck at step N: …` (メインスレッドが 20 秒止まった・1 つの操作が 60 秒終わらない)、10 = `MONKEY FAILED: <訳> at step N: …` (いつも成り立つ事が破れた)。落ちた時 (133 など) は、足あとの最後の `MONKEY: step N …` の行が、落ちた操作。
- 安全な起動 (2026-11-29 に足した): `--selftest-launch` に一時のライブラリを渡すと、報告の `LAUNCH SELFTEST OK` の前に `SAFE LAUNCH:` の行が出る: `no leftover state` (前の起動の印が無い) か `the last launch did not finish (stage reading|showing|unknown, result <ID>|unknown); choice load|skip|set-aside`、続けて `loaded N result(s), set aside M (K by the choice)` と、知らせの段の `notice: …` の行。ライブラリを渡さない時は `SAFE LAUNCH: not used (no library folder in this launch)`。確認用の起動は、前の起動が終わりまで行かなかった時の窓で待たず、`KIKIMIMI_SAFE_LAUNCH_CHOICE` (`load`・`skip`・`set-aside`。無ければ `load`) で選んだ事にする。わざと落ちる口: `KIKIMIMI_SELFTEST_CRASH_ON_READ=<結果の ID>`・`KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD=1` (どれも、確認用の起動の時だけ効く)。3 つの場面は `tools/monkey/run_safe_launch.sh "$TMPDIR/kikimimi-monkey"` で走らせる (使い方は `tools/monkey/README.md` の「安全な起動を確かめる」)。
  本物の窓を出して機械に押させる形 (`KIKIMIMI_SAFE_LAUNCH_CHOICE`): `press-default`・`press-load`・`press-skip`・`press-set-aside`・`press-quit` (窓の「ききみみを終了」。印は残る)・`key-return`・`key-quit` (アプリの中で作った Return・⌘Q のキーの出来事を窓へ送る。利用者のキーは作らない)・`wait` (押さずに待つ。終了を呼ぶのは `KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1` の時だけで、無ければ人が選ぶのを待つ)。`KIKIMIMI_SELFTEST_REAL_FINDER=1` は、確認用の起動でも、知らせの窓の「Finder で表示」で本物の Finder を開く (人が手で確かめる時だけ。`tools/monkey/manual_check.sh` が使う。**エージェントは使わない**)。安全な起動の窓のボタンは 4 つ (結果が分からない時は 3 つ): いちばん前 (横なら左、縦なら上) が「ききみみを終了」(⌘Q)、その後ろが `SafeLaunchPrompt.choices` の順。
  「監査」のボタンの説明 (マウスを乗せると出る文) は、機械からは読めない (2026-11-29: マウスが動いた事を窓へ送ると説明の窓 `NSToolTipPanel` は出るが、字は公開されていない view が描き、文を取り出せない)。人が `tools/monkey/manual_check.sh` で見る。

## 6. 手元では見ない事 (CI だけが見る)

- 起動の確認 (`--selftest-launch` の 7 通り: シェルから・open で・reopen で・メニューで・何度か強制終了した後・ウインドウの復元 (参考)・ウインドウの無い写しが動いている時の open。ほかに「確認用の実行中の起動」の段)。
- `--selftest-llm`、`--selftest-whisper`。`--selftest-llm` の `audit: N findings, … s, unread M` の `unread` は、LLM の答えを読めなかった所の数 (ふつうは 0。0 でなければ、その行を報告する)。`LLM FAILURE: <名前>: ok|NG (…)` の 6 行 (2026-11-28 に足した) は、本物のエンジンで失敗を起こした確かめ: 途中で切れたモデル・モデルでないファイル・壊れた差分 (と、差分なしでの読み直し)・文脈より長い依頼・途中の中止。どれかが NG なら `SELFTEST FAILED`・終了コード 1。手元で走らせる時は `build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-llm <モデル.gguf>` (本物のモデルは、読むだけ)。`--selftest-whisper` は、`WHISPER: live segments: n … over … s; most within 0.25 s …, 0.5 s …, 1.0 s …, 3.0 s …; longest gap … s` の行も出す (文字起こしの途中の区間が、その幅の時間の中に、多くていくつ届いたか。参考で、OK・FAILED と終了コードには入らない)。
- `--selftest-chat` (本物の LLM でチャットの答えを測る。手元で走らせるなら `make check-chat LLM=<モデル.gguf>`。`CHAT STREAM OK` (出している途中の文が 2 回以上届き、最後の文が答えと同じ) と、`CHAT FINISH: a tiny limit is reported as cut off: ok`・`CHAT FINISH: a normal answer is reported as complete: ok` (2026-11-28 に足した。答えが長さの上限で切れた事を、エンジンが返すか) の 3 つが揃って、終了コード 0。`CHAT EVAL: <id> ok|NG | <期待> | <答えの始め>` の 20 行 (2026-12-07 に 16 から 20 に) と `CHAT EVAL: N/20`、`CHAT INTENT: <id> ok|NG | expected yes|no | <答え>` の 20 行と `CHAT INTENT: N/20` (「頼んでいるか」の確かめ)、`CHAT AUTO: applied a/b, wrongly applied c/d` (頼みをすぐ当てる数と、頼んでいないのに当てる数) は参考で、点では落とさない。`--report <ファイル>` で同じ行をファイルにも書く)。`RETRANSLATE (real LLM): … ok|NG (…)` (2026-11-29 に足した) は、「〇〇で訳し直す」を同じ本物のエンジンで AppModel の道に通した確かめ (一時のライブラリ。自動の版 1 つ・4 行とも新しい訳・訳の言語 fr)。NG なら終了コード 1。`--selftest-llm` の `LLM AUDIT LEDGER: … ok|NG (…)` (2026-11-29 に足した) は、一時の台帳の自動の直しが、本物の LLM の監査の後も文と記録に残るかの確かめ。NG なら `SELFTEST FAILED`。
- `--selftest-llm-queue` (本物の `LLMService` を通して、監査・翻訳の最中にチャットが割り込めるかを見る。手元で走らせるなら `make check-llm-queue LLM=<モデル.gguf>`。割り込みあり・なしで訳と監査の結果が同じ、最中に通った割り込みが 1 つ以上、中止した割り込みが監査・翻訳を止めない、で `LLM QUEUE OK`・終了コード 0。通らない時は `LLM QUEUE FAILED: 理由`・終了コード 1)。LLM の順番待ち (`LLMService.swift`・`LLMInterrupts.swift`) を変えた時は、手元でも走らせる。
- 8000 行のアプリの確認 (参考。失敗にしない)。
- Xcode 16.2 と 26.3 の両方でのビルド (手元の Xcode は 1 つ)。
- macOS 14 の実機での動作は、利用者の Mac でだけ見られる (CI にも無い)。

push の後の build は、`tools/ci-watch/watch-build.sh <run の ID>` で待てる (裏で走らせる。使い方は `tools/ci-watch/README.md`)。列が「取り消し (cancelled) で、ランナーの名前が空」の時は、GitHub の Mac が付かなかっただけで、コードの失敗ではない。この道具は、走らせ直す命令 (`gh run rerun <run の ID> --repo tokoinx/Kikimimi --failed`) を出すだけで、自分では走らせ直さない (2026-11-28 に変えた。確認の出る命令を、台本で包まないため)。出た命令を、そのまま打つ (門の確認が出る)。失敗 (failure) の列の時は、命令を出さないので、ログを読む。

## 7. 報告に入れる物

- 走らせた命令 (全文)。
- `swift test` の件数と失敗の数 (`Executed … tests, with … failures` の行から写す)。
- アプリの確認で 3 つの文が出たか、それぞれ。終了コード。`SLOW`・`FAILED`・`skipped` の行があれば、その行。
- 開いた絵の名前と、写っていた物。
- 走らせなかった確認 (6 の CI だけの物、飛ばされた練習の確認など) と、その理由。
