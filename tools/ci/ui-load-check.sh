#!/bin/bash
# CI の段「UI load self-test (3000 lines, …)」の中身 (.github/workflows/build.yml から呼ぶ)。
#
# 使い方:
#   tools/ci/ui-load-check.sh <アプリの実行ファイル> <音声> <報告> <絵の置き場> <1 回目の出力の写し> <測り直しの報告>
#
# 流れ:
#   1. 全部の確認 (--selftest-ui-load 3000) を 1 回走らせる。出力は <1 回目の出力の写し> にも残す。
#   2. 終了コードが 5 (重い = SLOW) でなければ、そのコードで終わる (測り直さない)。
#   3. 5 の時は、1 回目の「UI LOAD: SLOW」の行を、警告 (::warning) に出す。そのうえで、
#      - 1 回目に「UI LOAD: SLOW ONLY」の行が在る (落ちたのは重さだけ) → 重さを測る所だけ (--load-only) を測り直し、
#        そのコードで終わる。報告は <測り直しの報告> に書き、絵は撮らない (1 回目の報告と絵を上書きしない)。
#      - 無い (ほかの確認も落ちていた) → 測り直さず、5 で終わる。
#   測り直しについての行は、全部「UI LOAD RETRY: 」で始める (tools/ci-watch/watch-build.sh が拾う)。
#
# 5 という数は UILoadExit.slow と同じ。「UI LOAD: SLOW ONLY」は UILoadExit.slowOnlyLine と同じ
# (違うと、UILoadExitTests が落ちる)。分かれ道は、UILoadCheckScriptTests が、偽のアプリで動かして見ている。

set -u

if [ "$#" -ne 6 ]; then
  echo "usage: $0 <app executable> <audio> <report> <screenshots dir> <first run log> <remeasure report>" >&2
  exit 2
fi
app="$1"
audio="$2"
report="$3"
shots="$4"
run1log="$5"
remeasure="$6"

slow_code=5

# 1. 全部の確認
"$app" --selftest-ui-load 3000 --audio "$audio" --report "$report" --screenshots "$shots" 2>&1 | tee "$run1log"
code=${PIPESTATUS[0]}

# 2. 重い、でなければ、そのまま
if [ "$code" -ne "$slow_code" ]; then
  exit "$code"
fi

# 3. 重い時: 1 回目の SLOW の行を、警告に残す (「SLOW ONLY」の合図の行は、警告にしない)
grep -a "UI LOAD: SLOW" "$run1log" | grep -a -v "UI LOAD: SLOW ONLY" | while IFS= read -r line; do
  echo "::warning title=UI load was SLOW on the first run::$line"
done

if ! grep -a -q "UI LOAD: SLOW ONLY" "$run1log"; then
  echo "UI LOAD RETRY: not measuring again, because another check also failed in the first run"
  exit "$code"
fi

echo "UI LOAD RETRY: the first run was SLOW (exit code 5); measuring the load once more (the feature checks are not run again)"
"$app" --selftest-ui-load 3000 --load-only --audio "$audio" --report "$remeasure" 2>&1
code=$?
if [ "$code" -eq 0 ]; then
  echo "UI LOAD RETRY: the second measurement passed (the feature checks passed in the first run; the first run's SLOW lines are kept above as warnings)"
else
  echo "UI LOAD RETRY: the second measurement ended with exit code $code"
fi
exit "$code"
