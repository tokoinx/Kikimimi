# 言語の判定の測りに使う音声 (language-clips)

話している言語の判定 (`--selftest-language`) を測る為の音声を、この Mac の読み上げ (`say`) で作り直す道具です。
2026-12-08 に、作り直した 30 個 (27 個と長い 3 個) の `shasum -a 256` が、その日に測った物と全部同じ事を確かめました (同じ Mac・同じ声の版で、1 回)。

## 音声をリポジトリに入れない理由

macOS の使用許諾 (`/Library/Documentation/License.lpdf`) の 2.F「Voices」で、システムの声を公開したり、再配布したりする事が認められていません。
その為、リポジトリには作り方 (台本・読み上げる文・期待の表・この説明) だけを入れます。
`make.sh` は、出力フォルダがリポジトリの中だと、断って止まります。

## 中身

| ファイル | 役目 |
|---|---|
| `make.sh` | 読み上げ → 16 kHz・1 ch の wav に直す → `derive.py` を呼ぶ |
| `derive.py` | 16 言語の wav から、混ざり・無音・音楽などと、長い 3 個を作る |
| `text/<コード>.txt` | 読み上げる文 (16 言語) |
| `expect.json` | 27 個の期待の表 |
| `expect-long.json` | 長い 3 個の期待の表 |

## 使い方

```sh
tools/language-clips/make.sh "$TMPDIR/kikimimi-language-clips"          # 27 個 (約 35 MB)
tools/language-clips/make.sh "$TMPDIR/kikimimi-language-clips" --long   # 加えて長い 3 個 (約 345 MB)
```

- `<出力>/wav/` に 27 個と `expect.json`、`--long` の時は `<出力>/long/` に 3 個と `expect.json` が出来ます。
- 16 の声 (Kyoko・Samantha・Tingting・Yuna・Mónica・Thomas・Anna・Alice・Luciana・Milena・Linh・Kanya・Damayanti・Xander・Lekha・Majed) が要ります。
  足りない時は名前を出して止まるので、「システム設定 → アクセシビリティ → 読み上げコンテンツ → システムの声 → 声を管理」から入れてください。
- 音は鳴りません (`say` は、ファイルに書き出すだけ)。

## 測り方

アプリを作ってから、リポジトリの一番上で:

```sh
build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language "$TMPDIR/kikimimi-language-clips/wav"
```

- 短い録音でも、時間を惜しまずに判定させる: `--short-speech 0` を足す (既定では、発話が 150 秒に満たない録音は、固定の設定では判定せず、自動では窓 1 つだけで決める。27 個は、どれも短いので、決まりそのものを見る時は、これを付ける)。
- 長い 3 個: フォルダを `"$TMPDIR/kikimimi-language-clips/long"` にする。
- ほかのモデルで測る: `--model <bin> --vad <bin>` を足す。
- 結果を表に残す: `--report <json>` を足す。

## `expect.json` の読み方

ファイル名ごとに、正しい答えを書いてあります。

- `outcome`: `single` (1 つの言語) ・ `mixed` (いくつかの言語が混ざる) ・ `noSpeech` (話し声が無い)
- `languages`: 期待する言語のコード (`noSpeech` の時は無い)
- `also`: これでも正しいとする、ほかの答え (例: 英語の前置きが短い物は、`ja` の `single` でも可)
- `note`: 説明 (判定には使わない)

## 27 個の中身

| 種類 | ファイル | 中身 |
|---|---|---|
| 16 言語 | `ja` `en` `zh` `ko` `es` `fr` `de` `it` `pt` `ru` `vi` `th` `id` `nl` `hi` `ar` | それぞれの言語の文の読み上げ (30〜55 秒ほど) |
| 混ざり 4 | `mix-enintro-ja` | 英語 12 秒 + 無音 0.6 秒 + 日本語 |
| | `mix-ko-en` | 韓国語 + 無音 0.6 秒 + 英語 |
| | `mix-ja-ko` | 日本語 + 無音 0.6 秒 + 韓国語 |
| | `mix-zh-ja-zh` | 中国語 15 秒 + 日本語 15 秒 + 中国語の残り (間に無音 0.5 秒) |
| 無音や音楽だけ 4 | `silence30` `noise30` `tone30` `music30` | 無音・雑音・440 Hz の音・分散和音を、それぞれ 30 秒 |
| ほか 3 | `silence20-ko` `music20-ko` | 無音 / 分散和音 20 秒の後に韓国語 |
| | `short-ko-4s` | 韓国語の頭 4 秒だけ |

長い 3 個 (`--long`):

| ファイル | 中身 |
|---|---|
| `ko-60min` | 韓国語をくり返して 60 分 |
| `ja30-ko30` | 日本語 30 分 + 韓国語 30 分 |
| `enintro60-ja-28min` | 英語 60 秒 + 日本語 27 分 (先頭 30 秒だけで決める判定が、英語と誤る場面) |

## 限り

