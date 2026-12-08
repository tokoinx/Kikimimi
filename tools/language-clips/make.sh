#!/bin/bash
# 言語の判定の測りに使う音声を、この Mac の読み上げ (say) で作り直す。
# 出来た音声は、リポジトリの外に置く (macOS の使用許諾 2.F で、システムの声の再配布が認められていない為)。
# 使い方: tools/language-clips/make.sh <出力フォルダ> [--long]
#   <出力>/wav/  に 27 個と expect.json
#   <出力>/long/ に長い 3 個と expect.json (--long の時だけ。合わせて約 345 MB)
set -euo pipefail

usage() {
    echo "使い方: $0 <出力フォルダ> [--long]" >&2
    echo "  出力フォルダは、リポジトリの外にする (例: \"\$TMPDIR/kikimimi-language-clips\")" >&2
}

out=""
long=0
for arg in "$@"; do
    case "$arg" in
        --long) long=1 ;;
        -h|--help) usage; exit 2 ;;
        -*) echo "知らない指定: $arg" >&2; usage; exit 2 ;;
        *)
            if [ -n "$out" ]; then
                echo "出力フォルダは 1 つだけ: $arg" >&2
                usage
                exit 2
            fi
            out="$arg"
            ;;
    esac
done
if [ -z "$out" ]; then
    usage
    exit 2
fi

here="$(cd "$(dirname "$0")" && pwd -P)"
repo="$(git -C "$here" rev-parse --show-toplevel)"
repo="$(cd "$repo" && pwd -P)"

# 出力フォルダを作ってから、実体のパスで、リポジトリの中かどうかを比べる。
mkdir -p "$out"
out="$(cd "$out" && pwd -P)"
case "$out/" in
    "$repo/"*)
        echo "断ります: 出力フォルダがリポジトリの中です ($out)" >&2
        echo "  読み上げの音声をコミットしない為、リポジトリの外を指定してください。" >&2
        exit 2
        ;;
esac

# 言語のコードと、読み上げの声 (測った時と同じ組み合わせ)。
codes=(ja en zh ko es fr de it pt ru vi th id nl hi ar)
voices=(Kyoko Samantha Tingting Yuna "Mónica" Thomas Anna Alice Luciana Milena Linh Kanya Damayanti Xander Lekha Majed)

# 声が全部入っているかを、先に見る。
installed="$(say -v '?')"
missing=()
for v in "${voices[@]}"; do
    # パイプにすると、grep -q が早く終わった時に pipefail で誤って「無い」になるので、文字列で渡す。
    if ! grep -q "^$v " <<<"$installed"; then
        missing+=("$v")
    fi
done
if [ "${#missing[@]}" -gt 0 ]; then
    echo "入っていない声が在ります: ${missing[*]}" >&2
    echo "  システム設定 → アクセシビリティ → 読み上げコンテンツ → システムの声 → 声を管理 から入れてください。" >&2
    exit 1
fi

wav="$out/wav"
mkdir -p "$wav"

# 1. 16 言語を読み上げる (-o を付けるので、音は鳴らない)。
i=0
for code in "${codes[@]}"; do
    v="${voices[$i]}"
    i=$((i + 1))
    tmp="$wav/$code.tmp.aiff"
    echo "読み上げ: $code ($v)"
    say -v "$v" -o "$tmp" -f "$here/text/$code.txt"
    afconvert -f WAVE -d LEI16@16000 -c 1 "$tmp" "$wav/$code.wav"
    rm -f "$tmp"
done

# 2. 16 個から、混ざり・無音・音楽などの 11 個を作る。
/usr/bin/python3 -I "$here/derive.py" "$wav"
cp "$here/expect.json" "$wav/expect.json"
count=$(ls "$wav"/*.wav | wc -l | tr -d ' ')
echo "作った数: $count 個 ($wav)"

# 3. 長い 3 個 (--long の時だけ)。
if [ "$long" -eq 1 ]; then
    longdir="$out/long"
    mkdir -p "$longdir"
    /usr/bin/python3 -I "$here/derive.py" --long "$wav" "$longdir"
    cp "$here/expect-long.json" "$longdir/expect.json"
    lcount=$(ls "$longdir"/*.wav | wc -l | tr -d ' ')
    echo "作った数 (長い物): $lcount 個 ($longdir)"
fi

echo "測り方 (リポジトリの一番上で):"
echo "  build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language \"$wav\""
if [ "$long" -eq 1 ]; then
    echo "  build/Kikimimi.app/Contents/MacOS/Kikimimi --selftest-language \"$out/long\""
fi
