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
# 場面 D〜J は、本物の窓のボタンを、確認用の起動の中で機械に押させる (KIKIMIMI_SAFE_LAUNCH_CHOICE=press-… ・wait):
#   D: 1 回目は A と同じ。2 回目 = 既定のボタンを押す → 既定のボタンが「その結果をとっておいて、読み込む」で、2 件を読み、1 件をとっておく。
#   E: 1 回目は B と同じ。2 回目 = 既定のボタンを押す → 既定のボタンが「保存した結果を読み込む」で、3 件を読む。
#   F: 1 回目は A と同じ。2 回目 = 「読み込まずに開く」を押す → 0 件。ファイルは、どれも元のまま。
#   G: 印なし。一覧に入れた 1 秒後に、ふつうの終了 (KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1) → 印が無い。次の起動は no leftover state。
#   H: 1 回目は A と同じ。2 回目 = 窓を出したまま (wait) で、1 秒後にふつうの終了 → 印は残っている (まだ選んでいないので)。
#      (macOS は、シートが出ている間、ふつうの終了を断る。その時は、終了の時に呼ぶ印の始末をじかに呼び、印が残る事を見る)
#   I: 結果 2 件と、読めないファイル 1 つ (JSON でない document.json)。1 回目 = 初めのふつうの結果を読む直前に落ちる。
#      2 回目 = 「保存した結果を読み込む」を押す → 窓を閉じた後に、知らせの窓がメインの窓の上に出て、その「Finder で表示」を押すと、
#      見せようとしたファイルが、とっておいた読めないファイルで、知らせが消える。
#   J: I と同じライブラリ (読めないファイル 1 つ)。2 回目 = 「その結果をとっておいて、読み込む」を押す → 知らせが 2 つの段
#      (とっておいた・1 件を読めなかった) で、「Finder で表示」の並びに、両方のファイルが入る。
#   K: 結果 2 件と、読めないファイル 1 つ (名前の順でいちばん前)。1 回目 = その次の結果を読む直前に落ちる
#      (読めないファイルは、落ちる前に、document.unreadable-… にとっておかれる)。2 回目 = 「保存した結果を読み込む」を押す →
#      前の回にとっておいたファイルが、知らせ (読めなかった 1 件) と「Finder で表示」に入る。3 回目 = 何も付けない → 知らせに入らない。
#   L: 1 回目は A と同じ。2 回目 = 「ききみみを終了」を押す (press-quit) → ふつうに終わり (終了コード 0)、印は残り
#      (段階と ID もそのまま)、どのファイルも変わらない。3 回目 = 「保存した結果を読み込む」を押す → 窓がまた出て、3 件を読む。
#   M: 1 回目は A と同じ。2 回目 = 窓に Return キーを送る (key-return。アプリの中で作ったキーの出来事) → 既定のボタンが
#      押された事になり、2 件を読み、1 件をとっておく。
#   N: 1 回目は A と同じ。2 回目 = 窓に ⌘Q を送る (key-quit) → 「ききみみを終了」が押された事になり、ふつうに終わり、印は残る。
#   (H は、ボタンを使わずに、ふつうの終了を呼ぶと断られる、今の作りの事実を見る場面として残す)
# 環境変数 KIKIMIMI_MONKEY_UI_LANGUAGE=<コード> で、アプリの画面の言語を変えて起こせる (例: de。窓のボタンが縦に並ぶ言語の確かめ)。
# 2 つ目からの引数で、走らせる場面を選べる (例: run_safe_launch.sh <作業フォルダ> D E)。無ければ全部。
# 出力: 場面ごとに 1 行 (ok か FAILED と訳 | 回ごとの終了コードと見た事)。
#   終わりに、本物の設定が変わっていないかを 1 行で出す (0 lines でなければ、README の「後片付け」を読む)。
# 道具の終了コード: どれかの場面が思ったとおりでなければ 1、全部そうなら 0 (飛ばした場面は数えない。
#   環境変数 KIKIMIMI_MONKEY_STRICT=1 の時は、飛ばした場面も失敗に数える。CI は、これを付ける)。
#
# 守る事: アプリは、`--selftest-launch` と一時のライブラリ (KIKIMIMI_LIBRARY_DIR) でだけ起こす。
# 動いているアプリが在る時は、その場面を飛ばす (止めない)。わざと落とす回 (A〜F・H〜N の 1 回目) は、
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
# 飛ばした場面の数 (動いているアプリが在った時)
SKIPPED=0

