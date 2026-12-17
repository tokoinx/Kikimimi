# CI の build を待つ道具

`watch-build.sh` は、GitHub Actions の build の run が終わるまで待ち、列 (Xcode 16.2・26.3) ごとの結果と、短いまとめ (試験の件数・アプリの確認の OK の数・落ちた行・片方の列にしか無い確認) を出します。まとめは、手元の確かめと同じ `tools/verify/verify.py` が作ります。

```bash
tools/ci-watch/watch-build.sh <run の ID>
```

run の ID は、push の後に `gh run list --repo tokoinx/Kikimimi --commit <コミットの全部の SHA>` で分かります。20〜30 分かかるので、裏で走らせます。

## 列が「cancelled」になった時

列にランナーが付かないまま 15 分たつと、GitHub がその列を取り消し、run は failure になります。コードの失敗ではありません。

- 見分け方: 列の conclusion が `cancelled` で、段が 1 つも走っていない (道具は、段の数で見ます)。注記は「The job was not acquired by Runner of type hosted even after multiple attempts」。
- 対応: 取り消された列だけを走らせ直す (`gh run rerun <run の ID> --failed`)。この道具は、その命令を出すだけで、自分では走らせ直しません (2026-11-28 に変えた。前は、3 回まで自動で走らせ直していた)。走らせ直しは、この Mac の門が確認を出す命令で、台本の中からだと、確認なしで通ってしまうためです。成功した列は、走らせ直されません。
- 起きた例: 2026-11-26 の 12:35〜15:45 (UTC) に 3 回 (main の a4df723 で 2 回、枝の 314724e で 1 回)。同じ時間帯に、始まるまで 5〜10 分待った列も在りました (ふだんは 3 秒ほど)。Xcode の版には関係なく、GitHub の障害の履歴にも知らせは在りませんでした。
- ログの行: 取り消された列が在ると、run 全体のログ (`gh run view <run> --log`) は 0 行で返ります。その時、道具は、段が走った列だけを、列ごとに読みます (`gh run view --job <列の ID> --log`。`log: read job by job …` の 1 行が出る)。走った列の試験の件数・アプリの確認の行は、いつもと同じ形で出ます (2026-12-16 に足した。12-15 の run 49518613332・49562651004 で、走った列の行まで読めなかったため。49562651004 で、この読み方が働く事を確かめた)。

列が `failure` の時は、走らせ直しません。ログを読んで、原因を見ます。

## 同じコミットの、ほかの run

build のほかに、同じコミットで走った workflow の run (`links`・`finetune` など) の今の様子も、1 行ずつ出します (`other runs for the same commit:` の下。列は、workflow の名前・run の ID・status・conclusion)。この道具が終わるまで待つのは、渡した run の 1 つだけです。ほかの run が success で終わっていない時 (取り消し・失敗・走っている途中) は、終わりに `ATTENTION` の行をもう 1 つ出します。

- `finetune` は、エンジン (`LlamaEngine.swift` など) を変えた push でだけ走り、2 時間半から 3 時間ほどかかります (2026-11-28 の回は 2 時間 19 分、12-08 の回は 3 時間 7 分。12-02 に監査が遅くなり、評価の分が 35 分から 1 時間 38 分に伸びました。上限は 5 時間)。build より後に終わるので、`ATTENTION` が出たら、後で、下の `finetune-result.sh` で結果を見ます。ランナーが付かないまま取り消された時 (段が 0) は、build の列と同じく、走らせ直します。
- 足した理由: 2026-12-08 に、エンジンを変えた push の `finetune` が、ランナーが付かないまま取り消されていたのを、build の結果だけを見ていて、半日見落としました。

## finetune の中身を、前の回と比べる

`finetune-result.sh` は、finetune (LoRA の通し) の run の出力から、候補の表・選ばれた候補・数の行・行ごとの結果を出し、前の回と比べます。読むだけです。

```bash
tools/ci-watch/finetune-result.sh
```

```bash
tools/ci-watch/finetune-result.sh <run の ID> <比べる run の ID>
```

ID を書かない時は、いちばん新しい、終わった run を、その前の、いちばん新しい success の run と比べます。

- なぜ要るか: finetune の合否は「差分ありが、差分なしより多く直し、正しい行を壊さない」だけを見ます。不要な提案が増えた・候補が正しい行を書き換えた・選ばれる候補が変わった・評価が遅くなった、は success のままです。
- 前の回より悪い所が在れば、終わりに `ATTENTION` と、その数 (`base falseSuggestions 0 -> 4` など) を出します。評価の秒は、ランナーで揺れるので、1.5 倍を超えた時だけ出します。無ければ `nothing is worse than in run …` を出します。
- finetune は、監査のコード (`Auditor.swift`・`AuditFill.swift`・`Homophones.swift`・`Phonetics.swift`) を変えた push では走りません。だから、監査の変更の影響は、次にエンジンを変えた push の回で、初めて出ます。`ATTENTION` が出たら、2 つのコミットの間の、監査の変更を見ます。
- 足した理由: 2026-12-08 の回 (success) で、12-02 に監査へ足した「同じ音の語の穴埋め」の為に、Qwen3.5 0.8B の不要な提案が 0 件から 4〜6 件になり (選ばれた差分の 5 件は、どれも than と then の入れ替え)、425 回の候補が正しい行を 1 つ書き換えて退けられ、選ばれる候補が 425 回から 340 回に変わっていました。出力を前の回と並べて読むまで、気づきませんでした。
