# -*- coding: utf-8 -*-
# 「話し声が在るのに、文字にならなかった所」の数え方の見本と、アプリの数えた値との比べ。
# アプリの実装 (Sources/KikimimiCore/UntranscribedSpeech.swift) と、同じ決まり・同じ答えにしてある
# (下の試験の表は、アプリの試験 UntranscribedSpeechTests にも同じ物が入っている)。
#
# 入れる物:
#   speech = VAD (silero) が話し声と決めた区間 (秒)。音の全体の分
#   rows   = 結果の行 (区間) の始めと終わり (秒)
# 決まり (RULES):
#   0. 話し声の区間: 数でない物・終わりが始め以下の物を捨て、時刻の順に並べ、重なる物・つながる物をまとめる。
#      行: 数でない物・終わりが始めより前の物を捨てる (始めと終わりが同じ行は、字が在るので残す)。
#   1. 行は、前と後ろに text_pad 秒ずつ広げ、重なりをまとめる (whisper の時刻と VAD の境目のずれを吸う)。
#   2. 話し声の区間から、広げた行を引いた残りが「かけら」。
#   3. 隣り合うかけらは、すき間が join_gap 秒以下で、すき間の中に (広げた) 行が 1 つも無い時だけ、1 つの「所」にまとめる。
#      所の話し声の長さ = かけらの長さの合計 (すき間は入れない)。
#   4. 話し声の長さが min_hole 秒以上の所だけを数える。
#   5. 数えた所の、話し声の長さの合計が、max(notice_seconds, notice_share * 話し声の全体の長さ) 以上なら、知らせる。
#
# 使い方:
#   /usr/bin/python3 -I tools/language-clips/untranscribed.py --self-test
#   /usr/bin/python3 -I tools/language-clips/untranscribed.py <出力.txt> <報告.json> [--before <前の報告.json>] [--truth <manifest.json> <名前>]
#     出力.txt = 通しの文字起こしの診断 (--selftest-whisper) の出力 (VAD の区間の行を読む)。
#     報告.json = 同じ回の --report (行の細かい時刻と、アプリの数えた値 untranscribed を読む)。
#     --before = 変える前の同じ音声の報告 (行が同じかを見る)。
#     --truth  = 混ざりの音声の manifest.json (mixes.py が書く) と音声の名前 (所の中の、本当の英語の秒を出す)。
#   決まりの数を変えて試す時: --pad 0.5 --join 1.0 --min 2.0 --seconds 10 --share 0.01
#   終了コード: 0 = 見本とアプリが同じ (アプリの値が無い時も 0)。1 = 違う・行が前と違う。2 = 使い方の誤り
import bisect
import io
import json
import os
import re
import sys

RULES = {
    "text_pad": 0.5,
    "join_gap": 1.0,
    "min_hole": 2.0,
    "notice_seconds": 10.0,
    "notice_share": 0.01,
}

USAGE = ("使い方: /usr/bin/python3 -I tools/language-clips/untranscribed.py --self-test\n"
         "        /usr/bin/python3 -I tools/language-clips/untranscribed.py <出力.txt> <報告.json>"
         " [--before <前の報告.json>] [--truth <manifest.json> <名前>]\n")


def finite(x):
    return x == x and x not in (float("inf"), float("-inf"))


def clean(spans):
    """正しくない区間 (数でない・終わりが始め以下) を捨て、時刻の順に並べ、重なる物・つながる物をまとめる"""
    good = sorted((float(a), float(b)) for a, b in spans if finite(a) and finite(b) and b > a)
    out = []
    for a, b in good:
        if out and a <= out[-1][1]:
            out[-1] = (out[-1][0], max(out[-1][1], b))
        else:
            out.append((a, b))
    return out


