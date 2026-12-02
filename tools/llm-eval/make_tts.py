# -*- coding: utf-8 -*-
# 問題集 (context.json・context-long.json) の「正しい文」を、場面ごとに 1 つのテキストにして書き出す。
# その後、say で音声にし、アプリの --selftest-whisper で文字起こしする (台本 run_tts.sh)。
# 使い方: /usr/bin/python3 -I make_tts.py <リポジトリの場所> <出力のフォルダ>
import io
import json
import sys

root, out = sys.argv[1], sys.argv[2]
index = []
for name in ("context.json", "context-long.json"):
    data = json.load(io.open(root + "/Tests/Fixtures/llm-eval/" + name, encoding="utf-8"))
    for case in data["audit"]:
        text = "\n".join(case["expected"])
        io.open(out + "/" + case["id"] + ".txt", "w", encoding="utf-8").write(text + "\n")
        index.append(case["id"] + "\t" + case["language"])
io.open(out + "/index.tsv", "w", encoding="utf-8").write("\n".join(index) + "\n")
print(len(index), "scenes")
