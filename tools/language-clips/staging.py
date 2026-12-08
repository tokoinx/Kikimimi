# -*- coding: utf-8 -*-
# 混ざりの確かめを「初めに一部だけ見て、気配が無ければ止める」形 (2 段) にした時に、
# 全部を見る決め方 (選んだ区切りを全部判定する) と結果が変わるかを、測った区切りごとの確率から数える。
# 「初めに見る数」(全体の 1/2・1/3・1/4。下限は --floor) と「気配のしきい値」(0.02〜0.25) を変えて数える。
# 入力の json は、選んだ区切りを「全部を判定した」物にする:
#   build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language <音声のフォルダ> --probe-all --report <json>
#   (--probe-all を付けないと、初めの段で止まった音声は、判定した半分しか入らないので、正しく数えられない)
# manifest.json (mixes.py が作る) を渡すと、本当の言語の時刻から、少ない側の言語を含む区切りの数も出す。
# 使い方: /usr/bin/python3 -I tools/language-clips/staging.py <--report の json> [<manifest.json>] [--detail] [--floor N]
#             [--pattern even|split]
#         /usr/bin/python3 -I tools/language-clips/staging.py --self-test
#   --detail   区切りごとの判定 (言語と確率。manifest が在れば、区切りの中の英語の割合) も出す
#   --floor N  初めに見る数の下限 (既定 8 = アプリの MixedProbe.Staging.standard の firstMin)
#   --pattern  初めの段の位置の取り方 (既定 split)
#              split = アプリの今の位置 (MixedProbe.firstStageIndices)。1 つおきに、真ん中で 1 つずらす
#                      (前の半分は間の 3/4 の所、後ろの半分は間の 1/4 の所。整数だけで計算する)
#              even  = 前の位置 (全体に均等)。2026-12-08 に測った表は、これで作り直せる (標準出力は前と同じ)
#   --self-test  split の決めた位置が、決めた表 (9…24 個。下限 8・半分) と同じかを確かめる。入力は要らない。
#              表は Tests/KikimimiCoreTests/MixedProbeStagingTests.swift の standardFirstStage と同じ物。
#              片方を変えたら、もう片方も変える
import json
import math
import os
import sys

TAUS = [0.02, 0.05, 0.10, 0.25]
SHARES = [(1, 2), (1, 3), (1, 4)]
FLOOR = 8

PATTERN = "split"

USAGE = ("使い方: /usr/bin/python3 -I tools/language-clips/staging.py"
         " <--report の json> [<manifest.json>] [--detail] [--floor N] [--pattern even|split]\n"
         "       /usr/bin/python3 -I tools/language-clips/staging.py --self-test\n"
         "  --report の json は、--probe-all を付けて、全部を判定した物にする\n"
         "  --pattern は初めの段の位置 (既定 split = アプリの今の位置。even = 前の均等な位置)\n")

# split の決めた位置の表 (下限 8・半分。選んだ数 → 初めの段の番号)。
# Tests/KikimimiCoreTests/MixedProbeStagingTests.swift の standardFirstStage と同じ物。片方を変えたら、もう片方も変える
SELF_TEST_TABLE = {
    9: [0, 1, 3, 4, 5, 6, 7, 8],
    10: [0, 2, 3, 4, 5, 6, 7, 9],
    11: [1, 2, 3, 5, 6, 7, 8, 9],
    12: [1, 2, 4, 5, 6, 7, 9, 10],
    13: [1, 2, 4, 6, 7, 8, 10, 11],
    14: [1, 3, 4, 6, 7, 9, 10, 12],
    15: [1, 3, 5, 7, 8, 9, 11, 13],
    16: [1, 3, 5, 7, 8, 10, 12, 14],
    17: [1, 3, 5, 7, 8, 9, 11, 13, 15],
    18: [1, 3, 5, 7, 8, 10, 12, 14, 16],
    19: [1, 3, 5, 7, 9, 10, 11, 13, 15, 17],
    20: [1, 3, 5, 7, 9, 10, 12, 14, 16, 18],
    21: [1, 3, 5, 7, 9, 10, 11, 13, 15, 17, 19],
    22: [1, 3, 5, 7, 9, 10, 12, 14, 16, 18, 20],
    23: [1, 3, 5, 7, 9, 11, 12, 13, 15, 17, 19, 21],
    24: [1, 3, 5, 7, 9, 11, 12, 14, 16, 18, 20, 22],
}


def lang_of(p):
    if p.get("detected") is not None and p.get("confidence") is not None:
        return p["detected"]
    if p.get("other"):
        return "other:" + p["other"]
    return None


def minor(p):
    """判定された側でない候補 (日本語か英語) の確率"""
    return 1.0 - p["confidence"]


def settled(probes, idx, tau):
    """初めの段の区切りが、どれも同じ 1 つの言語で、もう一方の言語の気配 (tau 以上) が無い"""
    langs = set(lang_of(probes[i]) for i in idx)
    if None in langs or len(langs) != 1:
        return False
    one = next(iter(langs))
    if one.startswith("other:"):
        return True
    return all(minor(probes[i]) < tau for i in idx)


