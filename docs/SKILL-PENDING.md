# Skill `kikimimi-verify` に、まだ入れていない直し (続き 39・続き 41・続き 43・続き 44・続き 45・続き 46 の分)

書いた日: 2026-12-08 (続き 41 の分 = 「置き換え 7」を、同じ日に足した)。続き 43 の分 = 「置き換え 8」は、2026-12-14 に足した (値は 12-09 の物)。続き 44 の分 = 「置き換え 9」は、2026-12-14 に足した。続き 45 の分 = 「置き換え 10」は、2026-12-15 に足した。続き 46 の分 = 終わりの「置き換え 11」も、2026-12-15 に足した。

`.claude/skills/kikimimi-verify/SKILL.md` は、続き 39 (チャットを「頼まれた事を行う」エージェントに)・続き 41 (言語の確かめ)・続き 43 (文字にならなかった話し声の知らせ)・続き 44 (窓の中身の見張り `LAYOUT CHECK`)・続き 45 (いちばん小さい窓の、横の見張り) の値に、まだ直していません。
エージェントのセッションから `.claude/` の下へ書こうとすると、フックが拒みます (回り道はしていません)。
直す所と文を、ここに置きます。入れ方は 2 つです: 利用者が自分でエディタで入れる。または、書き込みを許してから、エージェントに「`docs/SKILL-PENDING.md` を Skill に入れて」と頼む。
入れ終わったら、このファイルは消し、`docs/HANDOFF.md` の 2 か所 (「利用者が決める事」と「続けるのに要る参照」) の指しも消します。

- 置き換え 1〜6 を、上から順に当てます。「前」の文は、2026-12-08 の時点の Skill に、どれも 1 回だけ在る事を確かめてあります (行の番号は、その時の物)。置き換え 7 (続き 41 の分) は、1〜6 を当てた後の文に足します。置き換え 8 (続き 43 の分) は、1〜7 を当てた後の文に足します。置き換え 9 (続き 44 の分) は、1〜8 を当てた後の文に足します。置き換え 10 (続き 45 の分) は、1〜9 を当てた後の文に足します。置き換え 11 (続き 46 の分) は、1〜10 を当てた後の文に足します。
- 数は、2026-12-07 23:05〜12-08 00:06 に、最後の木で走らせた出力から写しました (M1・16 GB)。
- 「完了」の条件 (`CLAUDE.md` の 4 つの OK と終了コード 0) は、変えません。

---

## 置き換え 1 (3 章。AGENT の文の名前。46 行目)

前:

```
と、`AGENT CHECK OK` (頼んだ設定をすぐ変える。にせ物の LLM で:
```

後:

```
と、`AGENT CHECK OK` (スイッチ「頼んだ事をすぐ行う」。続き 38 では「頼んだ設定をすぐ変える」という名前だった。にせ物の LLM で:
```

## 置き換え 2 (3 章。46 行目の終わりの後に、段落を足す)

前:

```
確かめの文は履歴に出ない。`AGENT:` の 9 行。落ちると終了コード 9) も出る。OK の行は、全部で 21 個。
```

後 (前の行はそのまま残し、その下に、次の段落を足す):