- 合成の声なので、人の録音 (訛り・言いよどみ・重なり・周りの音) より、甘い測りになります。
- 声の版が違う Mac (macOS の版や、声の入れ直し) では、音が少し違う事が在ります。その時は、前の結果と数字がずれても、道具の誤りとは限りません。
- 測った値は `docs/DECISION-ENGINE.md` の 5.1 の終わりに在ります。

## 混ざりの確かめ (2 段) の測り

「日本語と英語の混ざりの確かめ」(`Sources/KikimimiCore/MixedLanguage/MixedProbe.swift`) は、選んだ区切りの半分 (8 個以上。1 つおきで、真ん中で 1 つずらした位置) を先に判定し、全部が同じ 1 つの言語で、もう一方の言語の確率がどれも 0.05 未満なら、そこで止めます (2 段)。
その値 (半分・8 個・0.05) を決めた測りを、後で作り直せるようにする為の道具です。
5 分の音声 20 個を作り、全部を判定した結果から、初めに見る数と気配のしきい値を変えた時に、決めが変わるかを数えます。

### 中身

| ファイル | 役目 |
|---|---|
| `mixes.py` | `make.sh` の `ja.wav`・`en.wav` と `Tests/Fixtures/mixed-en-ja.wav` から、5 分の音声 20 個と `manifest.json` (本当の言語の時刻) を作る。出力フォルダがリポジトリの中なら、断って止まる |
| `staging.py` | `--report` の json (区切りごとの確率) から、初めに見る数 (1/2・1/3・1/4。下限は `--floor`、既定 8) と気配のしきい値 (0.02〜0.25) を変えた時に、全部を見る決め方と結果が変わるかを数える。初めの段の位置は `--pattern` で選ぶ (既定 `split` = アプリの今の位置。1 つおきに、真ん中で 1 つずらす。`even` = 前の、全体に均等な位置)。`--self-test` で、`split` の位置がアプリの試験の表と同じかを確かめる (入力は要らない) |
| `compare.py` | `--report` の json 2 つを、行ごとに比べる (決め・判定した区切りや窓の数・同じ区切りの確率) |

### 手順

リポジトリの一番上で、上から順に (1 行に 1 命令):

```sh
tools/language-clips/make.sh "$TMPDIR/kikimimi-language-clips"
/usr/bin/python3 -I tools/language-clips/mixes.py "$TMPDIR/kikimimi-language-clips/wav" Tests/Fixtures/mixed-en-ja.wav "$TMPDIR/kikimimi-language-mixes"
make app
build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language "$TMPDIR/kikimimi-language-mixes" --model <ggml の Whisper モデル> --vad <silero のモデル> --probe-all --report "$TMPDIR/kikimimi-mixes-all.json"
/usr/bin/python3 -I tools/language-clips/staging.py --self-test
/usr/bin/python3 -I tools/language-clips/staging.py "$TMPDIR/kikimimi-mixes-all.json" "$TMPDIR/kikimimi-language-mixes/manifest.json"
```

1. `make.sh`: 元の `ja.wav`・`en.wav` を作る (前から在る道具。上の「使い方」)。
2. `mixes.py`: 5 分の音声 20 個 (合わせて 190 MB ほど) と `manifest.json` を作る。
3. `make app` の後、全部を判定する形で測る (M1・Large v3 Turbo で 25 分ほど)。`--probe-all` を付けないと、初めの段で止まった音声は、判定した半分しか入らないので、`staging.py` で正しく数えられません。
4. `staging.py`: 初めに `--self-test` で、道具の位置がアプリと同じか (`SELF-TEST OK`) を見てから、表を出す。区切りごとの判定も見る時は `--detail`、下限を変える時は `--floor N`、前の均等な位置で数える時は `--pattern even` を足す (既定は `--pattern split` = アプリの今の位置。この時だけ、出力の 1 行目に `pattern: split …` が付く)。
5. 決まりを変えた前と後を比べる時は、`--probe-all` を付けずに、前のアプリと後のアプリで `--report` を作り、次で比べる:

```sh
/usr/bin/python3 -I tools/language-clips/compare.py <前の json> <後の json>
```

Whisper を使う測り (`--selftest-language`・`--selftest-whisper`) は、1 度に 1 つだけ走らせてください。この Mac (M1・16 GB) で 2 つ同時に走らせた時は、どちらも、7 分ほど、ほとんど進みませんでした (5 分の音声の VAD が、2.4 秒から 424 秒に。2026-12-09)。

### 20 個の中身 (名前の読み方)

- 頭の文字: `s-` = この Mac の読み上げ (Kyoko・Samantha)、`r-` = 試験の音声 (FLEURS の朗読) から切った日本語 4 文と英語 9 句。
- `ja`・`en` = 1 つの言語だけ。
- `ja-en10s`・`ja-en20s`・`ja-en30s` = 日本語に英語を 1 文ずつ散らす (狙いの割合 1 割・2 割・3 割)。
- `ja-en10b`・`ja-en20b` = 英語を 1 か所にまとめる。
- `en-ja…` = 英語に日本語 (散らし方は上と同じ)。
- `alt11` = 1 文ずつの交互、`alt21` = 日本語 2 文に英語 1 文。
- 文の間は 0.45〜0.7 秒 (4 回に 1 回は 0.9〜1.5 秒)。乱数は音声の名前ごとに決まるので、同じ元からは、いつも同じ物が出来ます。

