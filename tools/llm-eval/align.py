# -*- coding: utf-8 -*-
# 本物の文字起こし (say の音声を Whisper に掛けた物) と、元の正しい文を比べ、
# 「聞き取りの違い」を拾って、監査の問題集 (lines = 本物の聞き取り、expected = 違いを正しい語に置き換えた物) を作る。
#
# 使い方: /usr/bin/python3 -I align.py <音声のフォルダ> <出力の問題集.json> [<採らない違いの一覧.txt>]
#
# 決め:
# - 文字起こしの区間を、そのまま 1 行にする (行の切り方・句読点・数の書き方は、Whisper のまま)。
# - 字の並びを比べ (difflib)、「置き換え」の所だけを拾う。句読点・空白・数 (数字・漢数字) だけの違いは、
#   書き方の違いなので拾わない。足された字・消えた字だけの違いも拾わない (言い回しの違い)。
# - 拾った違いは、画面に 1 行ずつ出す (人が見て、聞き取りミスでない物を「採らない一覧」に書く。
#   一覧の 1 行は「場面<TAB>聞き取った語<TAB>正しい語」)。
import difflib
import io
import json
import re
import sys
import unicodedata

folder, out_path = sys.argv[1], sys.argv[2]
skip = set()
if len(sys.argv) > 3:
    for line in io.open(sys.argv[3], encoding="utf-8"):
        line = line.rstrip("\n")
        if line and not line.startswith("#"):
            skip.add(tuple(line.split("\t")))

NUMERIC = set(u"0123456789０１２３４５６７８９一二三四五六七八九十百千万億兆〇.,，")


def is_mark(ch):
    return ch.isspace() or unicodedata.category(ch)[0] in ("P", "S", "Z")


def only_marks_or_numbers(s):
    return all(is_mark(c) or c in NUMERIC for c in s)


def word_bounds(text, a, b, language):
    # 英語は、語の境まで広げる (字の途中で切らない)
    if language != "en":
        return a, b
    while a > 0 and (text[a - 1].isalnum() or text[a - 1] == "'"):
        a -= 1
    while b < len(text) and (text[b].isalnum() or text[b] == "'"):
        b += 1
    return a, b


cases = []
found = 0
for row in io.open(folder + "/index.tsv", encoding="utf-8"):
    row = row.strip()
    if not row:
        continue
    cid, language = row.split("\t")
    try:
        report = json.load(io.open(folder + "/" + cid + ".whisper.json", encoding="utf-8"))
    except Exception as error:
        print("%s: no report (%s)" % (cid, error))
        continue
    segments = [s["text"].strip() for s in report["segments"] if s["text"].strip()]
    reference = io.open(folder + "/" + cid + ".txt", encoding="utf-8").read().replace("\n", " " if language == "en" else "")
    heard = (" " if language == "en" else "").join(segments)
    # 区間ごとの、heard の中の場所
    spans = []
    pos = 0
    for s in segments:
        spans.append((pos, pos + len(s)))
        pos += len(s) + (1 if language == "en" else 0)
    h = heard.lower() if language == "en" else heard
    r = reference.lower() if language == "en" else reference
    matcher = difflib.SequenceMatcher(None, h, r, autojunk=False)
    edits = []  # (heard の場所 a, b, 正しい語)
    for tag, a1, a2, b1, b2 in matcher.get_opcodes():
        if tag != "replace":
            continue
        a1, a2 = word_bounds(heard, a1, a2, language)
        b1, b2 = word_bounds(reference, b1, b2, language)
        wrong, right = heard[a1:a2], reference[b1:b2]
        # 正しい語の端の句読点・空白は、聞き取った語の側に無ければ落とす (句読点の有無は、書き方の違い)
        while right and is_mark(right[0]) and not (wrong and is_mark(wrong[0])):
            right = right[1:]
        while right and is_mark(right[-1]) and not (wrong and is_mark(wrong[-1])):
            right = right[:-1]
        if only_marks_or_numbers(wrong) or only_marks_or_numbers(right):
            continue
        if wrong.lower() == right.lower():
            continue
        if (cid, wrong, right) in skip:
            continue
        edits.append((a1, a2, right))
    expected = []
    for (start, end), text in zip(spans, segments):
        fixed = text
        # 後ろの違いから置き換える (場所がずれないように)
        for a1, a2, right in sorted(edits, reverse=True):
            if a1 >= start and a2 <= end:
                wrong = heard[a1:a2]
                fixed = fixed[:a1 - start] + right + fixed[a2 - start:]
                print("%s\t%s\t%s\t| %s" % (cid, wrong, right, text))
                found += 1
        expected.append(fixed)
    cases.append({"id": "tts-" + cid, "language": language, "lines": segments, "expected": expected})

total = sum(len(c["lines"]) for c in cases)
errors = sum(1 for c in cases for a, b in zip(c["lines"], c["expected"]) if a != b)
io.open(out_path, "w", encoding="utf-8").write(
    json.dumps({"name": "context-tts", "audit": cases, "translation": []}, ensure_ascii=False, indent=1) + "\n")
print("cases %d, lines %d, error lines %d, clean lines %d, differences %d" % (len(cases), total, errors, total - errors, found))
