# -*- coding: utf-8 -*-
# 本物の設定 (local.kikimimi.app) を、確認の前と後で比べ、窓の分け方の鍵だけが違うかを見る (manual_check.sh が使う)。
# 設定は読むだけ。書き戻すのは、呼ぶ側 (defaults write) が行う。
# 使い方:
#   /usr/bin/python3 -I settings_key.py compare <前.plist> <後.plist> <鍵>
#       出力: same (違いが無い) / only-key (その鍵だけが違う) / other <違う鍵の並び> (ほかの鍵も違う)
#   /usr/bin/python3 -I settings_key.py values <前.plist> <鍵>
#       その鍵の値 (文字の並び) を 1 行に 1 つ出す。鍵が無ければ、何も出さずに 3 で終わる。文字の並びでなければ 4 で終わる。
# plist は `defaults export local.kikimimi.app <ファイル>` で作る。ファイルが無い・空の時は、設定が空として読む。
import os
import plistlib
import sys


def load(path):
    if not os.path.exists(path) or os.path.getsize(path) == 0:
        return {}
    with open(path, "rb") as f:
        return plistlib.load(f)


def main():
    if len(sys.argv) >= 5 and sys.argv[1] == "compare":
        before, after, key = load(sys.argv[2]), load(sys.argv[3]), sys.argv[4]
        changed = sorted(k for k in set(before) | set(after) if before.get(k) != after.get(k))
        if not changed:
            print("same")
        elif changed == [key]:
            print("only-key")
        else:
            print("other " + ", ".join(changed))
        return 0
    if len(sys.argv) >= 4 and sys.argv[1] == "values":
        before, key = load(sys.argv[2]), sys.argv[3]
        if key not in before:
            return 3
        value = before[key]
        if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
            return 4
        for v in value:
            print(v)
        return 0
    sys.stderr.write("usage: settings_key.py compare <before.plist> <after.plist> <key> | values <before.plist> <key>\n")
    return 2


sys.exit(main())