### `manifest.json` の形

音声の名前ごとに:

- `seconds`: 音声の長さ (秒)
- `ja`・`en`: それぞれの言語を話している秒数
- `en_share`: 話している時間のうちの、英語の割合
- `truth`: `[始め, 終わり, 言語]` の並び (文ごとの、本当の言語の時刻)

### 2026-12-08 に測った値の要点

- 前の位置 (全体に均等) で数えた値です。同じ表を出すには、`staging.py` に `--pattern even` を付けます。
- Large v3 Turbo・M1。選んだ区切りは合わせて 373 個。
- 全部を判定する決めは「混ざっている」11 個・「混ざっていない」9 個。
- 初めに半分 (下限 8)・気配 0.05 では、決めた位置で 20 個とも決めが変わらず、位置をずらした全部の選び方でも、見落としは 11 個のうち 1 個 (17 通りのうち 2 通り)。
- 細かい事は `docs/DECISION-ENGINE.md` の 5.1 の終わりに在ります。

2026-12-09 に、`mixes.py` で作り直した 20 個と `manifest.json` の `shasum -a 256` が、12-08 に測った物と 21 個とも同じ事を確かめました (同じ Mac・同じ元の `ja.wav`・`en.wav` で、2 回)。

### 2026-12-09 に数えた値の要点 (3 つのモデル。初めの段の位置の直し)

同じ 20 個を、軽量版の 2 つのモデルでも、全部を判定して測りました (`--probe-all`)。下は、`staging.py` の終わりの表の、`1/2 0.05` (初めに半分・気配 0.05) の行の値です。

| モデル | `--pattern` | 位置をずらすと見落とす「混ざっている」音声 | 決めた位置で、決めが変わる数 | 判定の数 (決めた位置) |
|---|---|---|---|---|
| Large v3 Turbo | `even` (前の位置) | 0.118 (11 個のうち) | 0 | 337 / 373 |
| Large v3 Turbo | `split` (今の位置) | 0.000 (11 個のうち) | 0 | 337 / 373 |
| Large v3 Turbo 軽量版 | `even` | 0.118 (12 個のうち) | 0 | 337 / 373 |
| Large v3 Turbo 軽量版 | `split` | 0.000 (12 個のうち) | 0 | 329 / 373 |
| Large v3 軽量版 | `even` | 0.618 (11 個のうち) | 0 | 337 / 373 |
| Large v3 軽量版 | `split` | 0.000 (11 個のうち) | 0 | 337 / 373 |

- 「位置をずらすと見落とす」の数は、音声ごとの「見落とす選び方の割合」を足した物です (0.118 = 1 個の音声で、17 通りのうち 2 通り)。位置をずらした選び方は、同じ形のまま、位置だけをずらした物です (`split` は、両方の半分を同じだけずらす。24 個なら 3 通り)。
- 前の位置では、Large v3 軽量版で、1 文ずつ交互の `s-alt11` が、2 通りのうち 1 通りで見落としになりました (気配の在る区切り 6 個が、全部、偶数番目だった為)。これを受けて、アプリの位置を、今の形 (1 つおきで、真ん中で 1 つずらす) に直しました。
- 上の表は、全部を判定した確率から数えた値です。同じ日に、軽量版の 2 つでも、段を踏む形のアプリ (`69101fa`) を、同じ 20 個で走らせ、全部を判定した報告と `compare.py` で比べました: 2 つとも、80 行の決めは同じで、自動の設定の 20 行で判定した数の合計は、表と同じ 337 個・329 個でした (通しの文字起こしは、Large v3 Turbo でだけ走らせました)。

### この 20 個の限り

- どれも、同じ文のくり返しです。言語の判定だけの診断 (`--selftest-language`) は、文字にしないので、関わりません。
- 通しの文字起こし (`--selftest-whisper`) の測りには、向かない物が在ります。アプリの「同じ文の繰り返しを取り除く」(2〜3 文の組が 3 周以上続くと、初めの 1 周だけ残す) が、本物の発話を消す為です。`r-en` (同じ 3 文のくり返し) では、32 行のうち 5 行しか残らず、それを「VAD が音を落とした」と見て、VAD なしでのやり直しが走りました (秒は 2 回分になり、結果は 19 行)。通しで測る時は、出力の `VAD: sound was dropped …` の行と、途中で出た行の数・結果の行の数を見比べてください。12-08 に通しで測った 6 個 (この 20 個のうちの 5 個と、長い音声から切った 5 分の 1 個) のうち、やり直しが走ったのは `r-en` だけでした。