def first_count(k, share):
    return min(k, max(FLOOR, int(math.ceil(k * share[0] / float(share[1])))))


def first_stage(k, n1, phase):
    if n1 >= k:
        return tuple(range(k))
    return tuple(sorted(set(min(k - 1, int((j + phase) * k / float(n1))) for j in range(n1))))


def phases(k, n1):
    """位相を変えた時の、初めの段の選び方の全部 (同じ物は 1 つに)。先頭は、決めた位相 (0.5)"""
    out = [first_stage(k, n1, 0.5)]
    for step in range(40):
        s = first_stage(k, n1, (step + 0.5) / 40.0)
        if s not in out:
            out.append(s)
    return out


def split_from(k, n1, front, back):
    """split の並びを作る。i 番目の位置は (front(i) か back(i)) * k // 分母 で、分母は呼ぶ側が決める (下の 2 つ)。
    ここでは 0 未満を 0、k-1 を超えたら k-1 にし、前の番号以下なら 前 + 1 にする。k 以上になったら None"""
    half = n1 // 2
    out = []
    for i in range(n1):
        index = front(i) if i < half else back(i)
        index = max(0, min(k - 1, index))
        if out and index <= out[-1]:
            index = out[-1] + 1
        out.append(index)
    if out and out[-1] >= k:
        return None
    return tuple(out)


