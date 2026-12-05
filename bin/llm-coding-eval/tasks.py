"""Synthetic coding tasks with hidden tests for run.py.

Each task: id, kind (py, bash, sql, nix), prompt, ref (a known-good answer that
`run.py --selftest` must pass) and test (Python, run in a dir holding the
model's answer as solution.<ext>). Nothing here is private.
"""

from __future__ import annotations

EXT = {"py": "py", "bash": "sh", "sql": "sql", "nix": "nix"}

TASKS: list[dict] = []


def task(id: str, kind: str, prompt: str, ref: str, test: str) -> None:
    TASKS.append({"id": id, "kind": kind, "prompt": prompt.strip(), "ref": ref.strip() + "\n", "test": test.strip() + "\n"})


# ---------- Python functions ----------

task(
    "two_sum", "py",
    "Write `two_sum(nums, target)`. Return a tuple `(i, j)` with `i < j` and `nums[i] + nums[j] == target`. "
    "If several pairs exist, return the one with the smallest `j`, then the smallest `i`. Return `None` if there is none.",
    """
def two_sum(nums, target):
    seen = {}
    for j, x in enumerate(nums):
        need = target - x
        if need in seen:
            return (seen[need], j)
        seen.setdefault(x, j)
    return None
""",
    """
from solution import two_sum
assert two_sum([2, 7, 11, 15], 9) == (0, 1)
assert two_sum([3, 3], 6) == (0, 1)
assert two_sum([1, 2, 3], 7) is None
assert two_sum([1, 5, 5, 1, 5], 6) == (0, 1)
assert two_sum([4, 1, 4, 4], 8) == (0, 2)
assert two_sum([], 0) is None
""",
)

task(
    "roman_to_int", "py",
    "Write `roman_to_int(s)` converting a valid Roman numeral (1 to 3999) to an int.",
    """
def roman_to_int(s):
    v = {"I": 1, "V": 5, "X": 10, "L": 50, "C": 100, "D": 500, "M": 1000}
    t = 0
    for a, b in zip(s, s[1:] + " "):
        x = v[a]
        t += -x if b in v and v[b] > x else x
    return t
""",
    """
from solution import roman_to_int
assert roman_to_int("III") == 3
assert roman_to_int("IV") == 4
assert roman_to_int("IX") == 9
assert roman_to_int("LVIII") == 58
assert roman_to_int("MCMXCIV") == 1994
assert roman_to_int("MMMCMXCIX") == 3999
""",
)

task(
    "valid_brackets", "py",
    "Write `is_balanced(s)` returning True when the brackets `()[]{}` in `s` are balanced and correctly nested. "
    "Ignore all other characters.",
    """
def is_balanced(s):
    pair = {")": "(", "]": "[", "}": "{"}
    st = []
    for c in s:
        if c in "([{":
            st.append(c)
        elif c in pair:
            if not st or st.pop() != pair[c]:
                return False
    return not st
""",
    """
from solution import is_balanced
assert is_balanced("")
assert is_balanced("a(b)[c]{d}")
assert is_balanced("{[()]}")
assert not is_balanced("(]")
assert not is_balanced("((")
assert not is_balanced(")(")
assert not is_balanced("{[}]")
assert is_balanced("no brackets at all")
""",
)

task(
    "merge_intervals", "py",
    "Write `merge_intervals(intervals)` taking a list of `(start, end)` tuples with `start <= end`, in any order. "
    "Return a sorted list of tuples where overlapping or touching intervals (`end == next start`) are merged. "
    "Do not mutate the input.",
    """
def merge_intervals(intervals):
    out = []
    for s, e in sorted(intervals):
        if out and s <= out[-1][1]:
            out[-1] = (out[-1][0], max(out[-1][1], e))
        else:
            out.append((s, e))
    return out
""",
    """
from solution import merge_intervals
assert merge_intervals([]) == []
assert merge_intervals([(1, 3), (2, 6), (8, 10), (15, 18)]) == [(1, 6), (8, 10), (15, 18)]
assert merge_intervals([(1, 4), (4, 5)]) == [(1, 5)]
assert merge_intervals([(5, 6), (1, 10)]) == [(1, 10)]
x = [(3, 4), (1, 2)]
merge_intervals(x)
assert x == [(3, 4), (1, 2)]
assert merge_intervals([(1, 1), (1, 1)]) == [(1, 1)]
""",
)

