#!/usr/bin/env python3
"""What a report says of the case of player 2: what that console has learned and did not come with the mod.
Use: python3 tests/case_data.py re4coop.txt [ingame/case.json]
With a file, what is new is added to it; what it already has stays as it is."""
import json
import re
import sys


def number(s):
    n = 0
    for c in s:
        n = n * 93 + ord(c) - 33
    return n


def unpack(s):
    """A ~ is something that was there before: how far back, three digits, and how long, one digit and eight more."""
    out, i = [], 0
    while i < len(s):
        if s[i] == '~':
            far, long = number(s[i + 1:i + 4]), number(s[i + 4]) + 8
            for _ in range(long):
                out.append(out[-far])
            i += 5
        else:
            out.append(s[i])
            i += 1
    return ''.join(out)


def read(report):
    """The data, or nothing if the report does not have all of it."""
    lines = []
    for line in report.split('\n'):
        m = re.search(r'case as known (\d+): (.*)', line)
        if m:
            lines = lines[:int(m[1]) - 1] + [m[2]]
        m = re.search(r'case as known: that is all, (\d+) lines for (\d+) letters', line)
        if m:
            text = unpack(''.join(lines))
            if len(lines) == int(m[1]) and len(text) == int(m[2]):
                return json.loads(text)


def write(data, path):
    """One thing in each line, so that a change can be read."""
    line = lambda k, v: json.dumps(k) + ':' + json.dumps(v, separators=(',', ':'), sort_keys=True)
    out = ['{' + line('version', data['version'])] + ([line('case', data['case'])] if 'case' in data else [])
    items = [line(k, data['items'][k]) for k in sorted(data['items'])]
    with open(path, 'w') as f:
        f.write(',\n'.join(out) + ',\n"items":{\n' + ',\n'.join(items) + '\n}}\n')


if __name__ == '__main__':
    data = read(open(sys.argv[1], encoding='utf-8', errors='replace').read())
    if not data:
        sys.exit('this report has nothing new, or not all of it')
    case = data.get('case')
    print('version %s, %s, %d things' % (data['version'], 'a case of %d x %d' % (case['cols'], case['rows']) if case else 'the case that is known', len(data['items'])))
    if len(sys.argv) > 2:
        try:
            old = json.load(open(sys.argv[2]))
        except FileNotFoundError:
            old = {'version': data['version'], 'items': {}}
        if old['version'] != data['version']:
            sys.exit('that file is of another version')
        new = [k for k in data['items'] if k not in old['items']]
        old['items'].update({k: data['items'][k] for k in new})
        if case:
            old.setdefault('case', case)
        write(old, sys.argv[2])
        print('%d things are new: %s' % (len(new), ', '.join(sorted(new)) or 'none'))
