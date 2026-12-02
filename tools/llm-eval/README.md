# 本物の聞き取りで、監査を測る (`tools/llm-eval/`)

監査 (聞き取りミスの見直し) を測る問題集のうち、`Tests/Fixtures/llm-eval/context.json`・`context-long.json` は、
誤りを手で仕込んだ物です。ここの道具は、**本物の音声認識が出した誤り**で測るための問題集
(`Tests/Fixtures/llm-eval/context-tts.json`) を作ります。

考え方: 正しい文を、macOS の読み上げ (`say`) で音声にする → アプリの文字起こし (Whisper) に掛ける →
出てきた聞き取りと、元の正しい文を比べて、違った所を「聞き取りミス」として拾う。
読み上げの音声はきれいですが、Whisper は、同じ音の語の漢字 (講演 / 公演 / 公園、機会 / 機械) を、よく取り違えます。

## 作り方

```bash
make app
mkdir -p "$TMPDIR/kikimimi-tts"
/usr/bin/python3 -I tools/llm-eval/make_tts.py "$PWD" "$TMPDIR/kikimimi-tts"      # 正しい文を、場面ごとのテキストにする
tools/llm-eval/run_tts.sh "$PWD" "$TMPDIR/kikimimi-tts"                            # say で音声にし、--selftest-whisper で文字起こしする
/usr/bin/python3 -I tools/llm-eval/align.py "$TMPDIR/kikimimi-tts" build/context-tts.json tools/llm-eval/context-tts.skip.tsv
```

- `make_tts.py`: `context.json`・`context-long.json` の `expected` (正しい文) を、場面ごとに `<場面>.txt` に書き、`index.tsv` (場面と言語) を作ります。
- `run_tts.sh`: 日本語は Kyoko、英語は Samantha の声で、16 kHz の WAV にし、`--selftest-whisper <音声> --model <large-v3-turbo-q5_0> --languages <言語> --report <場面>.whisper.json` を走らせます。音声認識のモデルは、アプリが取得した物 (`~/Library/Application Support/Kikimimi/Models/`) を読むだけです。本物の設定とライブラリには触れません。
- `align.py`: 文字起こしの区間を、そのまま 1 行にし (行の切り方・句読点・数の書き方は、Whisper のまま)、字の並びを元の文と比べて、「置き換え」の所だけを拾います。句読点・空白・数だけの違い、字を足した・消しただけの違いは拾いません。拾った違いは、1 行ずつ出します (`場面<TAB>聞き取った語<TAB>正しい語 | 行`)。
- **人が見る所**: 出てきた違いのうち、聞き取りミスでない物 (漢字とかなの書き方の違い: 時 / とき、人参 / にんじん など) を、「採らない一覧」(`context-tts.skip.tsv`。1 行は `場面<TAB>聞き取った語<TAB>正しい語`) に書いて、もう 1 度 `align.py` を走らせます。残った違いが、問題集の「誤りの行」になります。

## 測り方

```bash
M=~/Library/Application\ Support/Kikimimi/Models/LLM/qwen3.5-4b.gguf
build/Kikimimi.app/Contents/MacOS/Kikimimi --eval-llm "$M" --set Tests/Fixtures/llm-eval/context-tts.json --report build/eval-tts.json
KIKIMIMI_AUDIT_LAB="context=0" build/Kikimimi.app/Contents/MacOS/Kikimimi --eval-llm "$M" --set Tests/Fixtures/llm-eval/context-tts.json --report build/eval-tts-old.json
```

- 2 つ目は、設定「同じ音の語を、話の流れで見直す」を切にした時 (前の作り) の点です。`KIKIMIMI_AUDIT_LAB` は、`--eval-llm` の時だけ読みます (項目は `Sources/KikimimiCore/LLM/AuditLab.swift` の頭)。
- `KIKIMIMI_AUDIT_LAB="context=1"` を付けると、点は同じで、標準エラーに、どの段で何が起きたか (話題・穴埋めの問いと答え・評価役の票・音の関門) が出ます。弱みの訳を調べる時に使います。

## 今の問題集 (2026-12-02 に作った物)

- 18 場面・164 行。誤りの行 13・正しい行 151。モデルは `ggml-large-v3-turbo-q5_0.bin`。
- 出た誤り: 講演 → 公演・公園、題 → 台、天気予報 → 電気予報、箸 → 端、異動 → 移動、後任 → 公認、機会 → 機械 (2 か所)、刷る → する、工場長 → 工場町、近く → 四角、保証 → 保障、支持 → 指示、flower shop → flour shop。
- 英語の区間は、文の途中で切れています (Whisper の区間のまま)。監査は、その形の行を受け取ります。

## 分かっている限り

- 読み上げの声は 1 つずつで、雑音も、言いよどみも在りません。人の話し声の誤りとは、分布が違います。
- 「正しい語」は、元の文の語です。聞き取りのほうも文として通る所 (「社長の指示を得て」「flour shop」) は、人が聞いても決めにくい誤りです。
- 文字起こしは、同じ音声でも、モデルと設定で変わります。問題集を作り直すと、誤りの行は入れ替わります。