task(
    "lru_cache", "py",
    "Write a class `LRUCache(capacity)` with `get(key)` (returns the value or -1) and `put(key, value)`. "
    "Both count as a use of the key. When `put` would exceed capacity, evict the least recently used key. "
    "Both operations must be O(1).",
    """
from collections import OrderedDict

class LRUCache:
    def __init__(self, capacity):
        self.c = capacity
        self.d = OrderedDict()

    def get(self, key):
        if key not in self.d:
            return -1
        self.d.move_to_end(key)
        return self.d[key]

    def put(self, key, value):
        self.d[key] = value
        self.d.move_to_end(key)
        if len(self.d) > self.c:
            self.d.popitem(last=False)
""",
    """
from solution import LRUCache
c = LRUCache(2)
c.put(1, 1)
c.put(2, 2)
assert c.get(1) == 1
c.put(3, 3)
assert c.get(2) == -1
c.put(4, 4)
assert c.get(1) == -1
assert c.get(3) == 3
assert c.get(4) == 4
c = LRUCache(1)
c.put(1, 10)
c.put(1, 11)
assert c.get(1) == 11
c.put(2, 20)
assert c.get(1) == -1
c = LRUCache(2)
c.put(1, 1)
c.put(2, 2)
c.put(1, 5)
c.put(3, 3)
assert c.get(2) == -1 and c.get(1) == 5
""",
)

task(
    "top_words", "py",
    "Write `top_words(text, k)` returning the `k` most frequent words as a list of `(word, count)` tuples. "
    "A word is a maximal run of ASCII letters, compared case-insensitively and returned lowercase. "
    "Order by count descending, ties alphabetical.",
    """
import re
from collections import Counter

def top_words(text, k):
    c = Counter(w.lower() for w in re.findall(r"[A-Za-z]+", text))
    return sorted(c.items(), key=lambda t: (-t[1], t[0]))[:k]
""",
    """
from solution import top_words
assert top_words("the cat The dog the end", 2) == [("the", 3), ("cat", 1)]
assert top_words("b a b a c", 3) == [("a", 2), ("b", 2), ("c", 1)]
assert top_words("don't stop", 5) == [("don", 1), ("stop", 1), ("t", 1)]
assert top_words("", 3) == []
assert top_words("x1y", 5) == [("x", 1), ("y", 1)]
""",
)

task(
    "flatten", "py",
    "Write `flatten(x)`, a generator that yields the leaf values of arbitrarily nested lists and tuples in order. "
    "Strings and bytes are leaves, not iterated.",
    """
def flatten(x):
    if isinstance(x, (list, tuple)):
        for i in x:
            yield from flatten(i)
    else:
        yield x
""",
    """
from solution import flatten
import types
assert isinstance(flatten([1]), types.GeneratorType)
assert list(flatten([1, [2, [3, (4, 5)]], 6])) == [1, 2, 3, 4, 5, 6]
assert list(flatten(["ab", ["cd"]])) == ["ab", "cd"]
assert list(flatten([])) == []
assert list(flatten([[], [[]]])) == []
assert list(flatten(7)) == [7]
assert list(flatten([b"xy", None])) == [b"xy", None]
""",
)

task(
    "parse_duration", "py",
    "Write `parse_duration(s)` converting strings like `1d2h3m4s`, `90m`, `45s` to total seconds (int). "
    "Units are d, h, m, s, each at most once, in that order, each preceded by a non-negative integer. "
    "Raise `ValueError` for an empty string, unknown units, wrong order, repeated units or stray characters.",
    """
import re

def parse_duration(s):
    m = re.fullmatch(r"(?:(\\d+)d)?(?:(\\d+)h)?(?:(\\d+)m)?(?:(\\d+)s)?", s)
    if not s or not m:
        raise ValueError(s)
    d, h, mi, se = (int(g or 0) for g in m.groups())
    return d * 86400 + h * 3600 + mi * 60 + se
""",
    """
from solution import parse_duration
assert parse_duration("1d2h3m4s") == 93784
assert parse_duration("90m") == 5400
assert parse_duration("45s") == 45
assert parse_duration("0s") == 0
assert parse_duration("2d") == 172800
for bad in ["", "5", "5x", "1m1h", "1h1h", "h", "1 h", "-5s", "1.5h", "5ss"]:
    try:
        parse_duration(bad)
    except ValueError:
        pass
    else:
        raise AssertionError(bad)
""",
)

