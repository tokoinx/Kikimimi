#!/bin/bash
# 場面ごとのテキストを、say で音声 (16 kHz の WAV) にし、アプリの --selftest-whisper で文字起こしする。
# 使い方: run_tts.sh <リポジトリの場所> <音声のフォルダ (index.tsv と <場面>.txt が在る)>
# 本物の設定・ライブラリには触れない (音声認識のモデルは、読むだけ)。
REPO="$1"; DIR="$2"
BIN="$REPO/build/Kikimimi.app/Contents/MacOS/Kikimimi"
MODEL="$HOME/Library/Application Support/Kikimimi/Models/ggml-large-v3-turbo-q5_0.bin"
while IFS=$'\t' read -r ID LANG; do
  [ -z "$ID" ] && continue
  if [ "$LANG" = "ja" ]; then VOICE=Kyoko; else VOICE=Samantha; fi
  say -v "$VOICE" -f "$DIR/$ID.txt" -o "$DIR/$ID.wav" --file-format=WAVE --data-format=LEI16@16000 || { echo "$ID: say failed"; continue; }
  "$BIN" --selftest-whisper "$DIR/$ID.wav" --model "$MODEL" --languages "$LANG" --report "$DIR/$ID.whisper.json" > "$DIR/$ID.whisper.log" 2>&1
  echo "$ID: whisper exit $?"
done < "$DIR/index.tsv"