def first_stage_split(k, n1):
    """アプリの今の位置 (MixedProbe.firstStageIndices と同じ整数の式)。
    間 (k / n1) ごとに 1 個。前の半分は間の 3/4 の所、後ろの半分は間の 1/4 の所"""
    if n1 >= k:
        return tuple(range(k))
    if n1 <= 0:
        return ()
    s = split_from(k, n1,
                   lambda i: (4 * i + 3) * k // (4 * n1),
                   lambda i: (4 * i + 1) * k // (4 * n1))
    if s is None:
        # アプリの守りと同じ: はみ出したら前の均等な位置 (理屈の上では起きない)
        return tuple(min(k - 1, int((j + 0.5) * k / float(n1))) for j in range(n1))
    return s


def phases_split(k, n1):
    """split の位置をずらした時の、初めの段の選び方の全部 (同じ物は 1 つに)。先頭は決めた位置。
    両方の半分の寄り (3/4 と 1/4) に、同じだけ (t + 0.5)/40 - 0.5 を足す (t = 0…39)。k 以上になった物は捨てる"""
    out = [first_stage_split(k, n1)]
    if n1 >= k or n1 <= 0:
        return out
    for t in range(40):
        s = split_from(k, n1,
                       lambda i: ((80 * i + 21 + 2 * t) * k) // (80 * n1),
                       lambda i: ((80 * i - 19 + 2 * t) * k) // (80 * n1))
        if s is not None and s not in out:
            out.append(s)
    return out


def stage_sets(k, n1):
    """--pattern に合わせた、初めの段の選び方の全部。先頭は決めた位置"""
    if PATTERN == "split":
        return phases_split(k, n1)
    return phases(k, n1)


def self_test():
    """split の決めた位置が、決めた表と同じかを確かめる"""
    global FLOOR
    FLOOR = 8
    bad = []
    for k in sorted(SELF_TEST_TABLE):
        got = list(first_stage_split(k, first_count(k, (1, 2))))
        if got != SELF_TEST_TABLE[k]:
            bad.append("%d: 表 %s / 計算 %s" % (k, SELF_TEST_TABLE[k], got))
    if bad:
        print("SELF-TEST NG")
        for line in bad:
            print("  " + line)
        return 1
    print("SELF-TEST OK")
    return 0


def english_share(p, truth):
    ja = en = 0.0
    for a, b, lang in truth:
        o = min(b, p["end"]) - max(a, p["start"])
        if o > 0:
            if lang == "en":
                en += o
            else:
                ja += o
    return en / (ja + en) if ja + en > 0 else None


def parse_args(argv):
    """返す: (位置の引数, --detail か)。下限 (--floor) は FLOOR に、位置の取り方 (--pattern) は PATTERN に入れる。
    分からない時は None"""
    global FLOOR, PATTERN
    detail = False
    floor = FLOOR
    pattern = PATTERN
    args = []
    i = 1
    while i < len(argv):
        a = argv[i]
        if a == "--detail":
            detail = True
        elif a == "--floor":
            if i + 1 >= len(argv):
                sys.stderr.write("--floor の後に数が要ります\n")
                return None
            try:
                floor = int(argv[i + 1])
            except ValueError:
                sys.stderr.write("--floor の数が読めません: %s\n" % argv[i + 1])
                return None
            if floor < 1:
                sys.stderr.write("--floor は 1 以上にします: %d\n" % floor)
                return None
            i += 1
        elif a == "--pattern":
            if i + 1 >= len(argv):
                sys.stderr.write("--pattern の後に even か split が要ります\n")
                return None
            pattern = argv[i + 1]
            if pattern not in ("even", "split"):
                sys.stderr.write("--pattern は even か split にします: %s\n" % pattern)
                return None
            i += 1
        elif a.startswith("-"):
            sys.stderr.write("知らない指定: %s\n" % a)
            return None
        else:
            args.append(a)
        i += 1
    if len(args) not in (1, 2):
        return None
    for path in args:
        if not os.path.isfile(path):
            sys.stderr.write("ファイルが在りません: %s\n" % path)
            return None
    FLOOR = floor
    PATTERN = pattern
    return args, detail


def main(argv):
    if len(argv) == 2 and argv[1] == "--self-test":
        return self_test()
    parsed = parse_args(argv)
    if parsed is None:
        sys.stderr.write(USAGE)
        return 2
    args, detail = parsed
    report = json.load(open(args[0]))
    manifest = json.load(open(args[1])) if len(args) > 1 else {}
    rows = [r for r in report["rows"] if r["setting"] == "auto" and r["path"] == "probe" and r.get("probe")]
    if PATTERN == "split":
        print("pattern: split (first stage = every other chunk, shifted by one at the middle)")
    print("file | K/probeable | now | evidence/detected | majority | signs>=" + "/".join("%.2f" % t for t in TAUS)
          + " | minority chunks (truth) | first stage: n1 stop? (stop share over phases) for tau " + ", ".join("%.2f" % t for t in TAUS))
    totals = {}
    for r in rows:
        name = r["file"].rsplit(".", 1)[0]
        pr = r["probe"]
        probes = sorted(pr["probes"], key=lambda p: p["start"])
        k = len(probes)
        majority = pr.get("majority")
        signs = []
        for t in TAUS:
            n = 0
            for p in probes:
                lang = lang_of(p)
                if lang is None:
                    n += 1
                elif lang.startswith("other:"):
                    pass
                elif lang != majority or minor(p) >= t:
                    n += 1
            signs.append(n)
        truth = manifest.get(name, {}).get("truth")
        minority = "-"
        if truth:
            shares = [english_share(p, truth) for p in probes]
            en_major = manifest[name]["en_share"] >= 0.5
            cnt = 0
            for s in shares:
                if s is None:
                    continue
                m = (1 - s) if en_major else s
                if m > 0.02:
                    cnt += 1
            minority = "%d" % cnt
        cells = []
        for share in SHARES:
            n1 = first_count(k, share)
            sets = stage_sets(k, n1)
            parts = []
            for t in TAUS:
                stops = [settled(probes, s, t) for s in sets]
                std = "stop" if stops[0] else "full"
                frac = sum(1 for x in stops if x) / float(len(stops))
                parts.append("%s(%.2f)" % (std, frac))
                key = (share, t)
                tot = totals.setdefault(key, {"mixed_missed": 0.0, "mixed": 0, "clean_stop": 0.0, "clean": 0,
                                              "probes_std": 0, "probes_full": 0, "std_changed": 0})
                if pr["decision"] == "mixed":
                    tot["mixed"] += 1
                    tot["mixed_missed"] += frac
                    if stops[0]:
                        tot["std_changed"] += 1
                else:
                    tot["clean"] += 1
                    tot["clean_stop"] += frac
                tot["probes_std"] += n1 if stops[0] else k
                tot["probes_full"] += k
            cells.append("%d/%d: %s [%d sets]" % (n1, k, " ".join(parts), len(sets)))
        print("%s | %d/%d | %s | %d/%d | %s | %s | %s | %s"
              % (name, k, pr["probeableChunks"], pr["decision"], pr["evidence"], pr["detectedCount"], majority,
                 "/".join(str(n) for n in signs), minority, " ; ".join(cells)))
        if detail:
            line = []
            for i, p in enumerate(probes):
                lang = lang_of(p)
                if lang is None:
                    tag = "??"
                elif lang.startswith("other:"):
                    tag = lang[6:] + "*"
                else:
                    tag = "%s%.3f" % (lang, p["confidence"])
                if truth:
                    s = english_share(p, truth)
                    tag += "(en%.0f%%)" % (100 * s) if s is not None else "(-)"
                line.append(tag)
            print("    " + " ".join(line))
    print("")
    print("share tau | mixed files: missed share (avg over phases) , changed at std phase | not-mixed files: stop share | probes used at std phase / now")
    for share in SHARES:
        for t in TAUS:
            tot = totals.get((share, t))
            if not tot:
                continue
            print("%d/%d %.2f | %.3f of %d files (avg miss %.1f%%), std phase changed %d | %.3f of %d | %d / %d"
                  % (share[0], share[1], t, tot["mixed_missed"], tot["mixed"],
                     100 * tot["mixed_missed"] / tot["mixed"] if tot["mixed"] else 0, tot["std_changed"],
                     tot["clean_stop"], tot["clean"], tot["probes_std"], tot["probes_full"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