task(
    "common_prefix", "py",
    "Write `common_prefix(words)` returning the longest common prefix of a list of strings (`''` for an empty list).",
    """
def common_prefix(words):
    if not words:
        return ""
    a, b = min(words), max(words)
    i = 0
    while i < len(a) and a[i] == b[i]:
        i += 1
    return a[:i]
""",
    """
from solution import common_prefix
assert common_prefix(["flower", "flow", "flight"]) == "fl"
assert common_prefix(["dog", "car"]) == ""
assert common_prefix([]) == ""
assert common_prefix(["abc"]) == "abc"
assert common_prefix(["", "a"]) == ""
assert common_prefix(["ab", "abc", "ab"]) == "ab"
""",
)

task(
    "rotate_matrix", "py",
    "Write `rotate(m)` returning a new matrix (list of lists) that is `m` rotated 90 degrees clockwise. "
    "`m` may be non-square; it is never empty and its rows have equal length.",
    """
def rotate(m):
    return [list(r) for r in zip(*m[::-1])]
""",
    """
from solution import rotate
assert rotate([[1, 2], [3, 4]]) == [[3, 1], [4, 2]]
assert rotate([[1, 2, 3], [4, 5, 6]]) == [[4, 1], [5, 2], [6, 3]]
assert rotate([[1]]) == [[1]]
m = [[1, 2], [3, 4]]
rotate(m)
assert m == [[1, 2], [3, 4]]
assert rotate([[1], [2], [3]]) == [[3, 2, 1]]
""",
)

task(
    "rle_decode", "py",
    "Write `rle_decode(s)` for run-length encoding where each run is a decimal count followed by one character, "
    "e.g. `'3a2b'` -> `'aaabb'`, `'12x'` -> twelve x's. The character is never a digit. Return `''` for `''`. "
    "Raise `ValueError` if the string does not parse (for example a trailing count).",
    """
import re

def rle_decode(s):
    if not re.fullmatch(r"(?:\\d+\\D)*", s):
        raise ValueError(s)
    return "".join(c * int(n) for n, c in re.findall(r"(\\d+)(\\D)", s))
""",
    """
from solution import rle_decode
assert rle_decode("3a2b") == "aaabb"
assert rle_decode("12x") == "x" * 12
assert rle_decode("") == ""
assert rle_decode("1a1b1c") == "abc"
assert rle_decode("2 1-") == "  -"
assert rle_decode("0z1y") == "y"
for bad in ["3", "a", "3a2", "ab"]:
    try:
        rle_decode(bad)
    except ValueError:
        pass
    else:
        raise AssertionError(bad)
""",
)

task(
    "next_permutation", "py",
    "Write `next_permutation(a)` that rearranges the list `a` in place into the next lexicographically greater "
    "permutation and returns True. If `a` is already the greatest, sort it ascending in place and return False.",
    """
def next_permutation(a):
    i = len(a) - 2
    while i >= 0 and a[i] >= a[i + 1]:
        i -= 1
    if i < 0:
        a.reverse()
        return False
    j = len(a) - 1
    while a[j] <= a[i]:
        j -= 1
    a[i], a[j] = a[j], a[i]
    a[i + 1:] = reversed(a[i + 1:])
    return True
""",
    """
from solution import next_permutation
a = [1, 2, 3]
assert next_permutation(a) is True and a == [1, 3, 2]
a = [3, 2, 1]
assert next_permutation(a) is False and a == [1, 2, 3]
a = [1, 1, 5]
assert next_permutation(a) is True and a == [1, 5, 1]
a = [2, 2, 2]
assert next_permutation(a) is False and a == [2, 2, 2]
a = []
assert next_permutation(a) is False and a == []
a = [1, 3, 2]
assert next_permutation(a) is True and a == [2, 1, 3]
a = [5]
assert next_permutation(a) is False
""",
)