# ふつうの結果のライブラリを作る: make_library <フォルダ> [件数 (無ければ 3)]
make_library() {
  mkdir -p "$1"
  local count="${2:-3}" i
  for i in $(seq 1 "$count"); do
    /usr/bin/python3 -I "$HERE/make_hostile_library.py" "$1" baseline >> "$1.ids" 2>&1
  done
}

# 読めない結果 (JSON でない document.json) を 1 つ足す。その ID を BAD に入れる。
# 名前の順でいちばん後ろになるよう、ID の初めの 8 字を FFFFFFFF にする (1 回目に落ちる前に、読まれて、とっておかれないように)
add_unreadable() {
  BAD="FFFFFFFF-$(uuidgen | cut -c10-)"
  mkdir -p "$1/$BAD"
  printf '{ not json' > "$1/$BAD/document.json"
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
    "$BIN" --selftest-launch 8 ${KIKIMIMI_MONKEY_UI_LANGUAGE:+--ui-language "$KIKIMIMI_MONKEY_UI_LANGUAGE"} \
    --report "$OUT/$name.report" > "$OUT/$name.log" 2>&1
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

# 報告の中の、この語で始まる行 (初めの 1 つ)
line_of() { grep -a -m1 -F "$2" "$OUT/$1.report" 2>/dev/null; }

# 既定のボタンを押す・題で押す、の回の共通の見る事: 終了コード 0・LAUNCH SELFTEST OK・押した行・選んだ事の行
check_pressed() {
  local name="$1" choice="$2"
  [ "$CODE" -eq 0 ] || WHY="$WHY $name exit $CODE;"
  has_line "$name" "LAUNCH SELFTEST OK" || WHY="$WHY $name has no LAUNCH SELFTEST OK;"
  has_line "$name" "SAFE LAUNCH: pressed " || WHY="$WHY $name pressed no button;"
  has_line "$name" "; choice $choice" || WHY="$WHY $name did not choose $choice;"
  PRESSED="$(line_of "$name" "SAFE LAUNCH: pressed " | sed 's/^SAFE LAUNCH: //')"
}

scene_d() {
  local lib="$OUT/lib-D"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" D
  launch "$lib" D-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-default
  check_pressed D-2 set-aside
  has_line D-2 "SAFE LAUNCH: the last launch did not finish (stage reading, result $SECOND); choice set-aside" \
    || WHY="$WHY run 2 did not set aside the second result;"
  [ "$(loaded_count D-2)" = "2" ] || WHY="$WHY run 2 loaded $(loaded_count D-2);"
  [ "$(aside_count "$lib")" = "1" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  [ "$(find "$lib/$SECOND" -name 'document.unreadable-*' | wc -l | tr -d ' ')" = "1" ] \
    || WHY="$WHY the second result was not the one set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, $PRESSED, loaded $(loaded_count D-2), set aside $(aside_count "$lib"), mark $(mark_stage "$lib")"
}

scene_e() {
  local lib="$OUT/lib-E"
  make_library "$lib"
  WHY=""
  launch "$lib" E-1 KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD=1
  [ "$CODE" -ne 0 ] || WHY="$WHY run 1 did not crash;"
  [ "$(mark_stage "$lib")" = "showing" ] || WHY="$WHY run 1 left stage $(mark_stage "$lib");"
  NOTE="run 1 exit $CODE, mark $(mark_stage "$lib")"
  launch "$lib" E-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-default
  check_pressed E-2 load
  [ "$(loaded_count E-2)" = "3" ] || WHY="$WHY run 2 loaded $(loaded_count E-2);"
  [ "$(aside_count "$lib")" = "0" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, $PRESSED, loaded $(loaded_count E-2), mark $(mark_stage "$lib")"
}

scene_f() {
  local lib="$OUT/lib-F"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" F
  local before after
  before="$(find "$lib" -type f | sort)"
  launch "$lib" F-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-skip
  after="$(find "$lib" -type f | sort)"
  check_pressed F-2 skip
  [ "$(loaded_count F-2)" = "0" ] || WHY="$WHY run 2 loaded $(loaded_count F-2);"
  [ "$(echo "$before" | grep -v launch-state.json)" = "$(echo "$after" | grep -v launch-state.json)" ] \
    || WHY="$WHY run 2 renamed or added files;"
  [ "$(aside_count "$lib")" = "0" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  NOTE="$NOTE | run 2 exit $CODE, $PRESSED, loaded $(loaded_count F-2), set aside $(aside_count "$lib"), documents $(doc_count "$lib"), mark $(mark_stage "$lib")"
}

scene_g() {
  local lib="$OUT/lib-G"
  make_library "$lib"
  WHY=""
  launch "$lib" G-1 KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1
  [ "$CODE" -eq 0 ] || WHY="$WHY run 1 exit $CODE;"
  has_line G-1 "SAFE LAUNCH: no leftover state" || WHY="$WHY run 1 found a leftover;"
  has_line G-1 "SAFE LAUNCH: quit normally; launch mark left no" || WHY="$WHY run 1 did not report a normal quit without the mark;"
  [ "$(loaded_count G-1)" = "3" ] || WHY="$WHY run 1 loaded $(loaded_count G-1);"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 1 left the mark ($(mark_stage "$lib"));"
  NOTE="run 1 exit $CODE, loaded $(loaded_count G-1), $(line_of G-1 'SAFE LAUNCH: quit normally' | sed 's/^SAFE LAUNCH: //'), mark $(mark_stage "$lib")"
  launch "$lib" G-2
  [ "$CODE" -eq 0 ] || WHY="$WHY run 2 exit $CODE;"
  has_line G-2 "SAFE LAUNCH: no leftover state" || WHY="$WHY run 2 found a leftover;"
  NOTE="$NOTE | run 2 exit $CODE, $(grep -a -o -m1 'SAFE LAUNCH: no leftover state' "$OUT/G-2.report" || echo 'leftover'), loaded $(loaded_count G-2)"
}

scene_h() {
  local lib="$OUT/lib-H"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" H
  launch "$lib" H-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=wait KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1
  [ "$CODE" -eq 0 ] || WHY="$WHY run 2 exit $CODE;"
  has_line H-2 "SAFE LAUNCH: waiting on the sheet" || WHY="$WHY run 2 did not wait on the sheet;"
  # macOS は、シートが出ている間、ふつうの終了を断る。断られた時は、終了の時に呼ぶ印の始末を、じかに呼んだ行で見る
  if has_line H-2 "SAFE LAUNCH: the normal quit returned without ending the app"; then
    has_line H-2 "SAFE LAUNCH: ran the quit hook (endLaunchGuard) directly; launch mark left yes" \
      || WHY="$WHY the quit hook removed the mark;"
  else
    has_line H-2 "SAFE LAUNCH: quit normally; launch mark left yes" || WHY="$WHY run 2 did not report the mark left;"
  fi
  [ "$(loaded_count H-2)" = "" ] || WHY="$WHY run 2 loaded $(loaded_count H-2);"
  [ "$(mark_stage "$lib")" = "reading" ] || WHY="$WHY run 2 left stage $(mark_stage "$lib");"
  [ "$(mark_id "$lib")" = "$SECOND" ] || WHY="$WHY run 2 left result $(mark_id "$lib");"
  NOTE="$NOTE | run 2 exit $CODE, $(grep -a -E '^SAFE LAUNCH: (quit normally|the normal quit|ran the quit hook)' "$OUT/H-2.report" | sed 's/^SAFE LAUNCH: //' | paste -s -d ';' -), mark $(mark_stage "$lib") $(mark_id "$lib" | cut -c1-8)"
}

# I と J の 1 回目: 結果 2 件と読めないファイル 1 つ。初めのふつうの結果 (名前の順) を読む直前に落ちる
crash_on_first_good() {
  local lib="$1" scene="$2"
  make_library "$lib" 2
  add_unreadable "$lib"
  SECOND="$(nth_id "$lib" 1)"
  crash_on_second "$lib" "$scene"
  [ "$(find "$lib/$BAD" -name 'document.json' | wc -l | tr -d ' ')" = "1" ] || WHY="$WHY run 1 touched the unreadable file;"
}

scene_i() {
  local lib="$OUT/lib-I"
  WHY=""
  crash_on_first_good "$lib" I
  launch "$lib" I-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-load
  check_pressed I-2 load
  [ "$(loaded_count I-2)" = "2" ] || WHY="$WHY run 2 loaded $(loaded_count I-2);"
  has_line I-2 "NOTICE: text kept yes; shown over the main window yes" || WHY="$WHY the notice was not shown over the main window;"
  local bad8
  bad8="$(echo "$BAD" | cut -c1-8)"
  has_line I-2 "; revealed 1 file(s) [\"$bad8/document.unreadable-" || WHY="$WHY Show in Finder did not name the unreadable file;"
  has_line I-2 "; notice closed yes" || WHY="$WHY the notice did not close;"
  [ "$(find "$lib/$BAD" -name 'document.unreadable-*' | wc -l | tr -d ' ')" = "1" ] || WHY="$WHY the unreadable file was not set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, $PRESSED, loaded $(loaded_count I-2), $(line_of I-2 'NOTICE: pressed'), mark $(mark_stage "$lib")"
}

scene_j() {
  local lib="$OUT/lib-J"
  WHY=""
  crash_on_first_good "$lib" J
  launch "$lib" J-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-set-aside
  check_pressed J-2 set-aside
  [ "$(loaded_count J-2)" = "1" ] || WHY="$WHY run 2 loaded $(loaded_count J-2);"
  has_line J-2 "SAFE LAUNCH: notice: set aside by the choice yes, unreadable 1, newer 0; files for Show in Finder 2" \
    || WHY="$WHY the notice is not the two paragraphs with two files;"
  has_line J-2 "; revealed 2 file(s) " || WHY="$WHY Show in Finder did not name two files;"
  [ "$(aside_count "$lib")" = "2" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  NOTE="$NOTE | run 2 exit $CODE, $PRESSED, loaded $(loaded_count J-2), $(line_of J-2 'SAFE LAUNCH: notice:' | sed 's/^SAFE LAUNCH: //'), $(line_of J-2 'NOTICE: pressed')"
}

scene_k() {
  local lib="$OUT/lib-K"
  WHY=""
  make_library "$lib" 2
  BAD="00000000-$(uuidgen | cut -c10-)"
  mkdir -p "$lib/$BAD"
  printf '{ not json' > "$lib/$BAD/document.json"
  SECOND="$(nth_id "$lib" 2)"
  crash_on_second "$lib" K
  [ "$(find "$lib/$BAD" -name 'document.unreadable-*' | wc -l | tr -d ' ')" = "1" ] || WHY="$WHY run 1 did not set the unreadable file aside;"
  launch "$lib" K-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-load
  check_pressed K-2 load
  [ "$(loaded_count K-2)" = "2" ] || WHY="$WHY run 2 loaded $(loaded_count K-2);"
  has_line K-2 "SAFE LAUNCH: notice: set aside by the choice no, unreadable 1, newer 0; files for Show in Finder 1" \
    || WHY="$WHY run 2 notice does not name the file set aside by the crashed run;"
  local bad8
  bad8="$(echo "$BAD" | cut -c1-8)"
  has_line K-2 "; revealed 1 file(s) [\"$bad8/document.unreadable-" || WHY="$WHY Show in Finder did not name that file;"
  has_line K-2 "; notice closed yes" || WHY="$WHY the notice did not close;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, loaded $(loaded_count K-2), $(line_of K-2 'SAFE LAUNCH: notice:' | sed 's/^SAFE LAUNCH: //'), $(line_of K-2 'NOTICE: pressed'), mark $(mark_stage "$lib")"
  launch "$lib" K-3
  [ "$CODE" -eq 0 ] || WHY="$WHY run 3 exit $CODE;"
  has_line K-3 "SAFE LAUNCH: no leftover state" || WHY="$WHY run 3 found a leftover;"
  has_line K-3 "unreadable 0, newer 0; files for Show in Finder 0" || WHY="$WHY run 3 still names files;"
  NOTE="$NOTE | run 3 exit $CODE, $(line_of K-3 'SAFE LAUNCH: notice:' | sed 's/^SAFE LAUNCH: //')"
}

# 選ばずに終わった回 (L・N の 2 回目) の共通の見る事: 終了コード 0・合格の行・選ばずに終えた行・印が残る (段階と ID も同じ)・
# 印も、ほかのどのファイルも、変わっていない。BEFORE に、起こす前のファイルの並びと、印の中身の検査の和を入れておく
check_quit_undecided() {
  local lib="$1" name="$2" after
  after="$(find "$lib" -type f | sort; cksum < "$lib/launch-state.json" 2>/dev/null)"
  [ "$CODE" -eq 0 ] || WHY="$WHY $name exit $CODE;"
  has_line "$name" "LAUNCH SELFTEST OK" || WHY="$WHY $name has no LAUNCH SELFTEST OK;"
  has_line "$name" "SAFE LAUNCH: the last launch did not finish (stage reading, result $SECOND); quit without choosing" \
    || WHY="$WHY $name has no quit-without-choosing line;"
  has_line "$name" "SAFE LAUNCH: quit normally; launch mark left yes" || WHY="$WHY $name did not quit normally with the mark left;"
  has_line "$name" "SAFE LAUNCH FAILED" && WHY="$WHY $name has a SAFE LAUNCH FAILED line;"
  [ "$(loaded_count "$name")" = "" ] || WHY="$WHY $name loaded $(loaded_count "$name");"
  [ "$(mark_stage "$lib")" = "reading" ] || WHY="$WHY $name left stage $(mark_stage "$lib");"
  [ "$(mark_id "$lib")" = "$SECOND" ] || WHY="$WHY $name left result $(mark_id "$lib");"
  [ "$BEFORE" = "$after" ] || WHY="$WHY $name renamed, added or changed files;"
  [ "$(aside_count "$lib")" = "0" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
}

# L: 1 回目は A と同じ。2 回目 = 本物の窓の「ききみみを終了」を押す → ふつうに終わり、印は残る。3 回目 = 「保存した結果を読み込む」を押す
scene_l() {
  local lib="$OUT/lib-L"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" L
  BEFORE="$(find "$lib" -type f | sort; cksum < "$lib/launch-state.json" 2>/dev/null)"
  launch "$lib" L-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-quit
  has_line L-2 "SAFE LAUNCH: pressed " || WHY="$WHY L-2 pressed no button;"
  PRESSED="$(line_of L-2 "SAFE LAUNCH: pressed " | sed 's/^SAFE LAUNCH: //')"
  check_quit_undecided "$lib" L-2
  NOTE="$NOTE | run 2 exit $CODE, $PRESSED, $(line_of L-2 'SAFE LAUNCH: quit normally' | sed 's/^SAFE LAUNCH: //'), mark $(mark_stage "$lib") $(mark_id "$lib" | cut -c1-8), set aside $(aside_count "$lib")"
  launch "$lib" L-3 KIKIMIMI_SAFE_LAUNCH_CHOICE=press-load
  check_pressed L-3 load
  has_line L-3 "SAFE LAUNCH: the last launch did not finish (stage reading, result $SECOND); choice load" \
    || WHY="$WHY run 3 did not show the sheet for the same result;"
  [ "$(loaded_count L-3)" = "3" ] || WHY="$WHY run 3 loaded $(loaded_count L-3);"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 3 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 3 exit $CODE, $PRESSED, loaded $(loaded_count L-3), mark $(mark_stage "$lib")"
}

# M: 1 回目は A と同じ。2 回目 = 本物の窓に Return キーを送る → 既定のボタン (とっておいて、読み込む) が押された事になる
scene_m() {
  local lib="$OUT/lib-M"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" M
  launch "$lib" M-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=key-return
  [ "$CODE" -eq 0 ] || WHY="$WHY M-2 exit $CODE;"
  has_line M-2 "LAUNCH SELFTEST OK" || WHY="$WHY M-2 has no LAUNCH SELFTEST OK;"
  has_line M-2 "SAFE LAUNCH: sent the key Return" || WHY="$WHY M-2 sent no Return key;"
  has_line M-2 "SAFE LAUNCH FAILED" && WHY="$WHY M-2 has a SAFE LAUNCH FAILED line;"
  has_line M-2 "SAFE LAUNCH: the last launch did not finish (stage reading, result $SECOND); choice set-aside" \
    || WHY="$WHY run 2 did not set aside the second result;"
  [ "$(loaded_count M-2)" = "2" ] || WHY="$WHY run 2 loaded $(loaded_count M-2);"
  [ "$(aside_count "$lib")" = "1" ] || WHY="$WHY $(aside_count "$lib") files set aside;"
  [ "$(find "$lib/$SECOND" -name 'document.unreadable-*' | wc -l | tr -d ' ')" = "1" ] \
    || WHY="$WHY the second result was not the one set aside;"
  [ "$(mark_stage "$lib")" = "none" ] || WHY="$WHY run 2 left the mark ($(mark_stage "$lib"));"
  NOTE="$NOTE | run 2 exit $CODE, $(line_of M-2 'SAFE LAUNCH: sent the key' | sed 's/^SAFE LAUNCH: //'), loaded $(loaded_count M-2), set aside $(aside_count "$lib"), mark $(mark_stage "$lib")"
}

# N: 1 回目は A と同じ。2 回目 = 本物の窓に ⌘Q を送る → 「ききみみを終了」が押された事になり、ふつうに終わり、印は残る
scene_n() {
  local lib="$OUT/lib-N"
  make_library "$lib"
  SECOND="$(nth_id "$lib" 2)"
  WHY=""
  crash_on_second "$lib" N
  BEFORE="$(find "$lib" -type f | sort; cksum < "$lib/launch-state.json" 2>/dev/null)"
  launch "$lib" N-2 KIKIMIMI_SAFE_LAUNCH_CHOICE=key-quit
  has_line N-2 "SAFE LAUNCH: sent the key Command-Q" || WHY="$WHY N-2 sent no Command-Q key;"
  check_quit_undecided "$lib" N-2
  NOTE="$NOTE | run 2 exit $CODE, $(line_of N-2 'SAFE LAUNCH: sent the key' | sed 's/^SAFE LAUNCH: //'), $(line_of N-2 'SAFE LAUNCH: quit normally' | sed 's/^SAFE LAUNCH: //'), mark $(mark_stage "$lib") $(mark_id "$lib" | cut -c1-8)"
}

SCENES="${*:2}"
[ -n "$SCENES" ] || SCENES="A B C D E F G H I J K L M N"
for scene in $SCENES; do
  if pgrep -x Kikimimi > /dev/null; then echo "$scene: SKIPPED (Kikimimi is running)"; SKIPPED=$((SKIPPED + 1)); continue; fi
  NOTE=""
  WHY=""
  case "$scene" in
    A) scene_a ;;
    B) scene_b ;;
    C) scene_c ;;
    D) scene_d ;;
    E) scene_e ;;
    F) scene_f ;;
    G) scene_g ;;
    H) scene_h ;;
    I) scene_i ;;
    J) scene_j ;;
    K) scene_k ;;
    L) scene_l ;;
    M) scene_m ;;
    N) scene_n ;;
    *) WHY="unknown scene" ;;
  esac
  if [ -z "$WHY" ]; then
    echo "$scene: ok | $NOTE"
  else
    echo "$scene: FAILED ($WHY) | $NOTE"
    FAILED=$((FAILED + 1))
  fi
