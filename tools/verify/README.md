# 確かめを 1 つの命令で行い、短くまとめる道具

```bash
tools/verify/verify.py run
```

全部の試験 → `make app` → `make check-ui` を順に走らせ、終わりに数行だけ出します。

```
1413 tests, 0 failures, 122 s; 26 CHECK OK and UI LOAD OK; training check 121 s
VERIFY OK (full output: …/build/verify/1217-165000)
```

- 画面を変えていない時は `--tests-only`、ほかの作業フォルダ (git の worktree など) は `--repo <場所>`。
- 落ちたら、そこで止まり、落ちた試験の名前・落ちた確認の行・アプリの終了コードを出します。終了コードが 0 でも、試験の件数や「UI LOAD OK」が出力に無ければ、落ちた物と見ます。
- 前に通った時に在った確認が今度は無い時・試験の数が減った時は、`ATTENTION` を出します。
- ほかの重い仕事と重ならないように、`tools/heavy/heavy.py` の順番待ちに入ります。アプリの確認ではウインドウが開き、音が鳴ります。

出来ている出力を、同じ形でまとめる事もできます。GitHub の記録は、列 (Xcode の版) ごとに分けます。`tools/ci-watch/watch-build.sh` も、これを使います。

```bash
tools/verify/verify.py summary <出力のファイル> [<出力のファイル> …]
```

読むのは終了コードと行だけです。絵 (`build/ui-shots`) は、目で見ます。

試験: `python3 tools/verify/test_verify.py` (偽の `swift` と `make` を使います)
