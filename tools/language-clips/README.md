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
