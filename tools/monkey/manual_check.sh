#!/bin/bash
# 人の目と手でしか見られない事を、利用者が手で、安全に確かめる道具。
# (Finder が本当に開く・本物のキーの Return と ⌘Q・マウスを乗せると出る説明・「行を直す」の貼り付け)
#
# 使い方: tools/monkey/manual_check.sh <作業フォルダ> [prepare | again]
#   作業フォルダは、リポジトリの外の一時フォルダ (例: "$TMPDIR/kikimimi-monkey")。
#   引数なし: 新しい一時のライブラリを作り、確かめる手順を印刷してから、アプリを起こす。アプリが終わるまで待つ。
#   prepare : 一時のライブラリを作って、中身 (フォルダの並びと印の中身) を見せるだけ。アプリは起こさない。
#   again   : 前の回と同じ一時のライブラリのまま、もう 1 度起こす (⌘Q で終える手順と、また窓が出る事を見る)。
#             印 (launch-state.json) が無ければ、在る結果を指す印を、じかに書き直してから起こす。
#
# 一時のライブラリ (作業フォルダの manual/<日時>/library): ふつうの結果 2 件・訳の在る結果 1 件 (音声つき)・
#   読めないファイル 1 つ (JSON でない document.json)・「前の起動が、ふつうの結果の 2 件目を読んでいる途中で終わった」印。
#   印は、じかに書く (わざと落とす起動は使わない)。一時のライブラリは、消さずに残す。
#
# アプリの起こし方 (確認用の起動。本物の設定には書かず、本物のライブラリは開かない):
#   KIKIMIMI_LIBRARY_DIR=<一時> KIKIMIMI_MODELS_DIR=<空> KIKIMIMI_SAFE_LAUNCH_CHOICE=wait KIKIMIMI_SELFTEST_REAL_FINDER=1 \
#     build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-launch 600 --report <ファイル>
#   wait は、安全な起動の窓を出したまま、人が選ぶのを待つ形。KIKIMIMI_SELFTEST_REAL_FINDER=1 は、知らせの窓の
#   「Finder で表示」で、本物の Finder を開く (確認用の起動は、ふだんは開かない)。アプリは 600 秒 (10 分) で自分で終わる。
#
# 終わった後に出す物: 報告の SAFE LAUNCH: と NOTICE: の行・印が残っているか・本物の設定の違い (REAL SETTINGS DIFF)。
#   違いが、窓の分け方の鍵 (NSSplitView Subview Frames main-AppWindow-1, SidebarNavigationSplitView) だけの時は、
#   その鍵を、起こす前の値に戻して、もう 1 度比べる。ほかの鍵も違う時は、戻さずに、違いを出す。
#
# 守る事: 動いているききみみが在る時は、何もせずに終わる (止めない)。アプリを作り直さない (先に make app)。
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
WORK="${1:?使い方: manual_check.sh <作業フォルダ> [prepare | again]}"
MODE="${2:-run}"
BIN="$REPO/build/Kikimimi.app/Contents/MacOS/Kikimimi"
DOMAIN="local.kikimimi.app"
SPLIT_KEY="NSSplitView Subview Frames main-AppWindow-1, SidebarNavigationSplitView"

case "$MODE" in
  run | prepare | again) ;;
  *) echo "知らない引数です: $MODE (使えるのは prepare と again)"; exit 2 ;;
esac

if [ "$MODE" != "prepare" ]; then
  if pgrep -x Kikimimi > /dev/null; then
    echo "ききみみが動いています。何もせずに終わります (ききみみを終了してから、もう 1 度走らせてください)。"
    exit 1
  fi
  if [ ! -x "$BIN" ]; then
    echo "アプリが在りません: $BIN"
    echo "先に、リポジトリで make app を走らせてください。"
    exit 1
  fi
fi

mkdir -p "$WORK/manual" "$WORK/models-empty"

# 結果のフォルダの名前 (ID) を、名前の順に並べた中の、n 番目
nth_id() {
  find "$1" -mindepth 1 -maxdepth 1 -type d | sed 's#.*/##' | grep -E '^[0-9A-F]{8}-' | sort | sed -n "${2}p"
}

# 印を、じかに書く: write_mark <ライブラリ> <読んでいた結果の ID>
# 中身は、アプリの LaunchGuard と同じ形 (段階 reading と、その ID)
write_mark() {
  printf '{\n  "appVersion" : "manual check",\n  "readingID" : "%s",\n  "stage" : "reading",\n  "startedAt" : "%s"\n}\n' \
    "$2" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$1/launch-state.json"
}