task(
    "toposort", "py",
    "Write `toposort(deps)` where `deps` maps a node to a list of nodes it depends on (they must come first). "
    "Nodes that appear only as dependencies count too. Return a list of all nodes in dependency order; among the "
    "nodes ready at any moment, always pick the smallest. Raise `ValueError` on a cycle.",
    """
import heapq

def toposort(deps):
    nodes = set(deps)
    for v in deps.values():
        nodes.update(v)
    indeg = {n: 0 for n in nodes}
    rev = {n: [] for n in nodes}
    for n, ds in deps.items():
        for d in set(ds):
            indeg[n] += 1
            rev[d].append(n)
    h = [n for n in nodes if indeg[n] == 0]
    heapq.heapify(h)
    out = []
    while h:
        n = heapq.heappop(h)
        out.append(n)
        for m in rev[n]:
            indeg[m] -= 1
            if indeg[m] == 0:
                heapq.heappush(h, m)
    if len(out) != len(nodes):
        raise ValueError("cycle")
    return out
""",
    """
from solution import toposort
assert toposort({}) == []
assert toposort({"b": ["a"], "c": ["b"]}) == ["a", "b", "c"]
assert toposort({"d": ["b", "c"], "c": ["a"], "b": ["a"]}) == ["a", "b", "c", "d"]
assert toposort({"z": [], "y": [], "x": ["z"]}) == ["y", "z", "x"]
assert toposort({"a": ["b", "b"]}) == ["b", "a"]
for bad in [{"a": ["a"]}, {"a": ["b"], "b": ["c"], "c": ["a"]}]:
    try:
        toposort(bad)
    except ValueError:
        pass
    else:
        raise AssertionError(bad)
""",
)

task(
    "median_sorted", "py",
    "Write `median_sorted(a, b)` returning the median (a float) of the combined values of two sorted lists. "
    "At least one list is non-empty. For an even total, average the two middle values.",
    """
def median_sorted(a, b):
    m = sorted(a + b)
    n = len(m)
    return float(m[n // 2]) if n % 2 else (m[n // 2 - 1] + m[n // 2]) / 2
""",
    """
from solution import median_sorted
assert median_sorted([1, 3], [2]) == 2.0
assert median_sorted([1, 2], [3, 4]) == 2.5
assert median_sorted([], [5]) == 5.0
assert median_sorted([0, 0], [0, 0]) == 0.0
assert median_sorted([1], [100, 200, 300]) == 150.0
assert isinstance(median_sorted([2], []), float)
""",
)

task(
    "csv_line", "py",
    "Write `parse_csv_line(line)` splitting one CSV record into a list of strings. Fields are comma-separated; "
    "a field may be wrapped in double quotes, in which case it may contain commas and `\"\"` means a literal quote. "
    "No newlines in input. Do not use the `csv` module. An empty line gives `['']`.",
    """
def parse_csv_line(line):
    out, cur, q, i = [], [], False, 0
    while i < len(line):
        c = line[i]
        if q:
            if c == '"':
                if line[i + 1:i + 2] == '"':
                    cur.append('"')
                    i += 1
                else:
                    q = False
            else:
                cur.append(c)
        elif c == '"':
            q = True
        elif c == ",":
            out.append("".join(cur))
            cur = []
        else:
            cur.append(c)
        i += 1
    out.append("".join(cur))
    return out
""",
    """
from solution import parse_csv_line
assert parse_csv_line("a,b,c") == ["a", "b", "c"]
assert parse_csv_line('"a,b",c') == ["a,b", "c"]
assert parse_csv_line('"say ""hi"" there",x') == ['say "hi" there', "x"]
assert parse_csv_line("") == [""]
assert parse_csv_line(",") == ["", ""]
assert parse_csv_line('"",a') == ["", "a"]
assert parse_csv_line('a,"b ""c"" d"') == ["a", 'b "c" d']
""",
)

task(
    "edit_distance", "py",
    "Write `edit_distance(a, b)` returning the Levenshtein distance (insert, delete, substitute, each cost 1).",
    """
def edit_distance(a, b):
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i]
        for j, y in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x != y)))
        prev = cur
    return prev[-1]
""",
    """
from solution import edit_distance
assert edit_distance("kitten", "sitting") == 3
assert edit_distance("", "abc") == 3
assert edit_distance("abc", "") == 3
assert edit_distance("same", "same") == 0
assert edit_distance("intention", "execution") == 5
assert edit_distance("a", "b") == 1
assert edit_distance("ab", "ba") == 2
""",
)

