# -*- coding: utf-8 -*-
# 「日本語と英語の混ざりの確かめ」(MixedProbe) の測りに使う、5 分の音声 20 個を作る。
# 元: make.sh が作る読み上げ (say) の ja.wav・en.wav と、リポジトリの試験の音声
#     (Tests/Fixtures/mixed-en-ja.wav = FLEURS の朗読の切り貼り)。
# 出来た音声は、リポジトリの外に置く (読み上げの声の音声は配れないので、コミットしない)。
# 出力フォルダがリポジトリの中なら、何も書かずに断る (終了コード 2)。
# 乱数は、音声の名前ごとに random.Random(<名前>) なので、同じ元からは、いつも同じ物が出来る。
# 使い方: /usr/bin/python3 -I tools/language-clips/mixes.py <ja.wav と en.wav の在るフォルダ> <mixed-en-ja.wav> <出力フォルダ>
#   <出力>/ に 20 個の wav と manifest.json (音声ごとの、本当の言語の時刻)
import array
import json
import os
import random
import sys
import wave

RATE = 16000
FRAME = 160  # 10 ミリ秒

USAGE = ("使い方: /usr/bin/python3 -I tools/language-clips/mixes.py"
         " <ja.wav と en.wav の在るフォルダ> <mixed-en-ja.wav> <出力フォルダ>\n"
         "  出力フォルダは、リポジトリの外にする (例: \"$TMPDIR/kikimimi-language-mixes\")\n")


def read_wav(path):
    w = wave.open(path, "rb")
    try:
        shape = (w.getnchannels(), w.getsampwidth(), w.getframerate())
        if shape != (1, 2, RATE):
            sys.exit("形が違います: %s %r" % (path, shape))
        data = w.readframes(w.getnframes())
    finally:
        w.close()
    a = array.array("h")
    a.frombytes(data)
    return a


def write_wav(path, samples):
    o = wave.open(path, "wb")
    try:
        o.setnchannels(1)
        o.setsampwidth(2)
        o.setframerate(RATE)
        o.writeframes(samples.tobytes())
    finally:
        o.close()


def sentences(samples, min_gap=0.25, min_len=0.6):
    """静かな所 (min_gap 秒以上) で分けた文の並び。端の無音は 50 ミリ秒だけ残す。"""
    n = len(samples) // FRAME
    peaks = [max(abs(x) for x in samples[i * FRAME:(i + 1) * FRAME]) for i in range(n)]
    top = max(peaks) if peaks else 0
    thr = max(250, int(top * 0.03))
    quiet = [p < thr for p in peaks]
    out = []
    i = 0
    need = int(min_gap * 100)
    start = None
    run = 0
    last_loud = None
    for i in range(n):
        if quiet[i]:
            run += 1
            if start is not None and run >= need:
                out.append((start, last_loud + 1))
                start = None
        else:
            if start is None:
                start = i
            last_loud = i
            run = 0
    if start is not None:
        out.append((start, last_loud + 1))
    pad = 5
    result = []
    for a, b in out:
        if (b - a) / 100.0 < min_len:
            continue
        a2 = max(0, a - pad) * FRAME
        b2 = min(n, b + pad) * FRAME
        result.append(samples[a2:b2])
    return result


def silence(seconds):
    return array.array("h", [0]) * int(RATE * seconds)


class Bank(object):
    """言語ごとの文を、順にくり返し出す。"""

    def __init__(self, table):
        self.table = table
        self.pos = dict((k, 0) for k in table)

    def take(self, lang):
        items = self.table[lang]
        s = items[self.pos[lang] % len(items)]
        self.pos[lang] += 1
        return s

    def mean(self, lang):
        items = self.table[lang]
        return sum(len(s) for s in items) / float(len(items)) / RATE


def pause(rng):
    """文と文の間 (言語の切り替わりでも同じ決め方)。4 回に 1 回は長い間。"""
    if rng.random() < 0.25:
        return rng.uniform(0.9, 1.5)
    return rng.uniform(0.45, 0.7)


def render(order, bank, rng):
    """order (言語の並び) を音にする。返す: (音, [[始まり, 終わり, 言語], ...])"""
    out = array.array("h")
    out.extend(silence(0.3))
    truth = []
    for k, lang in enumerate(order):
        if k > 0:
            out.extend(silence(pause(rng)))
        s = bank.take(lang)
        a = len(out) / float(RATE)
        out.extend(s)
        truth.append([round(a, 2), round(len(out) / float(RATE), 2), lang])
    out.extend(silence(0.3))
    return out, truth


MEAN_PAUSE = 0.25 * 1.2 + 0.75 * 0.575


def counts(bank, major, minor, p, total):
    dm = bank.mean(minor) + MEAN_PAUSE
    dM = bank.mean(major) + MEAN_PAUSE
    n_minor = max(1, int(round(p * total / dm)))
    n_major = max(1, int(round((1 - p) * total / dM)))
    return n_major, n_minor


def order_scatter(bank, major, minor, p, total, rng):
    """minor の文を 1 文ずつ、全体に散らす (位置は、等分した枠の中で乱数)。"""
    n_major, n_minor = counts(bank, major, minor, p, total)
    slots = set()
    for j in range(n_minor):
        lo = 1 + int(j * (n_major - 1) / float(n_minor))
        hi = max(lo, int((j + 1) * (n_major - 1) / float(n_minor)))
        slot = rng.randint(lo, hi)
        while slot in slots:
            slot += 1
        slots.add(slot)
    order = []
    for i in range(n_major + 1):
        if i in slots:
            order.append(minor)
        if i < n_major:
            order.append(major)
    return order


