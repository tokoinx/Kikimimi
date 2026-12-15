#!/usr/bin/env python3
"""標準の問題集 (テスト) の場面の JSON を、アプリに埋め込む Swift のファイルにする。

元:   Tests/Fixtures/llm-eval/ の場面のファイル (下の FILES。直すのはこちら)
作る: Sources/KikimimiCore/Growth/BuiltInExamsGenerated.swift (JSON の文を、そのまま文字列として持つだけ)

SwiftPM の resources を使わないのは、アプリを Scripts/build-app.sh が自前で組み立てるので、
Bundle.module の置き場に落とし穴が在るため (モデルの一覧 Scripts/generate-model-catalog.py と同じ考え)。
場面のファイルを直したら、これを走らせて、2 つを一緒に commit する。
走らせ方: /usr/bin/python3 -I tools/llm-eval/embed_exams.py
ずれていると、swift test の BuiltInExamsTests が落ちる。python3 の標準ライブラリだけで動く。
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
FIXTURES = ROOT / "Tests/Fixtures/llm-eval"
OUTPUT = ROOT / "Sources/KikimimiCore/Growth/BuiltInExamsGenerated.swift"

# 埋める場面 (標準の問題集が使う物だけ。どの問題集にどれを入れるかは BuiltInExams.shortFiles・fullFiles)
FILES = ["seed.json", "context.json", "context-long.json", "translation-mini.json", "translation-terms.json"]


def raw_string(text: str) -> str:
    """文を、Swift の生の文字列 (#\"\"\"…\"\"\"#) にする。閉じの印が中に現れないだけの数の # を付ける"""
    hashes = "#"
    while ('"""' + hashes) in text or ("\\" + hashes) in text:
        hashes += "#"
    body = text if text.endswith("\n") else text + "\n"
    return f'{hashes}"""\n{body}"""{hashes}'


def render(texts: list[tuple[str, str]]) -> str:
    items = []
    for name, text in texts:
        items.append(f'        (name: "{name}", json: {raw_string(text)})')
    return (
        "// このファイルは作られた物。手で直さない。\n"
        "// 元は Tests/Fixtures/llm-eval/ の場面のファイル。直したら、次で作り直す:\n"
        "//   /usr/bin/python3 -I tools/llm-eval/embed_exams.py\n"
        "\n"
        "extension BuiltInExams {\n"
        "    /// 埋め込んだ場面のファイルの文 (BuiltInExamsTests が、元のファイルと同じ事を見る)\n"
        "    static let embeddedFiles: [(name: String, json: String)] = [\n"
        + ",\n".join(items)
        + "\n    ]\n"
        "}\n"
    )


def main() -> int:
    texts = []
    for name in FILES:
        path = FIXTURES / name
        text = path.read_text(encoding="utf-8")
        # 読めない JSON は、作る前に止める
        try:
            json.loads(text)
        except ValueError as e:
            print(f"error: {path.relative_to(ROOT)} is not valid JSON: {e}", file=sys.stderr)
            return 1
        texts.append((name, text))
    content = render(texts)
    old = OUTPUT.read_text(encoding="utf-8") if OUTPUT.exists() else None
    if old == content:
        print(f"{OUTPUT.relative_to(ROOT)} is up to date")
        return 0
    OUTPUT.write_text(content, encoding="utf-8")
    print(f"wrote {OUTPUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