task(
    "spiral", "py",
    "Write `spiral(m)` returning the elements of a non-empty rectangular matrix (list of lists) in clockwise "
    "spiral order starting at the top-left.",
    """
def spiral(m):
    out = []
    m = [list(r) for r in m]
    while m:
        out += m.pop(0)
        m = [list(r) for r in zip(*m)][::-1]
    return out
""",
    """
from solution import spiral
assert spiral([[1, 2, 3], [4, 5, 6], [7, 8, 9]]) == [1, 2, 3, 6, 9, 8, 7, 4, 5]
assert spiral([[1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 12]]) == [1, 2, 3, 4, 8, 12, 11, 10, 9, 5, 6, 7]
assert spiral([[1]]) == [1]
assert spiral([[1], [2], [3]]) == [1, 2, 3]
assert spiral([[1, 2, 3]]) == [1, 2, 3]
assert spiral([[1, 2], [3, 4], [5, 6]]) == [1, 2, 4, 6, 5, 3]
""",
)

task(
    "ipv4", "py",
    "Write `is_ipv4(s)` returning True only for a dotted-quad IPv4 address: exactly four decimal fields, each "
    "0 to 255, ASCII digits only, no leading zeros (except the single digit `0`), no spaces, no signs.",
    """
def is_ipv4(s):
    p = s.split(".")
    return len(p) == 4 and all(
        x.isascii() and x.isdigit() and (x == "0" or not x.startswith("0")) and int(x) <= 255 for x in p
    )
""",
    """
from solution import is_ipv4
assert is_ipv4("192.168.0.1")
assert is_ipv4("0.0.0.0")
assert is_ipv4("255.255.255.255")
for bad in ["256.1.1.1", "1.1.1", "1.1.1.1.1", "01.1.1.1", "1.1.1.-1", "1.1.1.+1", " 1.1.1.1", "a.b.c.d",
            "1..1.1", "", "1.1.1.1 ", "\\u0661.1.1.1", "1.1.1.00"]:
    assert not is_ipv4(bad), bad
""",
)

task(
    "chunk", "py",
    "Write `chunk(iterable, n)`, a generator yielding lists of up to `n` consecutive items from any iterable "
    "(including a one-shot iterator). The last list may be shorter. Raise `ValueError` if `n < 1`. "
    "Do not read more of the iterable than needed for the chunk being yielded.",
    """
def chunk(iterable, n):
    if n < 1:
        raise ValueError(n)
    it = iter(iterable)
    while True:
        c = []
        for _ in range(n):
            try:
                c.append(next(it))
            except StopIteration:
                break
        if not c:
            return
        yield c
        if len(c) < n:
            return
""",
    """
from solution import chunk
assert list(chunk([1, 2, 3, 4, 5], 2)) == [[1, 2], [3, 4], [5]]
assert list(chunk(iter("abcd"), 2)) == [["a", "b"], ["c", "d"]]
assert list(chunk([], 3)) == []
assert list(chunk(range(3), 10)) == [[0, 1, 2]]
try:
    list(chunk([1], 0))
except ValueError:
    pass
else:
    raise AssertionError("n=0")
src = iter(range(100))
g = chunk(src, 3)
assert next(g) == [0, 1, 2]
assert next(src) == 3
""",
)

# ---------- Regex ----------

task(
    "regex_date", "py",
    "Write a module-level compiled regex `PATTERN` (use `re.compile`) such that `PATTERN.fullmatch(s)` succeeds "
    "exactly for ISO dates `YYYY-MM-DD`: four digits, month 01-12, day 01-31 (no per-month day checks, no leap years). "
    "ASCII digits only.",
    """
import re
PATTERN = re.compile(r"[0-9]{4}-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01])")
""",
    """
from solution import PATTERN
for ok in ["2024-01-01", "1999-12-31", "0000-10-15", "2024-02-31"]:
    assert PATTERN.fullmatch(ok), ok
for bad in ["2024-13-01", "2024-00-10", "2024-01-00", "2024-01-32", "24-01-01", "2024-1-1", "2024-01-011",
            " 2024-01-01", "2024/01/01", "2024-01-01\\n", "\\u06f2024-01-01", ""]:
    assert not PATTERN.fullmatch(bad), bad
""",
)