def assess(speech, rows, rules=None):
    r = dict(RULES)
    if rules:
        r.update(rules)
    speech = clean(speech)
    kept = [(a, b) for a, b in rows if finite(a) and finite(b) and b >= a]
    padded = clean([(a - r["text_pad"], b + r["text_pad"]) for a, b in kept])
    starts = [a for a, _ in padded]
    # 2. かけら
    pieces = []
    k = 0
    for a, b in speech:
        cursor = a
        while k < len(padded) and padded[k][1] <= a:
            k += 1
        j = k
        while j < len(padded) and padded[j][0] < b:
            if padded[j][0] > cursor:
                pieces.append((cursor, padded[j][0]))
            cursor = max(cursor, padded[j][1])
            j += 1
        if cursor < b:
            pieces.append((cursor, b))
    # 3. まとめる (すき間が短く、すき間の中に行が無い時だけ)
    places = []  # [始め, 終わり, 話し声の長さ]
    for a, b in pieces:
        joined = False
        if places and a - places[-1][1] <= r["join_gap"]:
            i = bisect.bisect_left(starts, places[-1][1])
            row_between = i < len(padded) and padded[i][1] <= a
            joined = not row_between
        if joined:
            places[-1][1] = b
            places[-1][2] += b - a
        else:
            places.append([a, b, b - a])
    # 4. 数える所
    holes = [(a, b, s) for a, b, s in places if s >= r["min_hole"]]
    speech_seconds = sum(b - a for a, b in speech)
    hole_seconds = sum(s for _, _, s in holes)
    limit = max(r["notice_seconds"], r["notice_share"] * speech_seconds)
    return {
        "speechSeconds": speech_seconds,
        "uncoveredSeconds": sum(b - a for a, b in pieces),
        "holes": holes,
        "holeSeconds": hole_seconds,
        "limit": limit,
        "notify": bool(holes) and hole_seconds >= limit,
    }


REGULAR = [(100 + 10 * i, 109 + 10 * i) for i in range(200)]

# 試験の表 (アプリの試験にも、同じ入力と答えを入れてある)。(名前, 話し声, 行, 答えの所 [(始め, 終わり, 話し声)], 知らせる[, 決まり])
SELF_TEST = [
    ("no speech", [], [(0, 5)], [], False),
    ("all covered", [(1, 4), (6, 9)], [(1.2, 3.9), (6.1, 8.8)], [], False),
    ("pad hides small edges", [(10, 20)], [(10.4, 19.6)], [], False),
    ("one hole of 3 s is counted but is below the notice limit", [(0, 10)], [(0, 3), (7, 10)], [(3.5, 6.5, 3.0)], False),
    ("a hole shorter than 2 s is not counted", [(0, 10)], [(0, 4), (6.9, 10)], [], False),
    ("pieces joined across a short silence", [(0, 5), (5.6, 7.0), (7.9, 9.4), (12, 20)], [(0, 4.5), (12, 20)],
     [(5.6, 9.4, 2.9)], False),
    ("pieces not joined across a long silence", [(0, 1.5), (3.0, 4.5)], [], [], False),
    ("a row between two pieces keeps them apart", [(0, 12)], [(4.9, 5.1)], [(0.0, 4.4, 4.4), (5.6, 12.0, 6.4)], True),
    ("no rows at all: every speech span is a hole", [(0, 6), (20, 26)], [], [(0.0, 6.0, 6.0), (20.0, 26.0, 6.0)], True),
    ("total of 10 s reaches the limit", [(0, 5), (10, 15), (20, 30)], [(20, 30)], [(0.0, 5.0, 5.0), (10.0, 15.0, 5.0)], True),
    ("total just below 10 s does not", [(0, 5), (10, 14.9), (20, 30)], [(20, 30)], [(0.0, 5.0, 5.0), (10.0, 14.9, 4.9)], False),
    ("long recording: the limit is 1 percent of the speech", [(0, 12)] + REGULAR, REGULAR, [(0.0, 12.0, 12.0)], False),
    ("long recording: above 1 percent", [(0, 19)] + REGULAR, REGULAR, [(0.0, 19.0, 19.0)], True),
    ("unordered and overlapping input", [(8, 10), (0, 6), (5, 9)], [(7, 9.5), (6.5, 8)], [(0.0, 6.0, 6.0)], False),
    ("bad spans are ignored", [(0, 4), (5, 5), (9, 7), (float("nan"), 3)], [(float("inf"), 2), (3.4, 4)], [(0.0, 2.9, 2.9)], False),
    ("a row of zero length still counts as text", [(0, 3)], [(1.5, 1.5)], [], False),
    ("a row whose end is before its start is ignored", [(0, 3)], [(2.0, 1.0)], [(0.0, 3.0, 3.0)], False),
    ("pieces on both sides of a row are never joined", [(0, 10)], [(5.0, 5.1)], [(0.0, 4.8, 4.8), (5.3, 10.0, 4.7)], False,
     {"text_pad": 0.2}),
    ("a row in the silence between two pieces keeps them apart", [(0, 1.5), (2.3, 3.8)], [(1.9, 1.9)], [], False,
     {"text_pad": 0.1}),
    ("without that row the two pieces are one place", [(0, 1.5), (2.3, 3.8)], [], [(0.0, 3.8, 3.0)], False, {"text_pad": 0.1}),
    ("no pad and no joining", [(0, 3), (3.5, 6)], [(1, 2)], [(3.5, 6.0, 2.5)], False, {"text_pad": 0.0, "join_gap": 0.0}),
    ("a smaller notice limit", [(0, 10)], [(0, 3), (7, 10)], [(3.5, 6.5, 3.0)], True, {"notice_seconds": 3.0}),
]


