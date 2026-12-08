#!/bin/bash
# finetune (LoRA の通し) の run の「中身」を出し、前の回と比べる。
#
# 使い方: tools/ci-watch/finetune-result.sh [<run の ID>] [<比べる run の ID>] [<リポジトリ。既定は tokoinx/Kikimimi>]
#   run の ID を省く (または - と書く) と、いちばん新しい、終わった finetune の run。
#   比べる run の ID を省く (または - と書く) と、その run より前の、いちばん新しい success の run。
#
# この台本は、読むだけ (gh run list・gh run view)。GitHub の側を変える命令は、台本の中からは走らせない
# (理由は watch-build.sh の頭の注釈)。
#
# なぜ要るか: finetune の合否は「差分ありが、差分なしより多く直し、正しい行を壊さない」だけを見る。
# 不要な提案が増えた・候補が正しい行を書き換えた・選ばれる候補が変わった・評価が遅くなった、は success のままなので、
# 出力を前の回と並べて読まないと気づかない。
#   2026-12-08: 12-02 に監査へ足した「同じ音の語の穴埋め」の為に、Qwen3.5 0.8B で、不要な提案が 0 → 4〜6 件になり、
#   425 回の候補が正しい行を 1 つ書き換えて退けられ、選ばれる候補が 425 回 → 340 回に変わっていた (見つけた行は 4 → 2)。
#   finetune は、監査のコードを変えた push では走らないので、エンジンを変えた push のこの回で、初めて見えた。
#
# 出す物: run ごとに、候補の表 (差分なし・N回)、選ばれた候補、base・adapter の数の行、選ばれた差分の行ごとの結果
# (false suggestion・suggestion only・HARMED・WRONG fix・missed)、中身が 0 の差分の確かめの行。
# 比べる run より悪くなった数が在れば、終わりに「ATTENTION」を出す。
# gh (GitHub CLI) が要る。

RUN="${1:--}"
OLD="${2:--}"
REPO="${3:-tokoinx/Kikimimi}"

if [ "$RUN" = "-" ]; then
  RUN=$(gh run list --repo "$REPO" --workflow finetune --status completed --limit 1 --json databaseId --jq '.[0].databaseId' 2> /dev/null)
fi
if [ -z "$RUN" ] || [ "$RUN" = "null" ]; then
  echo "no finished finetune run was found (usage: tools/ci-watch/finetune-result.sh [<run id>] [<run id to compare with>] [<owner/repo>])"
  exit 2
fi
if [ "$OLD" = "-" ]; then
  # その run より前の、いちばん新しい success の run (run の ID は、新しいほど大きい)
  OLD=$(gh run list --repo "$REPO" --workflow finetune --status success --limit 30 --json databaseId --jq '.[].databaseId' 2> /dev/null \
    | awk -v run="$RUN" '$1 < run' | head -n 1)
fi

NEWLOG="$(mktemp)"
OLDLOG="$(mktemp)"

# ログから、時刻を落とした文だけを出す (長い行 = 絵の中身などは捨てる)
lines() {
  awk -F'\t' 'length($0) < 600 { print $3 }' "$1" | sed -E 's/^[0-9T:.-]+Z //'
}

# run の中身を出す。$1 = run の ID、$2 = ログを置くファイル
show() {
  gh run view "$1" --repo "$REPO" --json headSha,conclusion,createdAt,attempt \
    --jq '"run '"$1"': commit " + .headSha[0:7] + ", " + (if (.conclusion // "") == "" then "-" else .conclusion end) + ", attempt " + (.attempt | tostring) + ", created " + .createdAt'
  gh run view "$1" --repo "$REPO" --log > "$2" 2> /dev/null
  FOUND=$(lines "$2" | grep -a -c -E '^(base   |adapter): \{')
  if [ "$FOUND" = "0" ]; then
    echo "  no result lines in the log (the run did not reach the evaluation, or the log has expired)"
    return
  fi
  lines "$2" \
    | grep -a -E '^ +(差分なし|[0-9]+回): |^▸ いちばん良かった候補|^(base   |adapter): \{|^\[[^]]+\] (false suggestion|suggestion only|HARMED|WRONG fix|missed): |^fixed \(incl|^zero adapter|^no candidate was better' \
    | cut -c1-260 | sed 's/^/  /'
}