task(
    "regex_semver", "py",
    "Write `find_versions(text)` returning every semantic version `MAJOR.MINOR.PATCH` found in `text` as a list of "
    "strings, left to right. Each part is a non-negative integer without leading zeros (`0` is fine). A match must "
    "not be part of a longer dotted number (so `1.2.3.4` and `v1.2` give nothing, but `v1.2.3` gives `1.2.3`). "
    "Ignore pre-release and build suffixes: `1.2.3-rc1` gives `1.2.3`.",
    """
import re

def find_versions(text):
    n = r"(?:0|[1-9][0-9]*)"
    return re.findall(rf"(?<![0-9.]){n}\\.{n}\\.{n}(?![0-9]|\\.[0-9])", text)
""",
    """
from solution import find_versions
assert find_versions("use 1.2.3 or v10.0.45, not 1.2") == ["1.2.3", "10.0.45"]
assert find_versions("1.2.3.4") == []
assert find_versions("1.2.3-rc1 and 0.0.0") == ["1.2.3", "0.0.0"]
assert find_versions("01.2.3") == []
assert find_versions("") == []
assert find_versions("(2.0.0).") == ["2.0.0"]
assert find_versions("a1.2.3") == ["1.2.3"]
assert find_versions("1.2.3.") == ["1.2.3"]
""",
)

# ---------- Realistic: bug fix and refactor ----------

task(
    "fix_paginate", "py",
    """Fix this module. Return the whole corrected file. It must keep the same function names.

```python
def paginate(items, page, per_page=10, seen=[]):
    \"\"\"Return the 1-based `page` of `items`; also record the returned items in `seen` and return (rows, seen).\"\"\"
    start = page * per_page
    rows = items[start:start + per_page]
    seen.extend(rows)
    return rows, seen
```

Intended behaviour: `page` is 1-based; an out-of-range page gives an empty list; `page < 1` raises `ValueError`;
each call without an explicit `seen` starts from a fresh empty list.""",
    """
def paginate(items, page, per_page=10, seen=None):
    if page < 1:
        raise ValueError(page)
    if seen is None:
        seen = []
    start = (page - 1) * per_page
    rows = items[start:start + per_page]
    seen.extend(rows)
    return rows, seen
""",
    """
from solution import paginate
data = list(range(25))
assert paginate(data, 1)[0] == list(range(10))
assert paginate(data, 3)[0] == [20, 21, 22, 23, 24]
assert paginate(data, 4)[0] == []
r, s = paginate(data, 1, per_page=2)
r2, s2 = paginate(data, 2, per_page=2)
assert s == [0, 1] and s2 == [2, 3]
mine = [99]
_, s3 = paginate(data, 1, per_page=1, seen=mine)
assert s3 is mine and mine == [99, 0]
try:
    paginate(data, 0)
except ValueError:
    pass
else:
    raise AssertionError("page 0")
""",
)

task(
    "refactor_price", "py",
    """Refactor this function to remove the duplicated branches (use a lookup table), and fix the rounding so that
halves round up (e.g. 0.125 -> 0.13), not to even. Behaviour otherwise unchanged. Return the whole file.

```python
def final_price(price, tier):
    if tier == "gold":
        p = price - price * 0.20
        if p < 5:
            p = 5
        return round(p, 2)
    elif tier == "silver":
        p = price - price * 0.10
        if p < 5:
            p = 5
        return round(p, 2)
    elif tier == "bronze":
        p = price - price * 0.05
        if p < 5:
            p = 5
        return round(p, 2)
    elif tier == "none":
        p = price
        if p < 5:
            p = 5
        return round(p, 2)
    else:
        raise ValueError("unknown tier: " + tier)
```

`price` is a non-negative number; treat it as the exact decimal it prints as (e.g. via `str`). Keep the message of the ValueError.""",
    """
from decimal import Decimal, ROUND_HALF_UP

DISCOUNT = {"gold": Decimal("0.20"), "silver": Decimal("0.10"), "bronze": Decimal("0.05"), "none": Decimal("0")}

def final_price(price, tier):
    if tier not in DISCOUNT:
        raise ValueError("unknown tier: " + tier)
    p = Decimal(str(price)) * (1 - DISCOUNT[tier])
    p = max(p, Decimal(5))
    return float(p.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP))
""",
    """
from solution import final_price
assert final_price(100, "gold") == 80.0
assert final_price(100, "silver") == 90.0
assert final_price(100, "bronze") == 95.0
assert final_price(100, "none") == 100.0
assert final_price(2, "none") == 5.0
assert final_price(6, "gold") == 5.0
assert final_price(0.125 + 5, "none") == 5.13
assert final_price(5.125, "none") == 5.13
assert final_price(10.005, "none") == 10.01
assert final_price(12.5, "bronze") == 11.88
try:
    final_price(10, "platinum")
except ValueError as e:
    assert str(e) == "unknown tier: platinum"
else:
    raise AssertionError
""",
)