done

defaults read local.kikimimi.app > "$WORK/defaults-after.txt" 2>&1
CHANGED="$(diff "$WORK/defaults-before.txt" "$WORK/defaults-after.txt" | wc -l | tr -d ' ')"
echo "REAL SETTINGS DIFF: $CHANGED lines"
# 違いが在る時は、変わった鍵の名前だけを出す (値は出さない)
[ "$CHANGED" -eq 0 ] || diff "$WORK/defaults-before.txt" "$WORK/defaults-after.txt" \
  | grep -a '^[<>].* = ' | sed -E 's/ = .*$//' | cut -c1-120 | sed 's/^/REAL SETTINGS DIFF KEY: /'
# 飛ばした場面は、ふだんは失敗に数えない (利用者がアプリを使っている時に、道具が邪魔をしない為)。
# KIKIMIMI_MONKEY_STRICT=1 (CI) では、試していない物を「通った」にしない為に、失敗に数える
if [ "$SKIPPED" -gt 0 ]; then
  echo "NOT TRIED: $SKIPPED scene(s) were skipped because Kikimimi was running"
  [ "${KIKIMIMI_MONKEY_STRICT:-0}" = "1" ] && FAILED=$((FAILED + SKIPPED))
fi
[ "$FAILED" -eq 0 ] || exit 1