def order_block(bank, major, minor, p, total, where):
    """minor の文を 1 か所にまとめる (where = 全体のどのあたりか。0〜1)。"""
    n_major, n_minor = counts(bank, major, minor, p, total)
    at = int(where * n_major)
    return [major] * at + [minor] * n_minor + [major] * (n_major - at)


def order_alternate(bank, major, minor, k_major, k_minor, total):
    unit = k_major * (bank.mean(major) + MEAN_PAUSE) + k_minor * (bank.mean(minor) + MEAN_PAUSE)
    n = max(1, int(round(total / unit)))
    return ([major] * k_major + [minor] * k_minor) * n


def inside_repo(out):
    """出力フォルダが、リポジトリの中か。実体のパスで比べる (まだ無いフォルダでもよい)。
    リポジトリの根は、この台本の場所 (tools/language-clips/) の 2 つ上。"""
    here = os.path.dirname(os.path.realpath(__file__))
    repo = os.path.realpath(os.path.join(here, os.pardir, os.pardir))
    target = os.path.realpath(out)
    return target == repo or target.startswith(repo + os.sep), target


def main(argv):
    if len(argv) != 4:
        sys.stderr.write(USAGE)
        return 2
    src, fixture, out = argv[1], argv[2], argv[3]

    # 何かを書く前に、出力フォルダがリポジトリの中でないかを見る。
    inside, target = inside_repo(out)
    if inside:
        sys.stderr.write("断ります: 出力フォルダがリポジトリの中です (%s)\n" % target)
        sys.stderr.write("  読み上げの音声をコミットしない為、リポジトリの外を指定してください。\n")
        return 2

    # 元の音声が無い時は、分かる文を出して止まる。
    for path in (os.path.join(src, "ja.wav"), os.path.join(src, "en.wav"), fixture):
        if not os.path.isfile(path):
            sys.stderr.write("元の音声が在りません: %s\n" % path)
            sys.stderr.write(USAGE)
            return 2

    os.makedirs(out, exist_ok=True)

    synth = {"ja": sentences(read_wav(os.path.join(src, "ja.wav"))),
             "en": sentences(read_wav(os.path.join(src, "en.wav")))}
    fx = read_wav(fixture)

    def cut(a, b):
        return fx[int(a * RATE):int(b * RATE)]

    # 試験の音声の区間 (Tests/Fixtures/README.md の表)
    real = {"en": sentences(cut(0.30, 15.36)) + sentences(cut(26.77, 36.02)),
            "ja": sentences(cut(16.06, 26.07)) + sentences(cut(36.02, 47.49))}
    for name, table in (("synth", synth), ("real", real)):
        for lang in ("ja", "en"):
            print("%s %s: %d 文 (%s 秒)" % (name, lang, len(table[lang]),
                                          ", ".join("%.1f" % (len(s) / float(RATE)) for s in table[lang])))

    total = 300.0
    plans = []
    for tag, table in (("s", synth), ("r", real)):
        plans += [
            (tag + "-ja", table, lambda b, r: order_alternate(b, "ja", "en", 1, 0, total)),
            (tag + "-en", table, lambda b, r: order_alternate(b, "en", "ja", 1, 0, total)),
            (tag + "-ja-en10s", table, lambda b, r: order_scatter(b, "ja", "en", 0.10, total, r)),
            (tag + "-ja-en20s", table, lambda b, r: order_scatter(b, "ja", "en", 0.20, total, r)),
            (tag + "-ja-en30s", table, lambda b, r: order_scatter(b, "ja", "en", 0.30, total, r)),
            (tag + "-ja-en20b", table, lambda b, r: order_block(b, "ja", "en", 0.20, total, 0.55)),
            (tag + "-en-ja20s", table, lambda b, r: order_scatter(b, "en", "ja", 0.20, total, r)),
            (tag + "-alt11", table, lambda b, r: order_alternate(b, "ja", "en", 1, 1, total)),
        ]
    plans += [
        ("s-ja-en10b", synth, lambda b, r: order_block(b, "ja", "en", 0.10, total, 0.55)),
        ("s-en-ja10s", synth, lambda b, r: order_scatter(b, "en", "ja", 0.10, total, r)),
        ("s-en-ja30s", synth, lambda b, r: order_scatter(b, "en", "ja", 0.30, total, r)),
        ("s-alt21", synth, lambda b, r: order_alternate(b, "ja", "en", 2, 1, total)),
    ]

    manifest = {}
    for name, table, make in plans:
        rng = random.Random(name)
        bank = Bank(table)
        order = make(bank, rng)
        audio, truth = render(order, bank, rng)
        write_wav(os.path.join(out, name + ".wav"), audio)
        seconds = dict(ja=0.0, en=0.0)
        for a, b, lang in truth:
            seconds[lang] += b - a
        spoken = seconds["ja"] + seconds["en"]
        manifest[name] = {"seconds": round(len(audio) / float(RATE), 1),
                          "ja": round(seconds["ja"], 1), "en": round(seconds["en"], 1),
                          "en_share": round(seconds["en"] / spoken, 3) if spoken else 0,
                          "truth": truth}
        print("作った: %s %.1f 秒 (ja %.1f 秒, en %.1f 秒, en の割合 %.2f, 文 %d)"
              % (name, len(audio) / float(RATE), seconds["ja"], seconds["en"],
                 seconds["en"] / spoken if spoken else 0, len(truth)))
    with open(os.path.join(out, "manifest.json"), "w") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
