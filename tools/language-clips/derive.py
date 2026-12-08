# -*- coding: utf-8 -*-
# 読み上げで作った 16 言語の wav から、測りに使うほかの音声を作る。
# 使い方:
#   /usr/bin/python3 -I derive.py <wav のフォルダ>
#       混ざり 4・無音や音楽だけ 4・ほか 3 の、合わせて 11 個を、同じフォルダに作る。
#   /usr/bin/python3 -I derive.py --long <wav のフォルダ> <long のフォルダ>
#       長い 3 個を <long のフォルダ> に作る。
# 入力は 16 kHz・1 ch・16 bit に限る (違えば止まる)。標準のライブラリだけを使う。
# 値は、測った時に使った物と同じにしてある。変えると、作り直した物が測った物と合わなくなる。
import math
import os
import random
import struct
import sys
import wave

RATE = 16000
BYTES_PER_SEC = RATE * 2  # 1 ch・16 bit なので、1 秒 = 32000 バイト


def read(folder, code):
    """wav の中の音のバイト列を返す。形が違えば止まる。"""
    path = os.path.join(folder, code + ".wav")
    w = wave.open(path, "rb")
    try:
        shape = (w.getnchannels(), w.getsampwidth(), w.getframerate())
        if shape != (1, 2, RATE):
            sys.exit("形が違います (1 ch・16 bit・16000 Hz であるべき): %s %r" % (path, shape))
        return w.readframes(w.getnframes())
    finally:
        w.close()


def write(folder, name, data):
    path = os.path.join(folder, name + ".wav")
    o = wave.open(path, "wb")
    try:
        o.setnchannels(1)
        o.setsampwidth(2)
        o.setframerate(RATE)
        o.writeframes(data)
    finally:
        o.close()
    print("作った: %s (%.1f 秒)" % (path, len(data) / float(BYTES_PER_SEC)))


def silence(sec):
    return b"\x00\x00" * int(RATE * sec)


def tone(sec, hz=440, amp=6000):
    return b"".join(struct.pack("<h", int(amp * math.sin(2 * math.pi * hz * i / RATE)))
                    for i in range(int(RATE * sec)))


def noise(sec, amp=1500):
    # 種を決めてあるので、毎回同じ雑音になる。
    r = random.Random(7)
    return b"".join(struct.pack("<h", int(r.uniform(-amp, amp))) for _ in range(int(RATE * sec)))


def arpeggio(sec):
    # 音楽の代わり: 0.25 秒ごとに音の高さが変わる、減衰する和音の分散。
    notes = [261.6, 329.6, 392.0, 523.3, 392.0, 329.6]
    out = []
    for i in range(int(RATE * sec)):
        t = i / RATE
        hz = notes[int(t / 0.25) % len(notes)]
        env = math.exp(-6 * (t % 0.25))
        out.append(struct.pack("<h", int(8000 * env * (math.sin(2 * math.pi * hz * t)
                                                        + 0.4 * math.sin(4 * math.pi * hz * t)))))
    return b"".join(out)


def repeat_to(data, seconds):
    """data を、要る長さを超えるまでくり返しつなぎ、頭から切る。"""
    want = int(seconds * RATE) * 2
    buf = b""
    while len(buf) < want:
        buf += data
    return buf[:want]


def derive_short(folder):
    ja, en, ko, zh = read(folder, "ja"), read(folder, "en"), read(folder, "ko"), read(folder, "zh")
    write(folder, "mix-enintro-ja", en[:12 * BYTES_PER_SEC] + silence(0.6) + ja)
    write(folder, "mix-ko-en", ko + silence(0.6) + en)
    write(folder, "mix-ja-ko", ja + silence(0.6) + ko)
    write(folder, "mix-zh-ja-zh",
          zh[:15 * BYTES_PER_SEC] + silence(0.5) + ja[:15 * BYTES_PER_SEC] + silence(0.5) + zh[15 * BYTES_PER_SEC:])
    write(folder, "silence30", silence(30))
    write(folder, "noise30", noise(30))
    write(folder, "tone30", tone(30))
    write(folder, "music30", arpeggio(30))
    write(folder, "silence20-ko", silence(20) + ko)
    write(folder, "music20-ko", arpeggio(20) + ko)
    write(folder, "short-ko-4s", ko[:4 * BYTES_PER_SEC])


def derive_long(src, dst):
    ja, en, ko = read(src, "ja"), read(src, "en"), read(src, "ko")
    write(dst, "ko-60min", repeat_to(ko, 3600))
    write(dst, "ja30-ko30", repeat_to(ja, 1800) + repeat_to(ko, 1800))
    write(dst, "enintro60-ja-28min", repeat_to(en, 60) + repeat_to(ja, 1620))


def main(argv):
    if len(argv) == 2 and argv[1] != "--long":
        derive_short(argv[1])
    elif len(argv) == 4 and argv[1] == "--long":
        os.makedirs(argv[3], exist_ok=True)
        derive_long(argv[2], argv[3])
    else:
        sys.stderr.write("使い方: derive.py <wav のフォルダ>\n"
                         "        derive.py --long <wav のフォルダ> <long のフォルダ>\n")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
