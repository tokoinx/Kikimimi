# -*- coding: utf-8 -*-
# 言語の判定だけの測りの報告 (--selftest-language --report) を、変える前と後で比べる。
# 行 (音声・設定・道) ごとに、決め・判定した区切りや窓の数・同じ区切りの確率 (小数 3 桁まで) を比べる。
# 使い方: /usr/bin/python3 -I tools/language-clips/compare.py <前の json> <後の json>
import io, json, os, sys

USAGE = "使い方: /usr/bin/python3 -I tools/language-clips/compare.py <前の json> <後の json>\n"

if len(sys.argv) != 3:
    sys.stderr.write(USAGE)
    sys.exit(2)
for path in sys.argv[1:]:
    if not os.path.isfile(path):
        sys.stderr.write("報告の json が在りません: %s\n" % path)
        sys.stderr.write(USAGE)
        sys.exit(2)

def load(path):
    data = json.load(io.open(path, encoding='utf-8'))
    rows = {}
    for r in data['rows']:
        rows[(r['file'], r['setting'], r['path'])] = r
    return data, rows

def summary(r):
    a = r.get('analysis') or {}
    p = r.get('probe') or {}
    return {
        'outcome': a.get('outcome'),
        'languages': ','.join(a.get('languages') or []),
        'used': a.get('used'),
        'mismatch': a.get('mismatch'),
        'reasons': ','.join(a.get('reasons') or []),
        'windows': len(a.get('windows') or []),
        'probe': p.get('decision'),
        'majority': p.get('majority'),
        'checked': len(p.get('probes') or []),
        'selected': p.get('selectedChunks'),
        'evidence': p.get('evidence'),
        'detected': p.get('detectedCount'),
        'ms': a.get('elapsedMs'),
        'vad': r.get('vadMs'),
    }

bd, b = load(sys.argv[1])
ad, a = load(sys.argv[2])
print('rows before %d after %d; only before %d, only after %d' % (len(b), len(a), len(set(b) - set(a)), len(set(a) - set(b))))
decision_keys = ['outcome', 'languages', 'used', 'mismatch', 'probe', 'majority']
changed_decision, stopped, same_all = [], [], 0
sum_ms_b = sum_ms_a = 0
for key in sorted(b):
    if key not in a:
        continue
    sb, sa = summary(b[key]), summary(a[key])
    sum_ms_b += sb['ms'] or 0
    sum_ms_a += sa['ms'] or 0
    d = [k for k in decision_keys if sb[k] != sa[k]]
    if d:
        changed_decision.append((key, d, sb, sa))
    if sb['checked'] != sa['checked'] or sb['windows'] != sa['windows']:
        stopped.append((key, sb, sa))
    elif not d:
        same_all += 1
print('rows with a different decision (outcome/languages/used/mismatch/probe/majority): %d' % len(changed_decision))
for key, d, sb, sa in changed_decision:
    print('  CHANGED', key, d)
    print('     before', sb)
    print('     after ', sa)
print('rows where the number of checked chunks or windows changed: %d' % len(stopped))
for key, sb, sa in stopped:
    print('  %-22s %-5s %-7s checked %s -> %s (selected %s), windows %s -> %s, ms %s -> %s, reasons %s -> %s, evidence %s -> %s' % (
        key[0], key[1], key[2], sb['checked'], sa['checked'], sa['selected'], sb['windows'], sa['windows'], sb['ms'], sa['ms'], sb['reasons'], sa['reasons'], sb['evidence'], sa['evidence']))
print('rows with the same decision and the same counts: %d' % same_all)
print('sum of elapsedMs: before %d, after %d' % (sum_ms_b, sum_ms_a))

# 区切りごとの確率が、同じ区切りで同じか (小数 3 桁まで)
diff_probe = 0
compared = 0
for key in sorted(b):
    if key not in a:
        continue
    pb = {(round(p['start'], 2), round(p['end'], 2)): p for p in ((b[key].get('probe') or {}).get('probes') or [])}
    pa = {(round(p['start'], 2), round(p['end'], 2)): p for p in ((a[key].get('probe') or {}).get('probes') or [])}
    for k, p in pa.items():
        if k not in pb:
            diff_probe += 1
            print('  chunk only in after:', key, k)
            continue
        compared += 1
        q = pb[k]
        if p.get('detected') != q.get('detected') or abs((p.get('confidence') or 0) - (q.get('confidence') or 0)) > 0.0005 or p.get('other') != q.get('other'):
            diff_probe += 1
            print('  chunk differs:', key, k, q.get('detected'), q.get('confidence'), '->', p.get('detected'), p.get('confidence'))
print('chunks compared %d, different %d' % (compared, diff_probe))