# 一時のライブラリを作る: prepare_library <ライブラリ>
prepare_library() {
  local lib="$1" ids="$1.ids" second bad
  mkdir -p "$lib"
  # ふつうの結果 2 件と、訳の在る結果 1 件 (リポジトリの試験の音声を指す)
  /usr/bin/python3 -I "$HERE/make_hostile_library.py" "$lib" baseline >> "$ids" 2>&1
  /usr/bin/python3 -I "$HERE/make_hostile_library.py" "$lib" baseline >> "$ids" 2>&1
  /usr/bin/python3 -I "$HERE/make_hostile_library.py" "$lib" real-audio >> "$ids" 2>&1
  # 読めないファイル 1 つ (名前の順でいちばん後ろ)
  bad="FFFFFFFF-$(uuidgen | cut -c10-)"
  mkdir -p "$lib/$bad"
  printf '{ not json' > "$lib/$bad/document.json"
  # ふつうの結果の 2 件目を読んでいる途中で終わった、という印
  second="$(grep '^baseline ' "$ids" | sed -n 2p | sed 's/^baseline //')"
  write_mark "$lib" "$second"
}

# 印の段階と ID (無ければ「無し」)
mark_summary() {
  if [ -f "$1/launch-state.json" ]; then
    echo "段階 $(grep -a -o '"stage" : "[a-z]*"' "$1/launch-state.json" | sed 's/.*: "//; s/"//')," \
      "ID $(grep -a -o '"readingID" : "[0-9A-F-]*"' "$1/launch-state.json" | sed 's/.*: "//; s/"//')"
  else
    echo "無し"
  fi
}

# 一時のライブラリの中身を見せる
show_library() {
  local lib="$1"
  echo "一時のライブラリ: $lib"
  echo "--- フォルダとファイル ---"
  (cd "$lib" && find . -mindepth 1 | sort)
  echo "--- 作った結果 (場面と ID) ---"
  cat "$lib.ids"
  echo "--- 印 (launch-state.json) ---"
  cat "$lib/launch-state.json" 2>/dev/null || echo "(無し)"
}

if [ "$MODE" = "again" ]; then
  RUNDIR="$(cat "$WORK/manual/latest" 2>/dev/null)"
  if [ -z "$RUNDIR" ] || [ ! -d "$RUNDIR/library" ]; then
    echo "前の回の一時のライブラリが在りません。先に、引数なしで走らせてください。"
    exit 1
  fi
  LIB="$RUNDIR/library"
  if [ ! -f "$LIB/launch-state.json" ]; then
    # 印が消えている (前の回で選んだ) 時は、今も document.json が在る、ふつうの結果を指す印を書き直す
    target=""
    for id in $(grep '^baseline ' "$LIB.ids" | sed 's/^baseline //'); do
      if [ -f "$LIB/$id/document.json" ]; then target="$id"; break; fi
    done
    [ -n "$target" ] || target="$(grep '^baseline ' "$LIB.ids" | sed -n 1p | sed 's/^baseline //')"
    write_mark "$LIB" "$target"
    echo "印が無かったので、書き直しました (段階 reading、ID $target)。"
  fi
else
  RUNDIR="$WORK/manual/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$RUNDIR"
  LIB="$RUNDIR/library"
  prepare_library "$LIB"
  echo "$RUNDIR" > "$WORK/manual/latest"
fi

if [ "$MODE" = "prepare" ]; then
  show_library "$LIB"
  echo "(prepare: アプリは起こしていません)"
  exit 0
fi

# 回の番号 (同じ一時のライブラリで、何回目か)
N=1
while [ -e "$RUNDIR/report-$N.txt" ] || [ -e "$RUNDIR/app-$N.log" ]; do N=$((N + 1)); done
REPORT="$RUNDIR/report-$N.txt"
LOG="$RUNDIR/app-$N.log"

echo "一時のライブラリ: $LIB"
echo "印: $(mark_summary "$LIB")"
echo
if [ "$MODE" = "run" ]; then
  cat <<'STEPS'
確かめる手順 (アプリが起きたら、上から順に。窓が前に出ていない時は、Dock のききみみのアイコンを押す):
  1. 窓「前回、ききみみは起動の途中で終わりました」が出ている。ボタンが 4 つ在り、どのボタンの文も切れていない。
  2. Return キーを押す →「その結果をとっておいて、読み込む」が選ばれ、窓が閉じて、一覧に結果が出る。
  3. 知らせの窓が出る (とっておいた事と、読めなかった 1 件)。「Finder で表示」を押す →
     Finder が開き、document.unreadable-… のファイルが選ばれている (2 つのフォルダの窓に分かれる事が在る)。
  4. 一覧で「real audio」の結果を選ぶ。上の「監査」のボタンにマウスを乗せて、1〜2 秒待つ → 説明の文が出る。
  5. 行を右クリック →「行を直す…」→ 欄に、改行を含む文 (2 行の文) を貼り付けて保存 →
     行の文の改行が、空白になっている (1 行の文になる)。
  6. ⌘Q で終了する (アプリが終わると、この道具が、結果の行を出す)。
続けて、⌘Q の確かめ (同じ一時のライブラリのまま):
  7. tools/monkey/manual_check.sh <同じ作業フォルダ> again を走らせる → 1 の窓がまた出る。
  8. その窓で ⌘Q を押す →「ききみみを終了」が選ばれ、アプリが終わる (道具が「印: 段階 reading」と出す)。
  9. もう 1 度 again を走らせる → また 1 の窓が出る (まだ選んでいないので)。好きなボタンで閉じ、⌘Q で終える。
