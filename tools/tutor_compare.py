"""Compare two locally scored runs without sending prompts or inferring missing labels."""
import argparse
import json
from pathlib import Path

METERS = ('input', 'output', 'cost', 'ms')
LABELS = ('accuracy', 'citation', 'register_fit', 'transfer')
MEASURES = METERS + LABELS + ('abstention',)
ROLES = {'teacher', 'friend', 'recitation', 'linguist', 'researcher', 'examiner'}


def check(data):
    if not isinstance(data, list) or not data:
        raise ValueError('Expected a nonempty case list')
    rows = {}
    for r in data:
        if not isinstance(r, dict) or not all(isinstance(r.get(k), str) and r[k].strip()
                                              for k in ('case', 'role', 'register')):
            raise ValueError('Invalid case identity')
        key = r['case']
        if key in rows or r['role'] not in ROLES:
            raise ValueError('Duplicate case or unknown role')
        for metric in MEASURES:
            value = r.get(metric)
            if value is None:
                continue
            if metric in METERS:
                if type(value) is not int or not 0 <= value <= 2**53 - 1:
                    raise ValueError('Invalid usage')
            elif type(value) is not bool:
                raise ValueError('Expected true, false or null')
            if metric in LABELS and not (isinstance(r.get('review'), str) and r['review'].strip()):
                raise ValueError('Missing independent review reference')
        rows[key] = r
    return rows


def compare(before, after):
    a, b = check(before), check(after)
    if a.keys() != b.keys() or any(a[k][f] != b[k][f] for f in ('role', 'register') for k in a):
        raise ValueError('Case, role or register mismatch')
    result = {'cases':len(a)}
    for metric in MEASURES:
        pairs = [(a[k].get(metric), b[k].get(metric)) for k in a]
        matched = [(x, y) for x, y in pairs if x is not None and y is not None]
        n = len(matched)
        result[metric] = {
            'paired': n, 'missing': len(a) - n,
            'before': sum(x for x, _ in matched)/n if n else None,
            'after': sum(y for _, y in matched)/n if n else None,
            'delta': sum(y - x for x, y in matched)/n if n else None,
        }
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('before', type=Path)
    parser.add_argument('after', type=Path)
    args = parser.parse_args()
    try:
        runs = []
        for path in (args.before, args.after):
            if not path.is_file() or path.stat().st_size > 8 * 1024 * 1024:
                raise ValueError('Invalid file')
            runs.append(json.loads(path.read_text(encoding='utf-8')))
        report = compare(*runs)
        report['by_role'] = {
            role: compare(*[[row for row in run if row['role'] == role] for run in runs])
            if any(r['role'] == role for r in runs[0]) else None
            for role in sorted(ROLES)
        }
        print(json.dumps(report, indent=2))
    except (OSError, ValueError, RecursionError):
        parser.error('پرونده‌ها، برچسب‌ها و یکسان بودن موارد ارزیابی را بررسی کن.')


if __name__ == '__main__':
    main()