def self_test():
    bad = 0
    for case in SELF_TEST:
        name, speech, rows, holes, notify = case[:5]
        got = assess(speech, rows, case[5] if len(case) > 5 else None)
        got_holes = [(round(a, 3), round(b, 3), round(s, 3)) for a, b, s in got["holes"]]
        want = [(round(a, 3), round(b, 3), round(s, 3)) for a, b, s in holes]
        if got_holes != want or got["notify"] != notify:
            bad += 1
            print("NG  %s: holes %s notify %s (want %s %s)" % (name, got_holes, got["notify"], want, notify))
    print("SELF-TEST OK (%d cases)" % len(SELF_TEST) if bad == 0 else "SELF-TEST FAILED (%d of %d)" % (bad, len(SELF_TEST)))
    return 0 if bad == 0 else 1


VAD = re.compile(r"VAD segment (\d+): start = ([0-9.]+), end = ([0-9.]+)")


def read_vad_passes(path):
    """出力に在る、VAD の区間の並びの全部 (VAD を 1 度走らせるごとに、1 つの並び)"""
    passes = []
    for line in io.open(path, encoding="utf-8", errors="replace"):
        m = VAD.search(line)
        if not m:
            continue
        if int(m.group(1)) == 0 or not passes:
            passes.append([])
        passes[-1].append((float(m.group(2)), float(m.group(3))))
    return passes


def read_vad(path, last=False):
    """音の全体を VAD に掛けた回の区間。文字起こしの中で求めた時 (混ざりの確かめ・270 秒以下の言語の確かめ・「日本語＋英語」) は
    初めの並び。後から求めた時 (報告の reusedMap が false) は、終わりの並び"""
    passes = read_vad_passes(path)
    if not passes:
        return []
    return passes[-1] if last else passes[0]


def overlap(a, b, spans):
    return sum(max(0.0, min(b, e) - max(a, s)) for s, e in spans)


def rows_of(report):
    return [(round(s["start"], 3), round(s["end"], 3), s["text"]) for s in report["segments"]]


