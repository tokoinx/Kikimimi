#!/bin/bash
# 安全な起動 (前の起動が、保存した結果の読み込みの途中で終わった時に、読み込む前に選ばせる) を、確認用の起動で確かめる。
#
# 使い方: tools/monkey/run_safe_launch.sh <作業フォルダ>
#   作業フォルダは、リポジトリの外の一時フォルダ (例: "$TMPDIR/kikimimi-monkey")。
# 場面 (どれも、ふつうの結果 3 件の、新しい一時のライブラリで、`--selftest-launch 8` を続けて起こす):
#   A: 1 回目 = 2 件目 (フォルダの名前の順) を読む直前にわざと落ちる → 印が残り、読んでいた ID がその結果。
#      2 回目 = 「その結果をとっておいて、読み込む」→ その 1 件だけ document.unreadable-… になり、2 件を読む。印は消える。
#      3 回目 = 何も付けない → 印は無く (no leftover state)、2 件を読む。
#   B: 1 回目 = 一覧に入れた直後にわざと落ちる → 印が残る (段階 showing)。
#      2 回目 = 「読み込まずに開く」→ 0 件を読み、どのファイルも名前が変わらない。印は消える。
#      3 回目 = 何も付けない → 3 件を読む。
#   C: 1 回目は A と同じ。2 回目 = 「保存した結果を読み込む」→ 3 件を読み、何もとっておかない。印は消える。
# 出力: 場面ごとに 1 行 (ok か FAILED と訳 | 回ごとの終了コードと見た事)。
#   終わりに、本物の設定が変わっていないかを 1 行で出す (0 lines でなければ、README の「後片付け」を読む)。
# 道具の終了コード: どれかの場面が思ったとおりでなければ 1、全部そうなら 0 (飛ばした場面は数えない)。
#
# 守る事: アプリは、`--selftest-launch` と一時のライブラリ (KIKIMIMI_LIBRARY_DIR) でだけ起こす。
# 動いているアプリが在る時は、その場面を飛ばす (止めない)。わざと落とす回 (A・C の 1 回目、B の 1 回目) は、
# ~/Library/Logs/DiagnosticReports/ に記録が 1 つずつ残る。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
WORK="${1:?usage: run_safe_launch.sh <work folder>}"
BIN="$REPO/build/Kikimimi.app/Contents/MacOS/Kikimimi"
mkdir -p "$WORK/safe-launch" "$WORK/models-empty"
defaults read local.kikimimi.app > "$WORK/defaults-before.txt" 2>&1
# 回ごとに、新しいフォルダを使う
RUN="$(date +%Y%m%d-%H%M%S)"
OUT="$WORK/safe-launch/$RUN"
mkdir -p "$OUT"
# 思ったとおりでなかった場面の数 (道具の終了コードにする)
FAILED=0

# ふつうの結果 3 件のライブラリを作る
make_library() {
  mkdir -p "$1"
  for i in 1 2 3; do
    /usr/bin/python3 -I "$HERE/make_hostile_library.py" "$1" baseline >> "$1.ids" 2>&1
  done
}

# 結果のフォルダの名前 (ID) を、アプリが読む順 (名前の順) に並べた中の、n 番目
nth_id() {
  find "$1" -mindepth 1 -maxdepth 1 -type d | sed 's#.*/##' | grep -E '^[0-9A-F]{8}-' | sort | sed -n "${2}p"
}

# アプリを 1 回起こす: launch <ライブラリ> <回の名前> [環境変数=値 ...]。終了コードを CODE に入れる
launch() {
  local lib="$1" name="$2"
  shift 2
  env "$@" KIKIMIMI_LIBRARY_DIR="$lib" KIKIMIMI_MODELS_DIR="$WORK/models-empty" \
    "$BIN" --selftest-launch 8 --report "$OUT/$name.report" > "$OUT/$name.log" 2>&1
  CODE=$?
}

# 報告の中の行を探す (在れば 0)
has_line() { grep -a -q -F "$2" "$OUT/$1.report" 2>/dev/null; }
# 印の段階 (無ければ none)
mark_stage() {
  [ -f "$1/launch-state.json" ] || { echo none; return; }
  grep -a -o '"stage" : "[a-z]*"' "$1/launch-state.json" | sed 's/.*: "//; s/"//'
}
# 印に書いてある、読んでいた結果の ID (無ければ空)
mark_id() { grep -a -o '"readingID" : "[0-9A-F-]*"' "$1/launch-state.json" 2>/dev/null | sed 's/.*: "//; s/"//'; }
# 報告の「読み込んだ数」
loaded_count() { grep -a -o 'SAFE LAUNCH: loaded [0-9]*' "$OUT/$1.report" 2>/dev/null | sed 's/.* //'; }
aside_count() { find "$1" -name 'document.unreadable-*' | wc -l | tr -d ' '; }
doc_count() { find "$1" -name 'document.json' | wc -l | tr -d ' '; }

# 1 回目に、2 件目を読む直前で落とす (A と C で同じ)。WHY に、思ったとおりでなかった訳を足す
crash_on_second() {
  local lib="$1" scene="$2"
  launch "$lib" "$scene-1" KIKIMIMI_SELFTEST_CRASH_ON_READ="$SECOND"
  [ "$CODE" -ne 0 ] || WHY="$WHY run 1 did not crash;"
  [ "$(mark_stage "$lib")" = "reading" ] || WHY="$WHY run 1 left stage $(mark_stage "$lib");"
  [ "$(mark_id "$lib")" = "$SECOND" ] || WHY="$WHY run 1 left result $(mark_id "$lib");"
  NOTE="run 1 exit $CODE, mark $(mark_stage "$lib") $(mark_id "$lib" | cut -c1-8)"
}

