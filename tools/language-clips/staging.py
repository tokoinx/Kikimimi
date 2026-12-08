# -*- coding: utf-8 -*-
# 混ざりの確かめを「初めに一部だけ見て、気配が無ければ止める」形 (2 段) にした時に、
# 全部を見る決め方 (選んだ区切りを全部判定する) と結果が変わるかを、測った区切りごとの確率から数える。
# 「初めに見る数」(全体の 1/2・1/3・1/4。下限は --floor) と「気配のしきい値」(0.02〜0.25) を変えて数える。
# 入力の json は、選んだ区切りを「全部を判定した」物にする:
#   build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language <音声のフォルダ> --probe-all --report <json>
#   (--probe-all を付けないと、初めの段で止まった音声は、判定した半分しか入らないので、正しく数えられない)
# manifest.json (mixes.py が作る) を渡すと、本当の言語の時刻から、少ない側の言語を含む区切りの数も出す。
# 使い方: /usr/bin/python3 -I tools/language-clips/staging.py <--report の json> [<manifest.json>] [--detail] [--floor N]
#   --detail   区切りごとの判定 (言語と確率。manifest が在れば、区切りの中の英語の割合) も出す
#   --floor N  初めに見る数の下限 (既定 8 = アプリの MixedProbe.Staging.standard の firstMin)
import json
import math
import os
import sys

TAUS = [0.02, 0.05, 0.10, 0.25]
SHARES = [(1, 2), (1, 3), (1, 4)]
FLOOR = 8

USAGE = ("使い方: /usr/bin/python3 -I tools/language-clips/staging.py"
         " <--report の json> [<manifest.json>] [--detail] [--floor N]\n"
         "  --report の json は、--probe-all を付けて、全部を判定した物にする\n")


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
    """返す: (位置の引数, --detail か)。下限 (--floor) は、FLOOR に入れる。分からない時は None"""
    global FLOOR
    detail = False
    floor = FLOOR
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
    return args, detail


def main(argv):
    parsed = parse_args(argv)
    if parsed is None:
        sys.stderr.write(USAGE)
        return 2
    args, detail = parsed
    report = json.load(open(args[0]))
    manifest = json.load(open(args[1])) if len(args) > 1 else {}
    rows = [r for r in report["rows"] if r["setting"] == "auto" and r["path"] == "probe" and r.get("probe")]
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
            sets = phases(k, n1)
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