def clock(t):
    return "%d:%04.1f" % (t // 60, t % 60)


def main(argv):
    if "--self-test" in argv:
        return self_test()
    rules = {}
    args = []
    before_path = None
    truth = None
    names = {"--pad": "text_pad", "--join": "join_gap", "--min": "min_hole", "--seconds": "notice_seconds",
             "--share": "notice_share"}
    i = 1
    try:
        while i < len(argv):
            if argv[i] in names:
                rules[names[argv[i]]] = float(argv[i + 1])
                i += 2
            elif argv[i] == "--before":
                before_path = argv[i + 1]
                i += 2
            elif argv[i] == "--truth":
                truth = (argv[i + 1], argv[i + 2])
                i += 3
            else:
                args.append(argv[i])
                i += 1
    except (IndexError, ValueError):
        sys.stderr.write(USAGE)
        return 2
    if len(args) != 2 or not all(os.path.isfile(p) for p in args):
        sys.stderr.write(USAGE)
        return 2
    report = json.load(io.open(args[1], encoding="utf-8"))
    offset = float(report.get("from") or 0)
    app = report.get("untranscribed")
    computed_later = bool(app) and not app.get("notAssessedReason") and not app.get("reusedMap")
    speech = read_vad(args[0], last=computed_later)
    rows = [(s["start"] - offset, s["end"] - offset) for s in report["segments"]]
    got = assess(speech, rows, rules)
    name = os.path.basename(args[1]).replace(".json", "")
    bad = 0
    print("%-20s reference: speech %6.1f s, rows %3d, no text %5.1f s, places %2d (%5.1f s), limit %4.1f s, notice %s"
          % (name, got["speechSeconds"], len(rows), got["uncoveredSeconds"], len(got["holes"]), got["holeSeconds"],
             got["limit"], "YES" if got["notify"] else "no"))
    if got["holes"]:
        print("    at " + " ".join("%s+%.1f" % (clock(a + offset), s) for a, b, s in got["holes"]))
    if truth:
        spans = json.load(io.open(truth[0], encoding="utf-8"))[truth[1]]["truth"]
        english = [(a, b) for a, b, lang in spans if lang == "en"]
        inside = sum(overlap(a, b, english) for a, b, _ in got["holes"])
        print("    true English %.1f s; inside the places %.1f s" % (sum(b - a for a, b in english), inside))
    if app is None:
        print("    app: the report has no untranscribed (an app from before this check)")
    elif app.get("notAssessedReason"):
        print("    app: not assessed (%s)" % app["notAssessedReason"])
    else:
        holes = [(h["start"] - offset, h["end"] - offset, h["speech"]) for h in app["holes"]]
        print("    app:       speech %6.1f s,           no text %5.1f s, places %2d (%5.1f s), limit %4.1f s, notice %s, map %s, %d ms"
              % (app["speechSeconds"], app["uncoveredSeconds"], len(holes), app["holeSeconds"], app["limitSeconds"],
                 "YES" if app["notify"] else "no", "reused" if app.get("reusedMap") else "computed", app.get("elapsedMs", -1)))
        same = (not rules
                and len(got["holes"]) == len(holes)
                and abs(got["holeSeconds"] - app["holeSeconds"]) < 0.11
                and abs(got["speechSeconds"] - app["speechSeconds"]) < 0.5
                and got["notify"] == app["notify"]
                and all(abs(w[0] - h[0]) < 0.06 and abs(w[2] - h[2]) < 0.11 for w, h in zip(got["holes"], holes)))
        if rules:
            print("    (rules were changed on the command line: not compared with the app)")
        elif same:
            print("    the reference and the app agree")
        else:
            bad += 1
            print("    THE REFERENCE AND THE APP DIFFER")
    if before_path:
        before = json.load(io.open(before_path, encoding="utf-8"))
        a, b = rows_of(report), rows_of(before)
        if a == b:
            print("    rows are the same as before (%d)" % len(a))
        else:
            bad += 1
            print("    ROWS DIFFER FROM BEFORE (%d now, %d before)" % (len(a), len(b)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
