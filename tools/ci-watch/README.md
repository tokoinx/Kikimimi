# CI の build を待つ道具

`watch-build.sh` は、GitHub Actions の build の run が終わるまで待ち、列 (Xcode 16.2・26.3) ごとの結果と、試験の件数、アプリの確認の行を短く出します。

```bash
tools/ci-watch/watch-build.sh <run の ID>
```

run の ID は、push の後に `gh run list --repo tokoinx/Kikimimi --commit <コミットの全部の SHA>` で分かります。20〜30 分かかるので、裏で走らせます。

## 列が「cancelled」になった時

列にランナーが付かないまま 15 分たつと、GitHub がその列を取り消し、run は failure になります。コードの失敗ではありません。

- 見分け方: 列の conclusion が `cancelled` で、段が 1 つも走っていない (道具は、段の数で見ます)。注記は「The job was not acquired by Runner of type hosted even after multiple attempts」。
- 対応: 取り消された列だけを走らせ直す (`gh run rerun <run の ID> --failed`)。この道具は、その命令を出すだけで、自分では走らせ直しません (2026-11-28 に変えた。前は、3 回まで自動で走らせ直していた)。走らせ直しは、この Mac の門が確認を出す命令で、台本の中からだと、確認なしで通ってしまうためです。成功した列は、走らせ直されません。
- 起きた例: 2026-11-26 の 12:35〜15:45 (UTC) に 3 回 (main の a4df723 で 2 回、枝の 314724e で 1 回)。同じ時間帯に、始まるまで 5〜10 分待った列も在りました (ふだんは 3 秒ほど)。Xcode の版には関係なく、GitHub の障害の履歴にも知らせは在りませんでした。

列が `failure` の時は、走らせ直しません。ログを読んで、原因を見ます。

## 同じコミットの、ほかの run

build のほかに、同じコミットで走った workflow の run (`links`・`finetune` など) の今の様子も、1 行ずつ出します (`other runs for the same commit:` の下。列は、workflow の名前・run の ID・status・conclusion)。この道具が終わるまで待つのは、渡した run の 1 つだけです。ほかの run が success で終わっていない時 (取り消し・失敗・走っている途中) は、終わりに `ATTENTION` の行をもう 1 つ出します。

- `finetune` は、エンジン (`LlamaEngine.swift` など) を変えた push でだけ走り、ふだんは 2 時間半ほどかかります (2026-12-08 の回は、ランナーが遅く、3 時間を超えました。上限は 5 時間)。build より後に終わるので、`ATTENTION` が出たら、後で `gh run view <run の ID>` で結果を見ます。ランナーが付かないまま取り消された時 (段が 0) は、build の列と同じく、走らせ直します。
- 足した理由: 2026-12-08 に、エンジンを変えた push の `finetune` が、ランナーが付かないまま取り消されていたのを、build の結果だけを見ていて、半日見落としました。