```
確かめの文は履歴に出ない。`AGENT:` の 9 行。落ちると終了コード 9) も出る。OK の行は、全部で 21 個。
2026-12-07 (続き 39) から、`ACTIONS CHECK OK` (チャットの仕事 `[[do …]]`。`UILoadActionsCheck.swift`) も出る。LLM・ネットワーク・保存の窓・Finder・クリップボード・マイクを使わず、答えと「頼みか」の答えは決めた文、要約・翻訳・質問は LLM の代わり、ダウンロードと書き出しとディスクの空きは確認用の口で通す。手元のモデルは、確認の間だけ「在る事にする」(ファイルは読まない・書かない)。段ごとに `ACTIONS: <段の名前>: ok (…)` か `FAILED (…)` の 1 行 (47 行)。括弧の中は、札の名前と状態 (`cards [summarize=… done]` など)・確かめの回数・設定の値で、FAILED の時は、ここを読んで、どの札がどの状態で止まったかを見る。見る事の例: 出来る事・モデルの札が、確かめが no でも出る / 状況の文に、にせ物のモデル・開いている結果・番号が入り、題で指示の枠が壊れない / yes で要約が押さずに走って札が「完了」 / 質問は no でも走る / ダウンロードは yes でも待ち、押すと進み具合 → 「完了」→「チャットに使う」でチャットの LLM が変わる / ディスクの空きが足りない時 / 未取得のモデルを使う設定がダウンロードの札になる / 要約の在る結果は「作り直す」の札 / 訳の在る結果の訳し直しは確かめて版を残す / `open=2` / 探す (裏で探し、メインの検索の欄は空のまま) / 書き出し / 名前と「元に戻す」/ ページを読んだ回 / スイッチが切 / 読めない印の知らせ / 1 回の答えに仕事が 2 つ・仕事と設定 (初めの 1 つだけ始まる) / 札の「中止」がその札の仕事だけを止める / 失敗の札 / 訳の途中は訳の書き出しを押せない / 答えを待つ間に選びを変えても、頼んだ時の結果で走る / 答えが上限の結果の質問は確認の札 / 質問の答えの言語 / 脇の文脈が無い時の確かめの道 / 発言が自分の文 (貼った文など) を持つ時は、確かめが yes でも札で待つ / 窓を閉じると答えが止まり、何も当たらない / 画面の言語を変えても「閉じた」の片付けが走らない / 窓そのものを閉じると片付けが走って LLM を手放し、開き直すとまた出る / 確認の起動では先読みをしない。落ちると `ACTIONS CHECK FAILED: <段の名前>`、終了コードは、チャットと同じ 9。OK の行は、全部で 22 個 (`… CHECK OK` の 21 行と `UI LOAD OK`)。
同じ日から、`--load-only` を付けると、重さの測りと絵だけを行い、機能の確認 (LIBRARY から ACTIONS まで) を飛ばす (頭に `UI LOAD: load only (feature checks are skipped)` の行が出る。機能の確認の OK の行は出ない)。CI の 8000 行の段が使う。手元で「完了」を言う時の 3000 行の確認には、付けない。
同じ日から、`--chat-model <gguf>` を付けると、全部の確認の後に、本物の LLM で、アプリの本当の道 (窓を開く → 先読み → `ChatController.send` → 答えの前の確かめ → 答え → 札 → 窓を閉じる) を通す (REAL CHAT。`UILoadRealChatCheck.swift`)。**いつ使うか: チャット・LLM の道 (`ChatController`・`ChatController+Prewarm`・`ChatIntentRunner`・`LLMService`・`LlamaEngine`・`Views/ChatView.swift`・指示の文) を変えた時。** CI では走らない (本物のモデルが要る)。モデルは読むだけ。3000 行の確認の全部で、4B は 8 分ほど、9B は 10 分ほど (M1・16 GB)。付けない時は `REAL CHAT CHECK SKIPPED (no --chat-model)` の 1 行だけで、終了コードは変わらない。`--load-only` の時は `REAL CHAT CHECK SKIPPED (load only)`。出力の読み方:
  - 固い行 `REAL CHAT: <段>: <見た事>: ok|NG (<値>)` (55 行): 配線の決まりだけを見る。段は、setup (録音・文字起こし・LLM の仕事が無い)・A prewarm (窓を開いて 20 秒の内に先読みが始まる・終わる・2000 トークン以上読む・「LLM を準備しています…」が出て消える)・B question・B2 abilities・B3 models・C beam search off・D English question・D2 long message・no side context・E find・F overlap (窓を閉じると LLM を手放す・開き直すと先読みがまた始まる・先読みの最中に送った発言に答える)・G cleanup。問ごとに見る事: 上限の秒の内に終わる / 見える文が空でない / 見える文に `[[` が無い / 先読みした指示の文を使い回せている (`read … / reused … of …`) / 頼んでいない設定が変わっていない / 「頼みか」の確かめが答えの前に走った / 設定が変わったなら「変えました」の札が在る / 長い発言 (自分の文を持つ) では、押さずに何も始まらない / 探す頼みで長い仕事が始まらない。1 つでも NG なら `REAL CHAT CHECK FAILED (first: <初めの NG>)` で、終了コードは、チャットと同じ 9。NG の時は、確認をゆるめる前に、配線のまちがいを探す (2026-12-07 には、ここの NG から、窓を閉じても片付けが走らない不具合が見つかった)。
  - 知らせの行 `REAL CHAT INFO: …`: LLM の出来 (答えの言語・印を書いたか・札の数と種類)・秒・読んだ数 / 使い回した数。落とさない。報告には、そのまま写す。
  - 全部 ok なら `REAL CHAT CHECK OK (model <ファイル名>, prewarm <数> tokens in <秒> s)`。この時、OK の行は 23 個、絵は 62 枚 (56〜62 が足される)。
```

## 置き換え 3 (3 章。終了コードの表の 9 の行。57 行目)

前:

```
| 9 | チャットの確認に失敗 | `CHAT CHECK FAILED: <段の名前>` (段ごとに `CHAT CHECK: <段> ok` / `NG (…)` の行も出る) |
```

後:

```
| 9 | チャットの確認に失敗 | `CHAT CHECK FAILED: <段の名前>` (段ごとに `CHAT CHECK: <段> ok` / `NG (…)` の行も出る)。`AGENT CHECK FAILED: …`・`VOICE CHECK FAILED: …`・`ACTIONS CHECK FAILED: <段の名前>`・`--chat-model` の時の `REAL CHAT CHECK FAILED (first: …)` も、ここに入る |
```

## 置き換え 4 (5 章。絵の表の 52 の行の後に足す。171 行目)

前:

```
| `52-settings-llm-tab.png` | 設定の「監査・翻訳」のタブ。「監査・翻訳の LLM」と「チャットの LLM」の 2 つの Picker、灰色の説明 2 行、「頼んだ設定をすぐ変える」の切り替え、その下に LLM の一覧 |
```

後:

```
| `52-settings-llm-tab.png` | 設定の「監査・翻訳」のタブ。「監査・翻訳の LLM」と「チャットの LLM」の 2 つの Picker、灰色の説明 2 行、「頼んだ事をすぐ行う」の切り替え (続き 38 では「頼んだ設定をすぐ変える」)、その下に LLM の一覧 |
| `53-chat-abilities-card.png` | チャットの窓。答えの下に「出来る事」の札: 「結果: 開く・探す・訳す…」「モデル: ダウンロードする・どれを使うかを選ぶ。」「設定を変える:」と、「チャットからは出来ない事:」の下に、録音・結果を消す・モデルを消す・ファイルを読む・リサーチの場所。字が切れていない |
| `54-chat-models-card.png` | チャットの窓。モデルの札: 文字起こし・LLM ごとに、にせ物の置き場のモデルが「取得済み」/「未取得 (大きさ)」で並び、使っている役目 (「使っている所: …」)、未取得の物に「ダウンロード」、取ってある物に「〇〇に使う」(もう使っている役目は出ない) |
| `55-chat-result-action-cards.png` | チャットの窓。3 つのやりとり: 要約の札 (緑の「完了」と「結果を見る」、要約の頭)、質問の札 (「完了」と「結果を見る」、答えの頭)、ダウンロードの札 (「Qwen3.5 9B をダウンロード」、大きさ・置き場、「ダウンロード」と「キャンセル」で押すのを待つ) |
| `56-real-chat-preparing.png` 〜 `62-real-chat-find.png` | `--chat-model` を付けた時だけ出る、本物の LLM の窓 (答えの文は、回とモデルで変わる。文の出来ではなく、窓の形を見る)。56: 「LLM を準備しています…」が出ている所。57 (`-question`): 質問 (VAD とは) の答え。58 (`-abilities`): 「ここから何を変えられますか？」の答えと「出来る事」の札。59 (`-models-ja`): 「ダウンロード済みのモデルは？」の答え (モデルを文で挙げる)。60 (`-beam-off`): 「変えました」と「元に戻す」の札。61 (`-models-en`): 英語の問の答え。62 (`-find`): 長い貼り付けの答え (札が在れば、押すのを待つ形)・ビームサーチを入にした札・探す札。見る所: 見える文に `[[` が残っていない / 札の字が切れていない / 押さずに始まった仕事が無い。LLM は Markdown の印 (`**`・`*`) をそのまま書く事が在る (分かっている制限) |
```

## 置き換え 5 (6 章。`--selftest-chat` の項。188 行目の、括弧の中の次の部分)

前:

```
`CHAT EVAL: <id> ok|NG | <期待> | <答えの始め>` の 20 行 (2026-12-07 に 16 から 20 に) と `CHAT EVAL: N/20`、`CHAT INTENT: <id> ok|NG | expected yes|no | <答え>` の 20 行と `CHAT INTENT: N/20` (「頼んでいるか」の確かめ)、`CHAT AUTO: applied a/b, wrongly applied c/d` (頼みをすぐ当てる数と、頼んでいないのに当てる数) は参考で、点では落とさない。`--report <ファイル>` で同じ行をファイルにも書く)。
```

後:

```
`CHAT EVAL: <id> ok|NG | <期待> | <答えの始め>` の行と `CHAT EVAL: N/69` (2026-12-07 続き 39 に 20 から 69 に。設定の頼み・仕事の頼み・頼みでない質問・発言に貼った文への頼み)、`CHAT INTENT: <id> …` の行と `CHAT INTENT: N/51` (「頼んでいるか」の確かめ。どちらでもよい問と、貼った文の 5 問は数えない)、`CHAT LANGUAGE: N/67` (答えの言語が発言と合うか。貼った文を訳す 2 問は数えない)、`CHAT CARDS: unasked change cards a/26, unasked show cards b/26` (頼みでない問に付いた、押すのを待つ札)、`CHAT AUTO: applied a/30, wrongly applied c/26, confirm cards when not asked e/26` (頼みを押さずに行った数・頼んでいないのに行った数。頼み 30 問のうち 5 問はダウンロード = 確認の段なので、a は 25 が上限。c が 0 でない時は必ず報告する)、`CHAT PRIME: prime … s (… tokens read), first answer after prime … s` (先読みと、その後の初めの答え)、`CHAT TIME: <id> answer … s, first text …, intent … s, read …` の行 (`--report` のファイルにだけ) と、まとめの `CHAT TIME: answer median … (first text median …), intent median …, prompt … tokens (system …, state …), state placement user, read median N of M tokens (reused median K)` (使い回しが効いていれば、N は数百、K は指示の文の数に近い。2026-12-07 の値: N 482・K 3952) は参考で、点では落とさない。`--cases <id,id,…>` で問を絞れる (まとめの行の終わりに `(subset)`。直した所に関わる問だけを早く見る時)。`--state-placement user|system` は状況の文の置き場を選ぶ (既定は user。比べる時だけ)。`--report <ファイル>` で、同じ行と、問ごとの答えの全部 (`CHAT ANSWER:`・`marks:`) をファイルにも書く。69 問で、4B は 7 分ほど、9B は 12 分ほど)。
```

## 置き換え 6 (6 章。`--selftest-llm-queue` の項の後に足す。190 行目)

前:

```
- 8000 行のアプリの確認 (参考。失敗にしない)。
```

後:

```
- 本物のモデルのエンジンの試験 (2026-12-07 続き 39 に足した。`Tests/KikimimiLLMTests`。頭の覚えの使い回しと先読み): `KIKIMIMI_LLM_TEST_MODEL="$HOME/Library/Application Support/Kikimimi/Models/LLM/qwen3.5-4b.gguf" swift test --filter KikimimiLLMTests`。環境変数が無い時は、中身が走らずに通る (ふだんの `swift test` と CI では、件数に入るが何もしない)。`LlamaEngine.swift`・`LLMCacheReuse.swift`・`LLMService.swift` を変えた時は、手元で走らせ、件数と失敗の数を報告する (2026-12-07: 14 件 = `LlamaCacheReuseTests` 8・`LlamaPrimeTests` 6。本物の 4B で 6 分ほど)。モデルは読むだけ。使い回しの決め方だけを、モデルなしで見る試験は `LLMCacheReuseTests` (7 件。ふだんの `swift test` と CI で走る)。
- 8000 行のアプリの確認 (参考。失敗にしない。2026-12-07 から `--load-only` で、重さだけを測る)。
```

---

## 置き換え 7 (続き 41 の分。2026-12-08。置き換え 1〜6 を当てた後の文に、3 か所足す)

数は、2026-12-08 15:39〜15:47 に、最後の木で走らせた出力から写しました (M1・16 GB)。

### 7a (3 章。置き換え 2 で足した段落の終わり「…絵は 62 枚 (56〜62 が足される)。」の後に、段落を足す)

```
2026-12-08 (続き 41) から、`LANGUAGE CHECK OK` (言語の確かめの知らせと、(i) の表示。`UILoadLanguageCheck.swift`) も出る。Whisper は使わず、にせ物の判定の記録を結果に入れて、窓の中身を見る。段ごとに `LANGUAGE CHECK: <段の名前>: ok (…)` か `FAILED (…)` の 1 行 (6 行)。見る事: 食い違い (設定は日本語・音は韓国語) の結果で、知らせに 2 つの言語の名前と「韓国語で文字にし直す」が出る / (i) の表示に、見出し「音から決めた言語: 韓国語」・点の行 5・確かめた所の行 12・「ほか 2 件」が出る / 閉じると、その結果の知らせが消える / メニューに無い言語 (オランダ語) では、ボタンが「自動判定で文字にし直す」になる / 確かめていない短い録音は、知らせが出ず、(i) に「確かめていません (短い録音)」と出て、点の行が無い / 文字起こしの最中は「止めて、韓国語で文字にし直す」になる。(i) と × のボタンは、確認用の起動からは見つからない (SwiftUI のボタンは、題も accessibility の名前も空に見える) ので、ボタンと同じ動きの口 (`UILoadHooks`) で開け閉めし、行に `(the button was not found)` と出る (本物の押しは、人の手で見る)。落ちると `LANGUAGE CHECK FAILED: <段の名前>` で、終了コードは、保存の確認と同じ 7。OK の行は、全部で 23 個 (`… CHECK OK` の 22 行と `UI LOAD OK`)。絵は 56 枚 (`63-language-analysis.png` が足される)。`--chat-model` を付けた時は、OK の行 24 個・絵 63 枚。
```

### 7b (5 章。絵の表。置き換え 4 で足した `56-real-chat-preparing.png` 〜 の行の後に、行を足す)

```
| `63-language-analysis.png` | 結果の画面。上に、言語の食い違いの知らせ (「この音声は韓国語のようです。「日本語」として文字にしました。」と、設定は変えていない事の 1 行)。その上に重ねて、(i) の表示: 見出し「音から決めた言語: 韓国語」、「設定: 日本語」「文字にした言語: 日本語」、言語ごとの点の行 (5 行。「モデルの生の確率 (確かめた自信の値ではありません)」の題)、「確かめた音の所」の行 (12 行と「ほか 2 件」)、下にモデルの名前とかかった時間 (ms)。文が切れていない事を見る。表示が、知らせのボタンに重なって写るのは、ふつう (表示は、(i) のボタンから出る) |
```

### 7c (6 章。置き換え 6 で足した「本物のモデルのエンジンの試験」の行の前に、行を足す)

```
- 言語の判定だけを測る (2026-12-08 続き 41 に足した。`LanguageSelfTest.swift`。文字起こしはしない。窓は開かず、音も鳴らない): `build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language <音声のフォルダ> [--model <bin>] [--vad <bin>] [--report <json>] [--strict] [--short-speech <秒>]`。**いつ使うか: 言語の決まり (`SpokenLanguageDecision`・`SpokenLanguageRules`)・窓の選び方・`WhisperContext` の言語の道 (`planLanguage`・`analyzeChunks`)・混ざりの確かめ (`MixedProbe`) を変えた時。** フォルダの音声 (wav・aiff・m4a・mp3) を名前の順に読み、1 つにつき 4 行: (a) `setting=auto path=probe` (混ざりの自動判定あり)・(b) `setting=ja path=probe` (固定。食い違いを見る)・(c) `setting=auto path=windows` (混ざりの自動判定なし)・(d) `setting=ko path=windows` (固定。段を踏む判定)。フォルダに `expect.json` (`{"<ファイル名>": {"outcome": "single", "languages": ["ko"], "also": [...]}}`) が在れば、(a) と (c) の行の頭に `ok ` か `NG ` が付き、終わりに `LANGUAGE SUMMARY: path=probe|windows files N, decided N (correct N), uncertain N, noSpeech N, mismatched-with-expect N, median N ms` の 2 行が出る。`--short-speech 0` は、短い録音でも判定する (決まりそのものを見る時に使う)。終了コード: 0 = 測れた (期待と合わなくても 0。測りなので)・1 = モデルが無い・読めないファイルが在る・2 = `--strict` を付けていて、期待と合わない行が在る。測りの音声は、リポジトリに無い (読み上げ `say` の音声は、macOS の使用許諾で公開できない。手元で作る)。27 個で 2 分 23 秒、`--short-speech 0` で 6 分 19 秒 (1 回ずつ。M1、Large v3 Turbo)。
- `--selftest-whisper` は、同じ日から、終わりに `LANGUAGE ANALYSIS: setting=… policy=… outcome=… languages=… used=… mismatch=… windows=… speech=… top=… reasons=… ms=… provider=…` の 1 行と、`DECISION: kind=… status=… selected=… provider=… ms=… next=… target=…` の行を出す。多言語のモデルなのに判定の記録が無い時と、記録の形が正しくない時は、`SELFTEST FAILED` で 1 (いつも見る)。`--expect-language <コード>` を付けると、その言語 1 つに決まっていない時と、その言語で文字にしていない時も `SELFTEST FAILED`。
```

---

## 置き換え 8 (続き 43 の分。2026-12-09。置き換え 1〜7 を当てた後の文に、3 か所足す)

数は、2026-12-09 に、`cf543a0` の木で走らせた `make check-ui` (3000 行・音声と絵つき) の出力から写しました (M1・16 GB)。その出力は、もう手元に無く (12-09 から 12-14 まで作業が止まっている間に、一時の置き場が片づけられた)、値は `docs/HANDOFF-ARCHIVE.md` の 2026-12-09 (続き 43) に写した物です。絵 (`build/ui-shots` の 58 枚) は残っています。

### 8a (3 章。置き換え 7a で足した段落の終わり「…`--chat-model` を付けた時は、OK の行 24 個・絵 63 枚。」の後に、段落を足す)

```
2026-12-09 (続き 43) から、`UNTRANSCRIBED CHECK OK` (文字にならなかった所の知らせ。`UILoadUntranscribedCheck.swift`) も出る。Whisper・LLM・マイクは使わず、確認用の結果 (長さ 180 秒・3 秒ごとの行・記録「話し声 160 秒・3 か所・15.6 秒」) を入れて、窓の中身を見る。段ごとに `UNTRANSCRIBED CHECK: <段の名前>: ok (…)` か `NG (…)` の 1 行 (7 行)。段は、`a Japanese result with 3 places shows the notice` (題・文・勧めの文・メニューの 3 項目・やり直すボタン) / `choosing the second place shows the row at or before its time` (一覧と再生位置が動き、再生は始まらない) / `a result transcribed with Japanese + English offers no retry` / `no record shows no notice; more places than kept adds the last item` (「ほか 2 か所」) / `the English suggestion is not shown while the notice is shown` / `closing hides the notice and is kept when the library is read again` (`document.json` の 2 つの項目・別の `LibraryStore` で読み直す・項目の無い古いファイル) / `the results the check added are removed`。5 つ目の段は、知らせが出ている間は「英語が多い」の案内が出ず、知らせを閉じると案内が出る事を、案内が自分を確認に知らせる口 (`UILoadHooks.mixedSuggestionJobID`) で見る (閉じた後に案内が出なければ、落ちる)。出力の括弧の中に、案内の条件が読む値 (言語・音声・閉じた印など) が出るので、NG の時は、ここを読んで、どの条件で案内が出なかったかを見る。落ちると `UNTRANSCRIBED CHECK FAILED: <段の名前>` で、終了コードは、保存の確認と同じ 7。OK の行は、全部で 24 個 (`… CHECK OK` の 23 行と `UI LOAD OK`)。絵は 58 枚 (`64-untranscribed-notice.png`・`65-untranscribed-notice-narrow.png` が足される)。`--chat-model` を付けた時は、OK の行 25 個・絵 65 枚。
```

### 8b (5 章。絵の表。置き換え 7b で足した `63-language-analysis.png` の行の後に 2 行を足す。加えて、表の下の「- 12・13 のシートには…」の行の後に、1 行を足す)

表に足す 2 行:

```
| `64-untranscribed-notice.png` | 結果の画面 (確認用の結果「Untranscribed check ja (self-test)」)。再生の棒の下に、薄い青の帯: 左に吹き出しの印、太字の題「話し声があるのに、文字にならなかった所が 3 か所あります。」、薄い字で「合わせて約 16 秒の話し声です。…結果は変えていません。」と「日本語と英語が混ざっている時は、…」、その下の行に、ボタン「その時刻へ」「日本語＋英語でやり直す」、右上に ×。一覧は、00:15 の次が 00:27 (間が、文字の無い所)。字の切れ・重なりが無い事を見る |
| `65-untranscribed-notice-narrow.png` | 64 と同じ結果を、横 880 pt の窓 (いちばん狭い窓) で撮った物。帯の中の題・2 つの文は、どれも 1 行で入り、ボタン 2 つと × も見える。操作の列は 2 段 (印だけのボタン) で、その下に「この結果は日本語なので、訳す所がありません。訳す先を変えると訳せます。」。出力に `UI LOAD: narrow window: asked 880, got 880 (65-untranscribed-notice-narrow.png)` が出る |
```

表の下に足す 1 行:

```
- ドイツ語・英語の画面 (`--ui-language de` など) では、訳す所が無い結果 (操作の列の下に「この結果は、すでに〇〇語です。…」の 1 行が出る結果) を選ぶと、窓の中身がくずれる (前から在る。2026-12-09 に見つけた。直していない)。この為、絵 03・48・64・65 では、結果の上の部分が窓の上へ押し出されて写らない。ほかの言語の見た目を、この 4 枚で見る事は、まだ出来ない。また、2 章の「ほかの言語の見た目を見る時」の 300 行の命令は、言語に関わらず、終了コード 7 で終わる (3000 行の結果が要る 4 つの段 = OUTLINE・ASK・MINUTES・SPEAKERS が、`the large result has 300 rows` で落ちる。前から)。字の切れを見るだけなら 300 行で足りるが、終了コードは当てにできない。
```

### 8c (6 章。置き換え 7c で足した `--selftest-whisper` の行の後に、行を足す)

```
- `--selftest-whisper` は、2026-12-09 (続き 43) から、文字にならなかった所の 1 行も出す: `UNTRANSCRIBED: speech=<話し声の秒>s rows=<行の数> no_text=<文字の無い秒>s places=<数えた所の数> place_seconds=<数えた所の秒> limit=<知らせる下限の秒> notice=yes|no map=reused|computed ms=<ミリ秒> at=<所の始めの時刻>+<話し声の秒>,…` (例: `UNTRANSCRIBED: speech=263.7s rows=39 no_text=26.6s places=7 place_seconds=23.5 limit=10.0 notice=yes map=computed ms=4856 at=0:29.4+2.9,0:58.0+6.2,…`)。`map=reused` は、混ざりの確かめ・言語の確かめ・「日本語＋英語」の道の VAD の区切りを使い回した時 (足した時間は 0)、`map=computed` は、文字起こしの後に VAD を 1 回走らせた時で、`ms` が、その時間。数えなかった時は `UNTRANSCRIBED: not assessed (<理由>)` (理由は `NO_VAD_MODEL`・`VAD_FAILED`・`CANCELLED` など。設定で VAD を切にした時も `NO_VAD_MODEL`)。来歴の行は `DECISION: kind=untranscribedSpeech status=… selected=… provider=rule:untranscribed-speech ms=… next=… target=…` (例: `DECISION: kind=untranscribedSpeech status=selected selected=notice provider=rule:untranscribed-speech ms=4856 next=NOTICE_UNTRANSCRIBED target=selftest-1`)。知らせる = `status=selected` (`next=NOTICE_UNTRANSCRIBED`)・知らせない = `none` (`next=NO_NOTICE`)・数えなかった = `unsupported`。`--report` の JSON には `untranscribed` (`speechSeconds`・`uncoveredSeconds`・`holeSeconds`・`limitSeconds`・`notify`・`reusedMap`・`elapsedMs`・`holes` = `start`・`end`・`speech`。数えなかった時は `notAssessedReason`) が入る。どれも参考の行で、`SELFTEST FAILED` と終了コードには入らない (`WhisperSelfTest.swift` を読んで見た)。数えた値を、アプリと同じ決まりの見本で数え直す道具は `tools/language-clips/untranscribed.py` (使い方は `tools/language-clips/README.md` の「文字にならなかった所の数え直し」)。数え方 (`UntranscribedSpeech.swift`) を変えた時は、`/usr/bin/python3 -I tools/language-clips/untranscribed.py --self-test` で `SELF-TEST OK (22 cases)` を見て、見本の決まりも同じに直す。
```

---

## 置き換え 9 (続き 44 の分。2026-12-14。置き換え 1〜8 を当てた後の文に、足す)

数は、2026-12-14 に、手元の `make check-ui` (3000 行・音声と絵つき。続き 44 の木) の出力から写しました (M1・16 GB)。出力は、リポジトリの外の、作業用のノートに在ります。
置き換え 8b の「表の下に足す 1 行」(ドイツ語・英語の画面のくずれ) は、続き 44 で直したので、Skill には入れず、代わりに 9b の「表の下に足す 1 行」を入れます。

### 9a (3 章。置き換え 8a で足した段落の終わり「…`--chat-model` を付けた時は、OK の行 25 個・絵 65 枚。」の後に、段落を足す)

```
2026-12-14 (続き 44) から、`LAYOUT CHECK OK` (窓の中身が窓の高さに収まるかの見張り。`UILoadLayoutWatch.swift`) も出る。見えている窓の、SwiftUI の中身を持つ部品 (`NSHostingView`。スクロールの中と、隠れた部品は見ない) について、決まり 1 = 部品の上下が窓から 1 pt より多く出ていない事、決まり 2 = 部品が求める高さ (`fittingSize`) が窓の高さを超えない事 (メインの窓は、いまの高さでなく、アプリが許すいちばん低い 612 pt と比べる。ほかの窓は、その時の高さと比べる) を見る。行は 2 つの段: (1) `LAYOUT: every settled scene: ok (looked <回数> times at <窓の数> windows: <窓の名前> <回数>, …; …)` = 確認が落ち着くのを待つたびに決まり 1、絵を残す直前と録音中の知らせの所で決まり 1 と 2 (3000 行の回で 337 回・6 つの窓・絵の直前 59 回)。(2) `LAYOUT: every screen language at the smallest window: ok (window 880x612; 13 languages x 3 results (…); the reason line was shown in 13; the columns ask for at most: sidebar column <pt> (<言語>), detail column <pt> (<言語>, <結果>); took <秒> s)` = メインの窓を 880x612 にして、13 の画面の言語 × 3 つの結果 (対訳の結果・文字起こし中の結果・理由の 1 行が出る日本語だけの結果) を見る (手元で、左の列 160 pt・詳細の列 238 pt・33.0 秒)。その下の `LAYOUT:   window asked 880x612, got 880x612` は、窓が求めた大きさになった事 (got が違えば、中身が窓を押し広げた)。`--load-only` の時、段 2 は `skipped (load only)`。落ちると、段の行が `FAILED (<形の数> forms; …)` になり、その下に形ごとの行 `LAYOUT:   <窓>: the <列> is <N> pt high in a window of <M> pt (<A> pt out at the top, <B> pt at the bottom) at <K> looks, first at "<場面>"; asking: window root <pt>, sidebar column <pt>, detail column <pt>` (求める高さの形では `the sheet asks for <N> pt, but its window can be as low as <M> pt …`) が出て、終わりに `LAYOUT CHECK FAILED: <段の名前>`。終了コードは、保存の確認と同じ 7。失敗の行の読み方: `asking:` の後ろで、どの列が高さを求めているかが分かる (例: `detail column 1349 pt` なら詳細の列)。直し方は、その列の中の、`.fixedSize(horizontal: false, vertical: true)` が付いていて行の上限が無い文に、`lineLimit` を付ける (上限は、いちばん長い訳が、いちばん狭い幅で要る行に 1 行足した数。`docs/L10N.md`)。OK の行は、全部で 25 個 (`… CHECK OK` の 24 行と `UI LOAD OK`)。絵は 71 枚 (`66-smallest-window-<コード>.png` の 13 枚が足される)。`--chat-model` を付けた時は、OK の行 26 個・絵 78 枚 (数えた値。`--chat-model` を付けた通しは走らせていない)。
```

### 9b (5 章。絵の表。置き換え 8b で足した `65-untranscribed-notice-narrow.png` の行の後に 1 行を足す。加えて、表の下に 1 行を足す)

表に足す 1 行:

```
| `66-smallest-window-<コード>.png` (13 枚。de・en・es・fr・id・it・ja・ko・pt・ru・th・vi・zh) | アプリが許すいちばん小さい窓 (880 x 612 pt) で、その言語の画面にして、日本語だけの結果 (訳す所が無く、操作の列の下に理由の 1 行が出る結果) を選んだところ。題・再生の棒・操作の列・理由の 1 行が見え、左の一覧は検索の欄から始まり、左の下の案内が切れていない事を見る (中身が窓より高いと、上下が窓の外へ出て、題と操作の列が写らない) |
```

表の下に足す 1 行 (置き換え 8b の「表の下に足す 1 行」の代わり):

```
- ほかの画面の言語 (`--ui-language de` など) の回でも、窓の中身が窓の高さに収まるかは `LAYOUT CHECK` が見る。2026-12-09 に見つけた、訳す所が無い結果を選ぶと窓の中身がくずれる不具合は、2026-12-14 に直した (絵 03・48・64・65 は、ドイツ語・英語でも写る)。横へのはみ出しと字の切れは、見張りは見ないので、絵で見る。2 章の「ほかの言語の見た目を見る時」の 300 行の命令は、言語に関わらず、終了コード 7 で終わる (3000 行の結果が要る 4 つの段 = OUTLINE・ASK・MINUTES・SPEAKERS が、`the large result has 300 rows` で落ちる。前から)。300 行の回は、`LAYOUT` の行と、ほかの `FAILED` の行で読む。2026-12-14 の回では、フランス語の画面で `MODELS` の段が 1 つ、ロシア語の画面で `TARGET` の段が 4 つ、確認の側の比べ方・探し方の為に落ちた (窓の中身の見張りとは別。`docs/HANDOFF.md` の「直していない不具合・気づき」)。
```

### 9c (2 章の「ほかの言語の見た目を見る時」の文の終わりと、3 章の終了コードの表の 7 の行)

2 章の「…(ドイツ語は語が長いので、切れを見つけやすい)。」の後に足す:

```
ほかの言語の回でも、窓の中身が窓の高さに収まるか (縦) は `LAYOUT CHECK` が見る (いちばん小さい窓での 13 の言語は、日本語の回の段 2 でも見る)。横へのはみ出しと字の切れは、絵で見る。
```

3 章の終了コードの表の 7 の行:

前:

```
| 7 | 保存の確認に失敗 | `LIBRARY CHECK FAILED: …` |
```

後:

```
| 7 | 保存の確認に失敗 (窓の中身の見張りも) | `LIBRARY CHECK FAILED: …`・`LAYOUT CHECK FAILED: <段の名前>` |
```

---

## 置き換え 10 (続き 45 の分。2026-12-15。置き換え 1〜9 を当てた後の文に、足す)

数は、2026-12-15 に、手元の `make check-ui` (日本語の画面・3000 行・音声と絵つき。続き 45 の木 = コミット `0fdad7a` と同じ中身) の出力と、直す前の画面で走らせた回 (300 行) の出力から写しました (M1・16 GB)。出力と絵は、リポジトリの外の、作業のノート (`round52-width/`) に在ります。
終了コードの表 (置き換え 9c) は、変えません (横の見張りが落ちた時も、`LAYOUT CHECK FAILED` で 7)。

### 10a (3 章。置き換え 9a で足した段落の終わり「…`--chat-model` を付けた通しは走らせていない)。」の後に、段落を足す)

```
2026-12-15 (続き 45) から、段 2 (`LAYOUT: every screen language at the smallest window`) は、縦に加えて、横も見る (`UILoadLayoutWidth.swift`。数だけの比べ方は `KikimimiCore/LayoutWidth.swift`)。いちばん小さい窓 880x612 で、13 の言語 × 左の列の幅 220・260・360 pt × 3 つの結果 (対訳・文字起こし中・日本語だけ) = 117 場面と、タグのボタンが出ている形 13 場面と、左の列をたたんだ形 1 場面の、合わせて 131 場面を見る。見る事は 5 つ: W1 = 横のはみ出し (列の入れ物が窓の左右へ出ていない・列が求める幅が列の幅を超えない・列の中の葉の部品の左右が列の中。ゆるみ 0.5 pt。スクロールの中・隠れた部品・見えない助けの部品は見ない)。W2 = 操作の列のボタン (目印の左右の中に在り、いちばん右のボタンの右端が目印の右端にそろう。1 pt)。W3 = 欄の薄い字 (見えている入力の欄の薄い字の幅が、欄が字を描く幅を超えない。0.5 pt。左の列 220 pt で一時のタグを付けた形も見る)。W4 = 左の列 (頼んだ幅になる。100 を頼むと 0 か 220、600 を頼むと 360。たたむと詳細の列が窓の幅いっぱい)。W5 = 見出しの字が 1 行のまま (見出しの葉の高さが 30 pt 以下。折れていない葉は 16.5・20.5・22.5 pt、語の途中で折れた葉は 33.5・37.5 pt だった)。
段の行の下に、次の行が足される: `LAYOUT:   widths: <場面の数> scenes (…); <葉の数> leaves, <数> buttons in the controls row (the row was not found in <数> scenes), <数> placeholders; sidebar started at <pt> pt; <数> width problems` (ふつうは `0 width problems`)・`LAYOUT:   tightest leaf to the right edge of its column: <pt> pt (…); tightest placeholder: <pt> pt (<言語> (…): <欄>, "<薄い字>" <pt> pt in <pt> pt)` (いちばん余りの少ない所。手元では、薄い字は it の 4 pt = 134 pt / 138 pt)・`LAYOUT:   header: <数> leaves (the header was not found in <数> scenes); one line is at most 30 pt; tallest leaf <pt> pt (…); heights <pt> x<数>, …; more than one line in <数> scenes` (ふつうは `more than one line in 0 scenes`)・`LAYOUT:   time: …` (段 2 の時間の内わけ: language switches・sidebar widths・selecting results・looking・pictures・tags・limits and collapse・putting back)・`LAYOUT:   sidebar limits (en): asked 100 pt, got 0 pt; asked 600 pt, got 360 pt (…)`・`LAYOUT:   collapsing the sidebar (en): sidebar 360 pt → collapsed 0 pt (detail column 880 pt of 880 pt) → back 360 pt`。問題が在る時は、問題 1 つに 1 行 (40 行まで。残りは `… and N more width problems`)。落ちると `LAYOUT CHECK FAILED: every screen language at the smallest window` で、終了コード 7。
段 2 の時間は、手元で 100 秒ほど (日本語 300 行で 101.8 秒・103.3 秒。横を見る前は 33〜37 秒)。Mac の画面が眠っている間は、もっと掛かる (手元の 14 回で 178〜219 秒)。OK の行の数は変わらない (25 個)。絵は 97 枚 (`67-sidebar-360-bilingual-<コード>.png` と `68-sidebar-220-tagged-<コード>.png` が 13 枚ずつ足される)。`--chat-model` を付けた時の絵の数は、続き 45 では数えていない。
```

### 10b (5 章。絵の表。置き換え 9b で足した `66-smallest-window-<コード>.png` の行の後に 2 行を足す)

```
| `67-sidebar-360-bilingual-<コード>.png` (13 枚) | いちばん小さい窓 (880 x 612 pt) で、左の列を上限の 360 pt に広げ、対訳の結果を選んだところ (右側がいちばん狭い形)。見出しの数 (長さ・処理・速さ・区間) が語の途中で折れていない (入らない時は、数のまとまりごと 2 行目に、1 行ずつ並ぶ)・チェック 4 つが窓の右で欠けていない (入らない時は、次の行に並ぶ)・ボタンの右端が、ほかの行の右端にそろう事を見る |
| `68-sidebar-220-tagged-<コード>.png` (13 枚) | いちばん小さい窓で、左の列 220 pt に、タグのボタンが出ている形 (左の検索の欄がいちばん狭い形。欄が字を描く幅 138 pt)。左の検索の欄の薄い字が、欄の右端で切れていない事を見る (結果の画面の検索の欄も、同じ絵に入る) |
```

### 10c (3 章。10a で足した段落の後に、段落を足す)

```
2026-12-15 (続き 45) から、`MODELS` と `TARGET` の段は、画面の言語によらず通る形になった。`MODELS` は、題を比べる前に、区切りなしの空白 (U+00A0・U+202F) をふつうの空白にそろえる (フランス語の訳「Votre fichier : %@」のコロンの前が U+00A0 で、AppKit がポップアップの題を返す時にふつうの空白に変える為。`KikimimiCore/UITextMatch.swift`)。`TARGET` は、メニューとボタンを、字でなく、部品の後ろに置いた目印 (`SelfTestMark.swift`。確認の最中だけ置く、見えない部品) の枠で探す。行の中の `(labeled)` は、操作の列が字つきの形で、ボタンの題と比べた事。`(icon only)` は、印だけの形 (ロシア語は、窓 1200 pt でも、この形になる) で、アプリが決めた題と比べた事 (例: `menu "Перевести на: Японский" (icon only), button in the window disabled, …`)。印だけの形の時、読み上げの名前が正しいかは、この確認は見ない。
```

### 10d (6 章。項目の終わりに、1 行を足す)

```
- CI の 3000 行の段の上限は、2026-12-15 (続き 45) から 20 分 (前は 10 分)。「重い」(終了コード 5) の時は、同じ段の中でもう 1 回測るので、2 回分が入る長さにした (1 回が 7 分を超えていた。横の見張りで、1 回は 1 分ほど延びる見込み)。
```

### 10e (4 章「『重い』(SLOW) の読み方」の終わりに、段落を足す)

```
Mac の画面が眠っている間は、文字起こし中の結果に行を足す操作 (`append 1 segment to the selected running job`・`burst: 300 segments …`) の値が、点いている時の 3〜6 倍になる (2026-12-15。点いている時 55〜93 ms・63〜129 ms、眠っている時 242〜385 ms・423〜585 ms。目安は超えなかった)。前の回と値を比べる時は、先に、回の時刻を `pmset -g log` の「Display is turned off / on」と比べて、画面が点いていたかを見る。
```

---

## 置き換え 11 (続き 46 の分。2026-12-15。置き換え 1〜10 を当てた後の文に、足す)

数は、2026-12-15 に、手元の `--selftest-ui-load 3000` (日本語の画面・音声と絵つき。worktree の枝 `worktree-agent-aa6980bbe83f60644` の、`95ae6ef` + 設定の直し) の出力から写しました (M1・16 GB)。出力と絵は、リポジトリの外の、作業のノート (`stage1-settings/round2/`) に在ります。

### 11a (3 章。置き換え 10c で足した段落の後に、段落を足す)

```
2026-12-15 (続き 46) から、設定の窓の確認 `SETTINGS CHECK` が足された (`UILoadSettingsCheck.swift`)。出る OK の行は `CHECK OK` 25 行と `UI LOAD OK` で、合わせて 26 個 (続き 45 までの 25 個に `SETTINGS CHECK OK` が足された)。段ごとに `SETTINGS: <段> ok (…)` の行が出る: 窓の大きさ (780x640)・左の列で 7 つの項目を選ぶ・項目ごとの主な部品・メモリの 3 つの欄に打つと設定が変わる・メモリが監査・翻訳・チャットに届く・解説の箱の開け閉め・「?」の小さな窓・アプリのシステム・プロンプトを開くと、送る文と一字も違わない・アプリのシステム・プロンプトは開いた時だけ作る (`made 0 times while typing with all closed; made when opened: chat 1, translation 1, audit 1`)・601 字目は入らない・上限を超える貼り付けは欄を変えず、欄の下に知らせを出し、次の入力で消える (`pasted 700 chars, setting 0 chars, field 0 chars, notice shown; typed 2 chars, setting 2 chars, notice gone`)・「消す」で空になる・空のメモリは送らない・チャットのメモリを続けて 10 回変えると、待った後に先読みを 1 回だけ頼む・13 の言語で部品が在る・13 の言語で左の列の名前が 2 行に収まる・設定の窓の中身のくずれ (`118 scenes …`)。続けて `SETTINGS:   the 13 screen languages took <秒> s`・`SETTINGS:   the settings check took <秒> s` (手元で 78.5 秒・101.9 秒)。落ちると `SETTINGS CHECK FAILED: <段の名前>` で、終了コード 7。絵は 119 枚 (`69-settings-general.png` 〜 `77-settings-explain-popover.png` の 9 枚と、`78-settings-memory-<コード>.png` の 13 枚が足される)。LLM もネットも使わず、本物の設定・ライブラリ・モデルの置き場には書かない (確認用の起動は、設定を保存しない)。`--load-only` の時は `SETTINGS CHECK SKIPPED (load only)` の 1 行になる。
```

### 11b (5 章。絵の表。置き換え 10b で足した `68-sidebar-220-tagged-<コード>.png` の行の後に、行を足す)

```
| `69-settings-general.png` 〜 `76-settings-models.png` | 設定の窓の 7 つの項目 (69 一般・70 文字起こし・71 監査・翻訳・72 チャット・73 メモリ・74 メモリの解説の箱を開いた形・75 辞書・76 モデル)。左の列に 7 つの名前と印が在り、選んだ項目に色が付く。71・72 に青い字の「メモリ (システム・プロンプト) を書く…」、76 に「ローカル LLM」の見出し、74 の解説の箱の「書き方のこつ」で、名前が「」で囲まれている事を見る |
| `77-settings-explain-popover.png` | メモリの「チャット」の「?」を押して出た小さな窓 (題と説明)。字が切れていない事を見る |
| `78-settings-memory-<コード>.png` (13 枚) | 13 の画面の言語のメモリの項目。左の列の印 (`text.bubble`・`book.closed`) が言語によらず同じで、名前・例の文・字数 (0 / 600) が切れていない事を見る。窓の題 (「“ききみみ” 設定」など) は macOS の言語に従うので、画面の言語とは合わない |
```

### 11c (3 章の終了コードの表の 7 の行。置き換え 9c で直した行)

前:

```
| 7 | 保存の確認に失敗 (窓の中身の見張りも) | `LIBRARY CHECK FAILED: …`・`LAYOUT CHECK FAILED: <段の名前>` |
```

後:

```
| 7 | 保存の確認に失敗 (窓の中身の見張りと、設定の窓の確認も) | `LIBRARY CHECK FAILED: …`・`LAYOUT CHECK FAILED: <段の名前>`・`SETTINGS CHECK FAILED: <段の名前>` |
```

終了コード 7 の時は、どの行が FAILED かを出力で探して、どの確認が落ちたかを読む (7 は 3 つの確認で同じ)。


## 置き換え 12 (続き 47 の分。2026-12-15。置き換え 1〜11 を当てた後の文に、足す)

### 12a (2 章「命令」の、4 の項目の後に、項目を足す)

```
- 1 つの段だけを見る時 (途中の確かめ): `build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-ui-load 3000 --audio Tests/Fixtures/mixed-en-ja.wav --screenshots <置き場> --only training`。重さの測り・絵の 01〜78・ほかの確認を飛ばし、確認用の結果を入れてから、その段 (今は `training` だけ) を走らせて終わる。出力の初めに `PARTIAL CHECK (only: training)`、成功の終わりに `PARTIAL CHECK OK (training)` が出て、終了コードは 0。`UI LOAD OK` は出ない。失敗は、その段の今の終了コード (育成は 7)。知らない段の名前は `PARTIAL CHECK FAILED: unknown part …` で 7。
- **`--only` の出力は「完了」の証拠にしない。** 「完了」は、今までどおり、全部の確認 (`make check-ui` か、上の命令の `--only` 無し) の `UI LOAD OK` と終了コード 0 で見る。`--only` は速さを測らないので、札 (重い仕事の順番) は要らないが、札が在る間は始めない。
```

### 12b (3 章。置き換え 11a で足した段落の後に、段落を足す)

```
2026-12-15 (続き 47) から、窓「育成」の確認 `TRAINING CHECK` が足された (`UILoadTrainingCheck.swift`・`UILoadTrainingTestCheck.swift`)。出る OK の行は `CHECK OK` 26 行と `UI LOAD OK` で、合わせて 27 個 (続き 46 までの 26 個に `TRAINING CHECK OK` が足された)。段ごとに `TRAINING: <段> ok (…)` の行が出る (26 段。12-15 の 2 回目までは 22 段)。テストの段 (9〜12) は、偽の LLM で短いテストを走らせ、結果と版・「悪くなった」と前と違った行・テストの前の状態に戻す・「中止」を見る。`TRAINING:   the training check took N s` が、育成の確認の秒 (12-15 の手元で、全部の確認の中では 120.8〜138.4 秒・`--only training` だけなら 115〜117 秒。22 段だった時は 106.9 秒)。落ちると `TRAINING CHECK FAILED: <段の名前>` で、終了コード 7。
```

### 12c (5 章。絵の表。置き換え 11b で足した行の後に、行を足す)

```
| `79-training-overview.png` 〜 `82-training-restore-confirm.png`、`83-training-overview-<コード>.png` (13 枚) | 窓「育成」の概要・解説の箱・履歴・確かめの紙と、13 の言語の概要。頭の箱の上の縁が、窓の題の帯に隠れていない事を見る |
| `84-training-test-start.png` | テストの項目の始める前 (問題集 3 つ・行の数と時間の目安・「テストを始める」・「まだテストしていません。」) |
| `85-training-test-worse.png` | 翻訳が「悪くなった」結果 (判定の札・見出し・数の変化) |
| `86-training-test-lines.png` | 前と違った行を開いた形と、「この状態を保存…」「テストの前の状態に戻す…」・前の結果の一覧 |
| `87-training-test-<コード>.png` (13 枚) | 13 の画面の言語のテストの結果。札・数の名前・ボタンが切れていない事を見る。窓の題も、その言語の名前になる (2026-12-15 の 3 回目の直しから。それまでは「育成」のまま) |
```

### 12d (3 章の終了コードの表の 7 の行。置き換え 11c で直した行)

前:

```
| 7 | 保存の確認に失敗 (窓の中身の見張りと、設定の窓の確認も) | `LIBRARY CHECK FAILED: …`・`LAYOUT CHECK FAILED: <段の名前>`・`SETTINGS CHECK FAILED: <段の名前>` |
```

後:

```
| 7 | 保存の確認に失敗 (窓の中身の見張りと、設定の窓・育成の窓の確認も) | `LIBRARY CHECK FAILED: …`・`LAYOUT CHECK FAILED: <段の名前>`・`SETTINGS CHECK FAILED: <段の名前>`・`TRAINING CHECK FAILED: <段の名前>`・`REAL EXAM CHECK FAILED: <初めの物>` (`--exam-model` の時だけ) |
```

## 置き換え 13 (CI の 3000 行の段の測り直しを「重さを測る所だけ」にした分。2026-12-15。置き換え 1〜12 を当てた後の文に当てる)

`tools/ci/ui-load-check.sh` を足し、CI の 3000 行の段は、それを呼ぶだけにした。アプリは、落ちたのが「重い」だけの時に `UI LOAD: SLOW ONLY (no other check failed)` の 1 行を出す (`UILoadExit.slowOnlyLine`)。

### 13a (2 章。23 行目の終わりの文)

前:

```
違いは 1 つ: CI は、「重い」(終了コード 5) の時だけ、もう 1 回だけ測り直し、2 回続けて「重い」の時に失敗にする (実行機が一時止まった時の跳ねのため。1 回目の SLOW の行は、警告として残る)。手元の `make check-ui` は測り直さない。
```

後:

```
違いは 1 つ: CI (`tools/ci/ui-load-check.sh`) は、「重い」(終了コード 5) で、しかも落ちたのが重さだけ (出力に `UI LOAD: SLOW ONLY (no other check failed)` の行が在る) の時だけ、重さを測る所だけ (`--load-only`。機能の確認は走らせ直さない。手元で 80 秒ほど) を、もう 1 回だけ測り直し、2 回続けて「重い」の時に失敗にする (実行機が一時止まった時の跳ねのため。1 回目の SLOW の行は、警告として残る)。ほかの確認も落ちていた時は、測り直さずに 5 で失敗にする。測り直しについての行は、全部 `UI LOAD RETRY: ` で始まる。手元の `make check-ui` は測り直さない。
```

### 13b (3 章の終了コードの表の 5 の行)

前:

```
| 5 | 重い | `UI LOAD: SLOW (…)` |
```

後:

```
| 5 | 重い | `UI LOAD: SLOW (…)` (落ちたのが重さだけの時は、加えて `UI LOAD: SLOW ONLY (no other check failed)`) |
```

## 置き換え 14 (続き 47 の 3 回目の分。2026-12-15。置き換え 1〜13 を当てた後の文に、足す)

### 14a (3 章。置き換え 12b で足した段落の後に、段落を足す)

```
2026-12-15 (続き 47 の 3 回目) から、`TRAINING CHECK` の段は 26 個 (テストの段に、割り込み・読めない結果・履歴に無い状態の 3 つと、窓の題の段が足された)。数は、`4354eee` の `make check-ui` (12-15 20:35〜20:47、M1・16 GB) から: 育成の確認 138.4 秒 (テストの段 33.9 秒・13 の言語 79.7 秒)、OK の行は 27 個のまま、終了コード 0 (取り込んだ後の木 `34b019a` の 12-15 21:58〜22:09 の走りでは、育成の確認は 120.8 秒)。`REAL EXAM CHECK SKIPPED (no --exam-model)` の 1 行が、`REAL CHAT CHECK SKIPPED` の後に出る (OK の行の数には入らない)。
2026-12-16 (続き 49。4 回目) から、`TRAINING CHECK` の段は 27 個 (題の帯が中身と重ならない事を見る段 `the title bar does not overlap the content` が足された)。`672c627` の `make check-ui` (12-16 0:20〜0:31、M1・16 GB) では、育成の確認は 121.5 秒、OK の行は 27 個のまま、終了コード 0。`--only training` だけなら 116.1 秒 (Opus の走り)。本物の置き場の行は、`TRAINING: real ModelVersions and ExamResults under <根の絶対パス> (the real place): unchanged (none exist: …)` の形になった (`unchanged (<n> files in …)` は、フォルダーが在って中身が同じ時。`(NOT the real place …)` と出たら、見張りが別の所を見ている)。調べる時だけの口が 2 つ在る: `KIKIMIMI_TRAINING_WATCH_PROBE=1` (見張りそのものの確かめ。一時のフォルダを見て、終わりに空のファイルを作るので、`CHANGED (0 → 1 files)`・`TRAINING CHECK FAILED`・終了コード 7 になるのが正しい) と、`KIKIMIMI_AX_DUMP=1` (項目「テスト」の読み上げの木を、絵の置き場の `ax-dump-test.txt` に書き出す)。
2026-12-15 (続き 47 の 3 回目) から、`--exam-model <gguf>` を付けると、本物の LLM で窓「育成」のテストの道を通す (REAL EXAM。`UILoadRealExamCheck.swift`)。**いつ使うか: テストの道 (`AppModel+Exam.swift`・`Views/Training/TrainingTestPane.swift`・`KikimimiCore/Growth/` の ExamRunner・比べ・保存) や、LLM の道 (`LLMService`・`LlamaEngine`) を変えた時。** CI では走らない (本物のモデルが要る)。モデルは読むだけ。命令: `build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-ui-load 3000 --audio Tests/Fixtures/mixed-en-ja.wav --screenshots <置き場> --only training --exam-model <gguf>` (全部の確認に付けた時は、REAL CHAT の後に走る)。4B で 348.9〜355.4 秒 (`--only training` で、育成の確認と合わせて 8 分ほど)。付けない時・`--load-only` の時は SKIPPED の 1 行だけで、終了コードは変わらない。出力の読み方:
  - 初めの行 `REAL EXAM: model file <名前> (<GB> GB), shown as “<名前>”`。ファイルの名前が一覧の LLM と合えば、確認の間だけその LLM として出す。合わない時は `REAL EXAM NOTE: the model name shown is the selected one (…), the file is …` の行が出る。
  - 固い行 `REAL EXAM: <見た事>: ok|FAILED (<値>)`: 始めて 1 問終わる (300 秒まで)・「中止」で止まり結果が増えない (60 秒まで)・終わりまで走り役目 2 つと行の数がそろい、テストの版が履歴に在る (900 秒まで)・見積もりが実測に変わる・同じテストがもう 1 度走る。1 つでも FAILED なら `REAL EXAM CHECK FAILED: <初めの物>` で、終了コードは育成の確認と同じ 7。段が途中で落ちて、テストがまだ走っていた時は、確認が止めて下りるのを待ち、`REAL EXAM: a test was still running at the end, so the check stopped it` の行を出す (60 秒で下りなければ `… did not stop within 60 s` で FAILED。12-16 の 4 回目から)。
  - 知らせの行 `REAL EXAM INFO: …` (見出しの数と、役目ごとの秒/行) と `REAL EXAM NOTE: same state twice: audit <札>, translation <札>, <n> changed lines (badges: audit: <札> (<どこから読んだか>), translation: …)`: LLM の出来とゆれ。落とさない。報告には、そのまま写す。`(badges: …)` は、12-16 の 4 回目から付く (今は `from the badge view; in its frame the accessibility tree had nothing` = 札が描いた文から読んだ、と出る)。
  - 全部 ok なら `REAL EXAM CHECK OK`。絵は `88-training-test-real.png` (2 回目の前の結果)、2 回で違う行があった時は `89-training-test-real-lines.png` も。
```

### 14b (5 章。絵の表。置き換え 12c で足した行の後に、行を足す)

```
| `88-training-test-real.png` | (`--exam-model` の時だけ) 本物の LLM で走らせた「標準・短い」の結果。見出しの数・時間の目安が実測に変わった形 |
| `89-training-test-real-lines.png` | (`--exam-model` の時で、同じ状態の 2 回で違う行があった時だけ) 前と違った行を開いた形 |
```

## 置き換え 15 (続き 56 の分。2026-12-17。1 つの命令で確かめる道具)

2 章の 4 つの命令の後 (「- 4 が走らせる命令は `Makefile` の `check-ui` に在る。」の行の前) に、行を足す:

```
- 2〜4 を続けて行い、結果を数行にまとめる命令: `make verify` (画面を変えていない時は `tools/verify/verify.py run --tests-only`、worktree は `--repo <場所>`)。15 分ほどかかるので run_in_background で走らせる。ほかの重い仕事とは、`tools/heavy/heavy.py` の順番待ちで分かれる。落ちた時は、落ちた行とアプリの終了コードが出る。出来ている出力のまとめは `tools/verify/verify.py summary <ファイル>`。絵は、この命令では見ないので、5 の通りに目で見る。
```

## 置き換え 16 (仕事の間、Mac 本体が自動で眠らないようにした分。2026-12-26。置き換え 1〜15 を当てた後の文に、足す)

### 16a (3 章。置き換え 14a で足した段落の後に、段落を足す)

```
2026-12-26 から、仕事の間 Mac 本体を眠らせない仕組みの確認 `AWAKE CHECK OK` が足された (`UILoadAwakeCheck.swift`。`MODELS CHECK` のすぐ後。音も絵も無く、窓も足さない)。出る OK の行は `CHECK OK` 27 行と `UI LOAD OK` で、合わせて 28 個になる。仕事が在る間 (`AppModel.isBusy`) だけ、アプリが macOS への知らせを 1 つ持つ事を、アプリ自身の状態 (`held`・`begins`・`ends`) と、macOS の一覧 (`pmset -g assertions` に出る物と同じ) の両方で見る。`AWAKE:` の段は 7 つ。仕事が終わった後も、アプリは 15 秒 (`WorkActivity.linger`) だけ知らせを持ったままにする (結果の保存は、仕事が終わった 1 秒ほど後に走る為)。確認は、初めに `linger` を 0 (すぐ終える) にして段 1〜4 を見て、段 5・6 は 2 秒で見て、段 7 で元に戻す:
  - `nothing is held when no work is left`: 仕事が無い時は、知らせを持たず、一覧にも無い。
  - `work starts one hold`: 仕事が 1 つ始まると、知らせが 1 つ始まる。
  - `more work does not start a second hold`: 仕事が 2 つになっても、先の 1 つが終わっても、知らせは同じ 1 つのまま。
  - `the hold ends with the work`: 最後の仕事が終わると、知らせも終わり、一覧から消える。
  - `the hold stays for a while after the work ends`: 仕事が終わっても、`linger` の間は同じ知らせを持ったままで、その後に消える (`held for 2.09 s` のように、持っていた長さが出る。`0.05 s after the work ended:` は、仕事を終えてから初めに見た時刻)。
  - `work that comes back in that time keeps the same hold`: その間に仕事が戻ると、始め直さずに同じ知らせのまま続き、前の待ちでは終わらない。
  - 上の 2 つの段は、仕事を終えた後の見直しが 1.5 秒以上遅れた回 (Mac が一時止まった回) を、数えずに、3 回までやり直す (遅れて見ると、知らせが決めた長さだけ残ったのか、すぐ終わったのかを見分けられない為)。やり直して通った時は、行の終わりに `1 earlier try was not counted (the look came too late to tell)` が付くので、その行を報告する。3 回とも遅れた時は、`could not tell: …` と出て FAILED になる。これはアプリの不具合ではなく、見られなかった印なので、もう一度走らせる。
  - `the state is the same as before the check`: 確認が変えた物が、始める前に戻っている。
  段の前に、物差しの 1 行 `AWAKE: the system's list shows one activity as: 1 x PreventUserIdleSystemSleep` が出る (その場で知らせを 1 つ直に始めて測った形。後の段は、これと同じ形かを見る)。一覧が使えない環境では、代わりに `AWAKE: note: the system's list is not usable here (<訳>); only the app's own state was checked` が出て、アプリ自身の状態だけで合否を決める。この行が出た時は、「macOS の一覧は見ていない」と報告する。落ちると `AWAKE CHECK FAILED: <段の名前>` で、終了コード 7。
```

### 16b (2 章。置き換え 12a で足した「1 つの段だけを見る時」の項目の後に、項目を足す)

```
- `--only` の段は、`training` と `awake` の 2 つ。`awake` は音声も絵も要らない: `build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-ui-load 300 --only awake` (段だけなら十数秒。音は出ない。成功の終わりは `PARTIAL CHECK OK (awake)` と終了コード 0、失敗は 7)。いつ使うか: `AppModel.isBusy`・`followWorkActivity`・`WorkActivity` を変えた時。
```

### 16c (3 章の終了コードの表の 7 の行。置き換え 12d で直した行)

`TRAINING CHECK FAILED: <段の名前>` の後に、`・` で区切って、次を足す:

```
`AWAKE CHECK FAILED: <段の名前>`
```

### 16d (4 章。置き換え 10e で足した「Mac の画面が眠っている間は…」の段落の後に、段落を足す)

```
`892787f` (2026-12-26) より後のアプリは、仕事の間、仕事中である事を macOS に知らせる。確認用の起動は、初めから終わりまで仕事が在る形なので、裏から起こしても、優先度が 4 (App Nap) まで下がらない (画面が眠っている間は、起動の 30 秒ほど後に 28 へ下がる。画面が点いていて人が居ない時も、28 の回が混ざる)。行を足す操作は、遅くならなかった (2026-12-27 の夜、画面が眠っている間の 300 行を、かわるがわる 2 回ずつ: 知らせの在るアプリは `append 1 segment …` が 48.4・48.3 ms、300 行をいっぺんに足す操作が 54.2・52.3 ms。知らせの無いアプリは 113.3・102.4 ms と 203.9・191.4 ms で、優先度は 4 に下がった)。上の「3〜6 倍」は、`892787f` より前のアプリの値。`892787f` より前のアプリと値を比べる時は、両方に `-NSAppSleepDisabled YES` を付ける (前のアプリだけが遅くなる為)。
```

### 16e (3 章。「複数が失敗しても、返る終了コードは 1 つだけ」の項目の後に、項目を足す)

```
- いくつもの確認が「no visible main window」(`window false`・`a main window is shown: NG` も同じ) で落ち、絵が途中から `screenshot failed` になった時は、アプリを疑う前に、確認の間にアプリが外から隠されていないかを見る: `/usr/bin/log show --start "<始めの時刻>" --end "<終わりの時刻>" --style compact --predicate 'process == "Kikimimi" AND eventMessage CONTAINS "DoHide"'` (`log` は、シェルの組み込みと名前が重なるので、道を全部書く)。行が在れば、ほかのプログラムが、アプリに「隠す」をさせている (2026-12-27 に 1 回: 7 分の間に 11 行。同じ Mac で、画面を操作する道具が動いていた。通った回は 0 行)。アプリが自分を隠すのは、実験の段 (`UI LOAD: experiment …` の行が出る回) だけ。この記録は、1 日ほどで消えるので、落ちたら、すぐ見る。確認の出力には、隠された事を言う行は、まだ無い。
```
