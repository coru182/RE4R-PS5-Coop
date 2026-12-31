#!/usr/bin/env python3
"""What a report says of the case of player 2, as the file it comes from.
Use: python3 tests/case_data.py re4coop.txt [re4coop_models.json]"""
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


if __name__ == '__main__':
    data = read(open(sys.argv[1], encoding='utf-8', errors='replace').read())
    if not data:
        sys.exit('this report does not have it, or not all of it')
    print('version %s, %d pieces of the case, %d things' % (data['version'], len(data['case']['pieces']), len(data['items'])))
    if len(sys.argv) > 2:
        json.dump(data, open(sys.argv[2], 'w'))