# ---------- Bash ----------

task(
    "bash_wc_files", "bash",
    """This bash script is meant to print `<name>: <line count>` for every `*.txt` file in the current directory, one
per line, sorted by name. It breaks on file names with spaces and prints nothing useful when there are no matches.
Fix it. Output must be exactly `<name>: <n>` (the count is just the number, no padding). With no `.txt` files print nothing
and exit 0.

```bash
for f in $(ls *.txt); do
  wc -l $f
done
```""",
    """
for f in *.txt; do
  [ -e "$f" ] || continue
  printf '%s: %s\\n' "$f" "$(wc -l < "$f" | tr -d ' ')"
done
""",
    """
import os, subprocess, tempfile
def run(files):
    with tempfile.TemporaryDirectory() as d:
        for n, c in files.items():
            open(os.path.join(d, n), "w").write(c)
        p = subprocess.run(["bash", os.path.abspath("solution.sh")], cwd=d, capture_output=True, text=True, timeout=10)
        assert p.returncode == 0, p.stderr
        return p.stdout
assert run({"a.txt": "1\\n2\\n", "b c.txt": "x\\n", "skip.md": "q\\n"}) == "a.txt: 2\\nb c.txt: 1\\n"
assert run({}) == ""
assert run({"z.txt": "", "-n.txt": "a\\nb\\nc\\n"}) == "-n.txt: 3\\nz.txt: 0\\n"
""",
)

task(
    "bash_top3", "bash",
    "Write a bash script that reads text on stdin and prints the 3 most frequent words as `<count> <word>` lines, "
    "most frequent first, ties broken alphabetically. A word is a run of letters `a-z`; case-insensitive, output "
    "lowercase. Print fewer lines if there are fewer than 3 distinct words. Use standard tools only.",
    """
tr 'A-Z' 'a-z' | tr -cs 'a-z' '\\n' | grep -v '^$' | sort | uniq -c | sort -k1,1nr -k2,2 | head -3 | awk '{print $1" "$2}'
""",
    """
import subprocess, os
def run(s):
    p = subprocess.run(["bash", os.path.abspath("solution.sh")], input=s, capture_output=True, text=True, timeout=10)
    return p.stdout
assert run("the cat The dog the end\\n") == "3 the\\n1 cat\\n1 dog\\n"
assert run("b a b a c\\n") == "2 a\\n2 b\\n1 c\\n"
assert run("") == ""
assert run("Hello, hello; WORLD!\\n") == "2 hello\\n1 world\\n"
assert run("x1y x1y\\n") == "2 x\\n2 y\\n"
""",
)

# ---------- SQL ----------

_SQL_SETUP = """
import sqlite3, os
def q(setup):
    db = sqlite3.connect(":memory:")
    db.executescript(setup)
    sql = open("solution.sql").read()
    return db.execute(sql).fetchall()
"""

task(
    "sql_big_spenders", "sql",
    """SQLite. Tables: `customers(id INTEGER PRIMARY KEY, name TEXT)` and
`orders(id INTEGER PRIMARY KEY, customer_id INTEGER, amount REAL, placed_on TEXT)` where `placed_on` is `YYYY-MM-DD`.
Write one SELECT returning `name, total` for customers whose orders placed in 2024 sum to more than 100, with
`total` that sum, ordered by `total` descending then `name`. Customers with no 2024 orders are excluded.
Reply with the SQL only (a single statement).""",
    """
SELECT c.name, SUM(o.amount) AS total
FROM customers c JOIN orders o ON o.customer_id = c.id
WHERE o.placed_on >= '2024-01-01' AND o.placed_on < '2025-01-01'
GROUP BY c.id, c.name
HAVING SUM(o.amount) > 100
ORDER BY total DESC, c.name;
""",
    _SQL_SETUP + """
base = '''
CREATE TABLE customers(id INTEGER PRIMARY KEY, name TEXT);
CREATE TABLE orders(id INTEGER PRIMARY KEY, customer_id INTEGER, amount REAL, placed_on TEXT);
INSERT INTO customers VALUES (1,'Ann'),(2,'Bob'),(3,'Cy'),(4,'Di'),(5,'Ann');
INSERT INTO orders VALUES
 (1,1,60,'2024-03-01'),(2,1,50,'2024-12-31'),(3,1,500,'2023-12-31'),
 (4,2,100,'2024-06-01'),
 (5,3,70,'2024-01-01'),(6,3,70,'2025-01-01'),(7,3,40,'2024-05-05'),
 (8,4,300,'2024-02-02'),
 (9,5,150,'2024-07-07');
'''
assert q(base) == [("Di", 300.0), ("Ann", 150.0), ("Ann", 110.0), ("Cy", 110.0)], q(base)
""",
)