scene_a() {
  local lib="$OUT/lib-A"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" A
  launch "$lib" A-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=set-aside
  [ "$CODE" -eq 0 ] || WHY="$WHY run 2 exit $CODE;"
  has_line A-2 "LAUNCH SELFTEST OK" || WHY="$WHY run 2 has no LAUNCH SELFTEST OK;"
  has_line A-2 "SAFE LAUNCH: the last launch did not finish (stage reading, result $SECOND); choice set-aside" \
    || WHY="$WHY run 2 has no set-aside line for the second result;"
  [ "$(loaded_count A-2)" = "2" ] || WHY="$WHY run 2 loaded $(loaded_count A-2);"
  # とっておいた 1 件は、読めなかった件数に数えず、知らせの別の段で言う (そのファイルは「Finder で表示」に入る)
  has_line A-2 "SAFE LAUNCH: notice: set aside by the choice yes, unreadable 0, newer 0; files for Show in Finder 1" \
    || WHY="$WHY run 2 notice is not the set-aside paragraph alone;"
  [ "$(aside_count "$lib")" = "1" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  [ "$(find "$lib/$SECOND" -name 'document.unreadable-*' | wc -l | tr -d ' ')" = "1" ] \
    || WHY="$WHY the second result was not the one set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, loaded $(loaded_count A-2), set aside $(aside_count "$lib"), mark $(mark_stage "$lib")"
  launch "$lib" A-3
  [ "$CODE" -eq 0 ] || WHY="$WHY run 3 exit $CODE;"
  has_line A-3 "SAFE LAUNCH: no leftover state" || WHY="$WHY run 3 found a leftover;"
  [ "$(loaded_count A-3)" = "2" ] || WHY="$WHY run 3 loaded $(loaded_count A-3);"
  NOTE="$NOTE | run 3 exit $CODE, $(grep -a -o -m1 'SAFE LAUNCH: no leftover state' "$OUT/A-3.report" || echo 'leftover'), loaded $(loaded_count A-3)"
}

scene_b() {
  local lib="$OUT/lib-B"
  make_library "$lib"
  WHY=""
  launch "$lib" B-1 KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD=1
  [ "$CODE" -ne 0 ] || WHY="$WHY run 1 did not crash;"
  [ "$(mark_stage "$lib")" = "showing" ] || WHY="$WHY run 1 left stage $(mark_stage "$lib");"
  NOTE="run 1 exit $CODE, mark $(mark_stage "$lib")"
  local before after
  before="$(find "$lib" -type f | sort)"
  launch "$lib" B-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=skip
  after="$(find "$lib" -type f | sort)"
  [ "$CODE" -eq 0 ] || WHY="$WHY run 2 exit $CODE;"
  has_line B-2 "LAUNCH SELFTEST OK" || WHY="$WHY run 2 has no LAUNCH SELFTEST OK;"
  has_line B-2 "SAFE LAUNCH: the last launch did not finish (stage showing, result unknown); choice skip" \
    || WHY="$WHY run 2 has no skip line;"
  [ "$(loaded_count B-2)" = "0" ] || WHY="$WHY run 2 loaded $(loaded_count B-2);"
  # 印が消えた事のほかに、ファイルの名前が変わっていない (印の 1 つを除いて同じ)
  [ "$(echo "$before" | grep -v launch-state.json)" = "$(echo "$after" | grep -v launch-state.json)" ] \
    || WHY="$WHY run 2 renamed or added files;"
  [ "$(aside_count "$lib")" = "0" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, loaded $(loaded_count B-2), set aside $(aside_count "$lib"), documents $(doc_count "$lib"), mark $(mark_stage "$lib")"
  launch "$lib" B-3
  [ "$CODE" -eq 0 ] || WHY="$WHY run 3 exit $CODE;"
  has_line B-3 "SAFE LAUNCH: no leftover state" || WHY="$WHY run 3 found a leftover;"
  [ "$(loaded_count B-3)" = "3" ] || WHY="$WHY run 3 loaded $(loaded_count B-3);"
  NOTE="$NOTE | run 3 exit $CODE, loaded $(loaded_count B-3)"
}

scene_c() {
  local lib="$OUT/lib-C"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" C
  launch "$lib" C-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=load
  [ "$CODE" -eq 0 ] || WHY="$WHY run 2 exit $CODE;"
  has_line C-2 "LAUNCH SELFTEST OK" || WHY="$WHY run 2 has no LAUNCH SELFTEST OK;"
  has_line C-2 "SAFE LAUNCH: the last launch did not finish (stage reading, result $SECOND); choice load" \
    || WHY="$WHY run 2 has no load line;"
  [ "$(loaded_count C-2)" = "3" ] || WHY="$WHY run 2 loaded $(loaded_count C-2);"
  [ "$(aside_count "$lib")" = "0" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, loaded $(loaded_count C-2), set aside $(aside_count "$lib"), mark $(mark_stage "$lib")"
}

for scene in A B C; do
  if pgrep -x Kikimimi > /dev/null; then echo "$scene: SKIPPED (Kikimimi is running)"; continue; fi
  NOTE=""
  WHY=""
  case "$scene" in
    A) scene_a ;;
    B) scene_b ;;
    C) scene_c ;;
  esac
  if [ -z "$WHY" ]; then
    echo "$scene: ok | $NOTE"
  else
    echo "$scene: FAILED ($WHY) | $NOTE"
    FAILED=$((FAILED + 1))
  fi
done

defaults read local.kikimimi.app > "$WORK/defaults-after.txt" 2>&1
echo "REAL SETTINGS DIFF: $(diff "$WORK/defaults-before.txt" "$WORK/defaults-after.txt" | wc -l | tr -d ' ') lines"
[ "$FAILED" -eq 0 ] || exit 1