アプリは 10 分たつと、自分で終わります。本物の設定とライブラリには書きません。
STEPS
else
  cat <<'STEPS'
確かめる手順 (again。窓が前に出ていない時は、Dock のききみみのアイコンを押す):
  1. 窓「前回、ききみみは起動の途中で終わりました」が出ている。
  2. ⌘Q を押す →「ききみみを終了」が選ばれ、アプリが終わる。この道具が「印: 段階 reading」と出せば、印は残っている。
  3. もう 1 度 again を走らせる → また 1 の窓が出る。今度は、好きなボタンで閉じてから、⌘Q で終える。
アプリは 10 分たつと、自分で終わります。本物の設定とライブラリには書きません。
STEPS
fi
echo

# 本物の設定を控える (比べるための写し。読むだけ)
defaults read "$DOMAIN" > "$RUNDIR/defaults-before-$N.txt" 2>&1
defaults export "$DOMAIN" "$RUNDIR/defaults-before-$N.plist" 2> /dev/null || : > "$RUNDIR/defaults-before-$N.plist"

# 環境変数 KIKIMIMI_MONKEY_UI_LANGUAGE=<コード> で、画面の言語を変えて起こせる (例: de。字の長い言語で、狭い窓の並びを見る時)
echo "アプリを起こします (終わるまで、この道具は待ちます)…"
env KIKIMIMI_LIBRARY_DIR="$LIB" KIKIMIMI_MODELS_DIR="$WORK/models-empty" \
  KIKIMIMI_SAFE_LAUNCH_CHOICE=wait KIKIMIMI_SELFTEST_REAL_FINDER=1 \
  "$BIN" --selftest-launch 600 ${KIKIMIMI_MONKEY_UI_LANGUAGE:+--ui-language "$KIKIMIMI_MONKEY_UI_LANGUAGE"} \
  --report "$REPORT" > "$LOG" 2>&1
CODE=$?

echo
echo "アプリが終わりました (終了コード $CODE)。"
echo "--- 報告の SAFE LAUNCH: と NOTICE: の行 ($REPORT) ---"
grep -a -E '^(SAFE LAUNCH|NOTICE)' "$REPORT" 2>/dev/null || echo "(報告が在りません。ログ: $LOG)"
grep -a -q -F "LAUNCH SELFTEST OK" "$REPORT" 2>/dev/null && echo "LAUNCH SELFTEST OK"
echo "印: $(mark_summary "$LIB")"

# 本物の設定を比べる
defaults read "$DOMAIN" > "$RUNDIR/defaults-after-$N.txt" 2>&1
defaults export "$DOMAIN" "$RUNDIR/defaults-after-$N.plist" 2> /dev/null || : > "$RUNDIR/defaults-after-$N.plist"
LINES="$(diff "$RUNDIR/defaults-before-$N.txt" "$RUNDIR/defaults-after-$N.txt" | wc -l | tr -d ' ')"
echo "REAL SETTINGS DIFF: $LINES lines"
if [ "$LINES" != "0" ]; then
  VERDICT="$(/usr/bin/python3 -I "$HERE/settings_key.py" compare "$RUNDIR/defaults-before-$N.plist" "$RUNDIR/defaults-after-$N.plist" "$SPLIT_KEY")"
  if [ "$VERDICT" = "only-key" ]; then
    # 窓の分け方の鍵だけが違う: その鍵を、起こす前の値に戻す
    VALUES=()
    while IFS= read -r line; do VALUES+=("$line"); done < <(/usr/bin/python3 -I "$HERE/settings_key.py" values "$RUNDIR/defaults-before-$N.plist" "$SPLIT_KEY")
    /usr/bin/python3 -I "$HERE/settings_key.py" values "$RUNDIR/defaults-before-$N.plist" "$SPLIT_KEY" > /dev/null
    STATUS=$?
    if [ "$STATUS" -eq 0 ]; then
      defaults write "$DOMAIN" "$SPLIT_KEY" -array "${VALUES[@]}"
      echo "窓の分け方の鍵だけが違ったので、前の値に戻しました。"
    elif [ "$STATUS" -eq 3 ]; then
      defaults delete "$DOMAIN" "$SPLIT_KEY"
      echo "窓の分け方の鍵は、起こす前は無かったので、消しました。"
    else
      echo "窓の分け方の鍵の前の値が、文字の並びでないので、戻していません。"
    fi
    defaults read "$DOMAIN" > "$RUNDIR/defaults-restored-$N.txt" 2>&1
    echo "REAL SETTINGS DIFF (after putting the key back): $(diff "$RUNDIR/defaults-before-$N.txt" "$RUNDIR/defaults-restored-$N.txt" | wc -l | tr -d ' ') lines"
  else
    echo "ほかの鍵も違うので、戻していません ($VERDICT)。違い:"
    diff "$RUNDIR/defaults-before-$N.txt" "$RUNDIR/defaults-after-$N.txt"
  fi
fi
echo "この回の報告・ログ・設定の写し: $RUNDIR"