task(
    "sql_second_salary", "sql",
    """SQLite 3.30+. Table `emp(id INTEGER PRIMARY KEY, dept TEXT, salary INTEGER)`.
Write one SELECT returning `dept, salary` giving the second-highest DISTINCT salary in each department (ties for
the top salary do not count as the second). Departments with fewer than two distinct salaries are omitted.
Order by `dept`. Reply with the SQL only (a single statement).""",
    """
SELECT dept, salary FROM (
  SELECT dept, salary, DENSE_RANK() OVER (PARTITION BY dept ORDER BY salary DESC) AS r FROM emp
) WHERE r = 2 GROUP BY dept, salary ORDER BY dept;
""",
    _SQL_SETUP + """
base = '''
CREATE TABLE emp(id INTEGER PRIMARY KEY, dept TEXT, salary INTEGER);
INSERT INTO emp VALUES (1,'eng',100),(2,'eng',100),(3,'eng',90),(4,'eng',80),
 (5,'ops',70),(6,'ops',70),
 (7,'hr',50),(8,'hr',40),
 (9,'qa',10);
'''
assert q(base) == [("eng", 90), ("hr", 40)], q(base)
""",
)

# ---------- Nix ----------

_NIX_RUN = """
import json, subprocess
def ev(expr):
    p = subprocess.run(["nix-instantiate", "--eval", "--strict", "--json", "--read-write-mode", "-E", expr],
                       capture_output=True, text=True, timeout=30)
    assert p.returncode == 0, p.stderr
    return json.loads(p.stdout)
"""

task(
    "nix_name_lengths", "nix",
    """Write a Nix expression for a file `solution.nix` that is a function taking an attribute set `{ names }`
(a list of strings) and returning an attribute set mapping each name to its string length. Use only `builtins`
(no `lib`, no `<nixpkgs>`). Duplicate names collapse to one attribute. Reply with the Nix file only.""",
    """
{ names }: builtins.listToAttrs (map (n: { name = n; value = builtins.stringLength n; }) names)
""",
    _NIX_RUN + """
f = "(import ./solution.nix)"
assert ev(f + ' { names = [ "ab" "c" "ab" "" ]; }') == {"ab": 2, "c": 1, "": 0}
assert ev(f + " { names = []; }") == {}
""",
)

task(
    "nix_edit_service", "nix",
    """Here is a Nix expression:

```nix
{ port ? 8080 }: {
  name = "web";
  listen = "0.0.0.0:${toString port}";
  env = { LOG = "info"; };
  args = [ "--serve" ];
}
```

Edit it so that: it also takes an optional `debug ? false` argument; when `debug` is true, `env.LOG` is `"debug"` and
`args` gets `"--verbose"` appended; when false the output is as before. Use only `builtins` (no `lib`). Reply with
the complete Nix file only.""",
    """
{ port ? 8080, debug ? false }: {
  name = "web";
  listen = "0.0.0.0:${toString port}";
  env = { LOG = if debug then "debug" else "info"; };
  args = [ "--serve" ] ++ (if debug then [ "--verbose" ] else [ ]);
}
""",
    _NIX_RUN + """
f = "(import ./solution.nix)"
base = {"name": "web", "listen": "0.0.0.0:8080", "env": {"LOG": "info"}, "args": ["--serve"]}
assert ev(f + " { }") == base
assert ev(f + " { port = 9; }")["listen"] == "0.0.0.0:9"
d = ev(f + " { debug = true; port = 1; }")
assert d == {"name": "web", "listen": "0.0.0.0:1", "env": {"LOG": "debug"}, "args": ["--serve", "--verbose"]}
""",
)