# 数を 1 つ取る。$1 = ログ、$2 = base か adapter、$3 = 鍵。無ければ空
num() {
  lines "$1" | grep -a -E "^$2 *: \{" | tail -n 1 | grep -a -o -E "\"$3\": [0-9]+" | grep -a -o -E '[0-9]+$'
}

show "$RUN" "$NEWLOG"
if [ -z "$OLD" ]; then
  echo "no earlier successful finetune run to compare with"
  rm -f "$NEWLOG" "$OLDLOG"
  exit 0
fi
echo "compared with:"
show "$OLD" "$OLDLOG"

# 悪くなった数を数える (増えると悪い物・減ると悪い物・遅くなった評価・退けられた候補・選ばれた候補)
WORSE=""
worse() { WORSE="$WORSE"$'\n'"  $1"; }
for WHO in base adapter; do
  for KEY in falseSuggestions harmed wrongFixes; do
    A=$(num "$OLDLOG" "$WHO" "$KEY"); B=$(num "$NEWLOG" "$WHO" "$KEY")
    if [ -n "$A" ] && [ -n "$B" ] && [ "$B" -gt "$A" ]; then worse "$WHO $KEY $A -> $B"; fi
  done
  A=$(num "$OLDLOG" "$WHO" seconds); B=$(num "$NEWLOG" "$WHO" seconds)
  # 評価の秒は、ランナーで揺れるので、1.5 倍を超えた時だけ
  if [ -n "$A" ] && [ -n "$B" ] && [ "$A" -gt 0 ] && [ $((B * 2)) -gt $((A * 3)) ]; then worse "$WHO seconds $A -> $B (more than 1.5 times)"; fi
done
A=$(( $(num "$OLDLOG" adapter fixedAutomatically || echo 0) + $(num "$OLDLOG" adapter fixedBySuggestion || echo 0) ))
B=$(( $(num "$NEWLOG" adapter fixedAutomatically || echo 0) + $(num "$NEWLOG" adapter fixedBySuggestion || echo 0) ))
if [ "$B" -lt "$A" ]; then worse "adapter fixed (incl. suggestions) $A -> $B"; fi
A=$(lines "$OLDLOG" | grep -a -c -E '^ +[0-9]+回: .*悪くなっている'); B=$(lines "$NEWLOG" | grep -a -c -E '^ +[0-9]+回: .*悪くなっている')
if [ "$B" -gt "$A" ]; then worse "candidates turned down for making things worse $A -> $B"; fi
A=$(lines "$OLDLOG" | grep -a -E '^▸ いちばん良かった候補' | tail -n 1); B=$(lines "$NEWLOG" | grep -a -E '^▸ いちばん良かった候補' | tail -n 1)
if [ -n "$A" ] && [ -n "$B" ] && [ "$A" != "$B" ]; then worse "chosen candidate changed: ${A#▸ いちばん良かった候補: } -> ${B#▸ いちばん良かった候補: }"; fi

if [ -n "$WORSE" ]; then
  COUNT=$(printf '%s\n' "$WORSE" | grep -c -E '^  ')
  echo "ATTENTION: $COUNT difference(s) from run $OLD that the conclusion does not show:$WORSE"
  echo "  The audit code is not among the paths that start finetune, so a change there shows up only here: look at what changed in the audit between the two commits."
else
  echo "nothing is worse than in run $OLD (unneeded suggestions, harmed lines, wrong fixes, fixed lines, turned-down candidates, chosen candidate, evaluation time)"
fi
rm -f "$NEWLOG" "$OLDLOG"
