#!/bin/bash
# GitHub Actions の build の run が終わるまで待ち、結果を短く出す。
#
# 使い方: tools/ci-watch/watch-build.sh <run の ID> [<リポジトリ。既定は tokoinx/Kikimimi>]
#
# この台本は、読むだけ (gh run watch・gh run view)。run を走らせ直す・止めるなど、GitHub の側を変える命令は、
# 台本の中からは走らせない。この Mac の門は、台本の中の命令までは見ないので、確認の出る命令 (gh run rerun・gh api
# など) を台本で包むと、確認なしで通ってしまう (2026-11-28 に、自動の走らせ直しと gh api を外した)。
#
# 列 (ジョブ) が「ランナーが付かないまま取り消し」になった時は、走らせ直す命令を出すだけにする。
#   - 見分け方: conclusion が cancelled で、段が 1 つも走っていない。
#     GitHub の注記は「The job was not acquired by Runner of type hosted even after multiple attempts」。
#   - 理由: GitHub の macOS のランナーの空きが足りない時、列は 15 分待って取り消される (コードの失敗ではない)。
#     2026-11-26 の 12:35〜15:45 (UTC) に 3 回起きた。その間、始まるまで 5〜10 分待った列も在った (ふだんは 3 秒ほど)。
# 失敗 (failure) の列が在る時は、走らせ直しを勧めない (コードの失敗かもしれないので、ログを読む)。
#
# 出す物: 列の結果と時刻、終わりの結果、試験の件数の行、アプリの確認の OK・FAILED・SLOW の行、
# 道具 (tools/monkey) の MONKEY OK・FAILED・0 で終わらなかった場面と種・REAL SETTINGS DIFF の行、
# 飛ばした場面と種 (SKIPPED・NOT TRIED)・時間で打ち切られた段 (has timed out)・残っていたアプリ (LEFTOVER APP) の行。
# 終わりの「ATTENTION」の 1 行は、結果が success でも、試していない物・打ち切られた物が在る時に出る。
# gh (GitHub CLI) が要る。

RUN="$1"
REPO="${2:-tokoinx/Kikimimi}"
if [ -z "$RUN" ]; then
  echo "usage: tools/ci-watch/watch-build.sh <run id> [<owner/repo>]"
  exit 2
fi

# gh run watch は、通信が切れると、run が終わる前に戻る事が在る (2026-11-28 に 2 回見た)。
# run が終わった (status が completed) のを確かめるまで、掛け直す
while :; do
  gh run watch "$RUN" --repo "$REPO" --interval 30 --exit-status > /dev/null 2>&1
  WATCH=$?
  STATUS=$(gh run view "$RUN" --repo "$REPO" --json status --jq .status 2> /dev/null)
  [ "$STATUS" = "completed" ] && break
  sleep 30
done
echo "watch exit $WATCH"
gh run view "$RUN" --repo "$REPO" --json jobs \
  --jq '.jobs[] | [.name, (.conclusion // "-"), ("steps " + ((.steps | length) | tostring)), (.startedAt // "-"), (.completedAt // "-")] | @tsv'
gh run view "$RUN" --repo "$REPO" --json conclusion,attempt \
  --jq '"conclusion " + .conclusion + ", attempt " + (.attempt | tostring)'

CONCLUSION=$(gh run view "$RUN" --repo "$REPO" --json conclusion --jq .conclusion)
if [ "$CONCLUSION" != "success" ]; then
  FAILED=$(gh run view "$RUN" --repo "$REPO" --json jobs \
    --jq '[.jobs[] | select(.conclusion == "failure")] | length')
  NORUNNER=$(gh run view "$RUN" --repo "$REPO" --json jobs \
    --jq '[.jobs[] | select(.conclusion == "cancelled" and ((.steps | length) == 0))] | length')
  if [ "$FAILED" = "0" ] && [ "$NORUNNER" != "0" ]; then
    echo "cancelled without a runner: $NORUNNER job(s). This is not a code failure. To run them again (the gate asks first):"
    echo "  gh run rerun $RUN --repo $REPO --failed"
  else
    echo "failed jobs $FAILED, cancelled without a runner $NORUNNER: read the log before running anything again"
  fi
fi

# 試験の件数 (全体の行だけ。100 件より少ない組の行は出さない) と、アプリの確認の行。
# 道具 (tools/monkey) の段からは、MONKEY OK・FAILED の行、終了コードが 0 でない場面・種の行 (「名前: exit N |」)、
# 安全な起動の場面の行 (run_safe_launch.sh の「A: ok |」「B: FAILED (…) |」)、本物の設定の違いの行 (REAL SETTINGS DIFF) を拾う
# ログは、1 度だけ取る (一時のファイル。終わりに消す)
LOG="$(mktemp)"
gh run view "$RUN" --repo "$REPO" --log > "$LOG" 2> /dev/null
grep -a -E "Executed [0-9]{3,} tests, with|UI LOAD OK|CHECK OK|CHECK FAILED|UI LOAD: SLOW|UI LOAD FAILED|UI LOAD RETRY: the|narrow window|screenshot failed|MONKEY (OK|FAILED)|: exit [1-9][0-9]* \|| [A-Z]: (ok|FAILED|SKIPPED)|REAL SETTINGS DIFF|: SKIPPED \(|NOT TRIED:|has timed out|LEFTOVER APP" "$LOG" \
  | grep -a -v -E 'echo|ui-load-3000-run1\.log' | cut -f1,3-| sed -E 's/[0-9T:.-]+Z //' | cut -c1-200 | sort | uniq -c

# 結果が success でも、試していない物・打ち切られた物が在る事が在る (2026-12-07 の run 47740096686: 8000 行の段が
# 時間で打ち切られ、残ったアプリの為に、道具の場面と種が全部飛ばされたが、結果は success だった)。
# 在れば、終わりに目立つ 1 行を出す
ATTENTION=$(grep -a -E ": SKIPPED \(|NOT TRIED:|has timed out|LEFTOVER APP: (Kikimimi was|could not)|REAL SETTINGS DIFF: [1-9]" "$LOG" | grep -a -v -c -E 'echo')
if [ "$ATTENTION" != "0" ]; then
  echo "ATTENTION: $ATTENTION line(s) say that something was skipped, cut off by a time limit, left running, or changed the real settings. The conclusion does not cover them: read those lines above."
fi
rm -f "$LOG"
