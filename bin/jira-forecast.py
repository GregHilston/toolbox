#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Forecast when a Jira filter's remaining story points get done.

Sums story points of open tickets assigned to me or unassigned, then walks
forward one working day at a time at `velocity / sprint-days × focus` points a
day, scaled by that day's capacity factor, skipping weekends, until the sum is
covered. Velocity is total throughput; focus is the share landing on this
scope. Method: ~/Git/notes/jira.md.

Not counted, but listed: other people's tickets, epics (their stories count),
and sub-tasks (their parent counts).

Calendar files: one entry per line, `YYYY-MM-DD` or `YYYY-MM-DD..YYYY-MM-DD`
(inclusive), then an optional label. `#` starts a comment. `--off FILE` makes
those days worth 0; `--adjust 0.75 FILE` makes them worth 75% of a normal day
(on call, half days). Both repeat. A date in several files multiplies factors.

Each finish date maps to the Firefox release it can ride: the first version
whose --firefox-cutoff milestone (default qa_feature_done, feature complete in
Nightly; the Release Train Processes page says to target Nightly's soft code
freeze) is on or after it. Dates come from whattrainisitnow.com, no auth.

--save DIR writes a JSON snapshot of the run. --diff OLD NEW compares two
snapshots offline: tickets, points, status, assignee, calendar, parameters and
finish dates. --diff DIR compares the two newest snapshots in DIR.

`@FILE` reads arguments from FILE, one per line (values with spaces need no
quotes); blank lines and `#` lines are skipped. Keep one args file per project
and add flags after it to override, e.g. `jira-forecast.py @q4.args --velocity 15`.

Read-only, auth from jira_client.py, token needs read:jira-work. For a Jira
Plans plan, use its source filter: the Plans API needs Administer Jira.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys
import urllib.request
from collections.abc import Callable
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from jira_client import JiraError, missing_secrets, request  # noqa: E402

POINTS_FIELD = "customfield_10037"  # MNTOR Story Points
SEARCH_PATH = "/rest/api/3/search/jql"
DEFAULT_FOCUS = "1.0,0.8,0.65"
QUOTE_FOCUS = 0.8  # PXI ceiling, the row to quote
ORDER_BY_RE = re.compile(r"\border\s+by\b", re.IGNORECASE)
SNAPSHOT_VERSION = 1
TRAIN_API = "https://whattrainisitnow.com/api"
DEFAULT_CUTOFF = "qa_feature_done"

Calendar = dict[dt.date, tuple[float, str]]  # day → (capacity factor, label)


def parse_date(text: str) -> dt.date:
    """Parse YYYY-MM-DD."""
    return dt.date.fromisoformat(text)


def parse_calendar(lines: list[str], factor: float, source: str = "<cal>") -> Calendar:
    """Map each listed day to (factor, label).

    Raises ValueError naming the file and line on a bad entry.
    """
    days: Calendar = {}
    for n, raw in enumerate(lines, 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        spec, *rest = line.split(None, 1)
        try:
            first, _, last = spec.partition("..")
            start = parse_date(first)
            end = parse_date(last) if last else start
        except ValueError as e:
            raise ValueError(f"{source}:{n}: bad date {spec!r} ({e})") from None
        if end < start:
            raise ValueError(f"{source}:{n}: range ends before it starts")
        label = rest[0].strip() if rest else spec
        for i in range((end - start).days + 1):
            days[start + dt.timedelta(i)] = (factor, label)
    return days


def merge(into: Calendar, more: Calendar) -> Calendar:
    """Combine calendars; overlapping days multiply factors."""
    for day, (factor, label) in more.items():
        if day in into:
            old_factor, old_label = into[day]
            into[day] = (old_factor * factor, f"{old_label} + {label}")
        else:
            into[day] = (factor, label)
    return into


def capacity(day: dt.date, cal: Calendar) -> float:
    """Share of a normal day available; 0 on weekends."""
    if day.weekday() >= 5:
        return 0.0
    return cal.get(day, (1.0, ""))[0]


def finish_date(start: dt.date, points: float, per_day: float, cal: Calendar) -> dt.date:
    """First day the points are covered.

    Raises ValueError if per_day is not positive.
    """
    if per_day <= 0:
        raise ValueError("points per day must be positive")
    day, done = start, 0.0
    while True:
        done += per_day * capacity(day, cal)
        if done >= points - 1e-9 and capacity(day, cal) > 0:
            return day
        day += dt.timedelta(1)
        if (day - start).days > 3650:
            raise ValueError("no finish within 10 years; check the calendar files")


def days_lost(start: dt.date, end: dt.date, cal: Calendar) -> float:
    """Working days of capacity lost between start and end."""
    return sum(1 - f for d, (f, _) in cal.items() if start <= d <= end and d.weekday() < 5)


def sprint_end(day: dt.date, anchor: dt.date, length: int = 14) -> dt.date:
    """Last day of the sprint containing day.

    Sprints run [anchor + k×length, anchor + (k+1)×length), so a Wed to Wed
    sprint ends on the Tuesday before the next one starts.
    """
    k = (day - anchor).days // length
    return anchor + dt.timedelta((k + 1) * length - 1)


def ranges(items: list[tuple[dt.date, object]]) -> list[tuple[dt.date, dt.date, object]]:
    """Group consecutive days with equal values into ranges."""
    out: list[tuple[dt.date, dt.date, object]] = []
    for day, value in sorted(items, key=lambda x: x[0]):
        if out and out[-1][2] == value and out[-1][1] + dt.timedelta(1) == day:
            out[-1] = (out[-1][0], day, value)
        else:
            out.append((day, day, value))
    return out


def fmt_range(first: dt.date, last: dt.date) -> str:
    """`2026-12-24` or `2026-12-24..2027-01-01`."""
    return f"{first}" if first == last else f"{first}..{last}"


def fmt_value(value: object) -> str:
    """`5` for 5.0, `?` for None, else str."""
    if value is None:
        return "?"
    return f"{value:g}" if isinstance(value, float) else str(value)


def fmt_factor(factor: float) -> str:
    """`off` for 0, else `x0.75`."""
    return "off" if factor == 0 else f"x{factor:g}"


def source_jql(filter_ref: str | None, jql: str | None) -> str:
    """JQL for a filter ID, filter name, or raw JQL.

    Raises ValueError on raw JQL with ORDER BY, which can't be wrapped.
    """
    if filter_ref is not None:
        if filter_ref.isdigit():
            return f"filter = {filter_ref}"
        escaped = filter_ref.replace("\\", "\\\\").replace('"', '\\"')
        return f'filter = "{escaped}"'
    if ORDER_BY_RE.search(jql or ""):
        raise ValueError("--jql must not contain ORDER BY")
    return jql or ""


def scope_jql(source: str) -> str:
    """Restrict a source to open tickets, in rank order."""
    return f"({source}) AND statusCategory != Done ORDER BY Rank ASC"


def search(jql: str, fields: list[str]) -> list[dict]:
    """All matching issues, following nextPageToken."""
    issues, token = [], None
    while True:
        body = {"jql": jql, "maxResults": 100, "fields": fields}
        if token:
            body["nextPageToken"] = token
        _, data = request("POST", SEARCH_PATH, body)
        issues += data.get("issues", [])
        token = data.get("nextPageToken")
        if not token:
            return issues


def my_keys(source: str) -> set[str]:
    """Keys of open tickets in source assigned to me.

    JQL's currentUser() needs only read:jira-work, unlike /myself.
    """
    jql = f"({source}) AND statusCategory != Done AND assignee = currentUser()"
    return {i["key"] for i in search(jql, ["summary"])}


def to_row(issue: dict, points_field: str) -> dict:
    """Flatten one search result."""
    f = issue["fields"]
    itype = f.get("issuetype") or {}
    assignee = f.get("assignee") or {}
    return {
        "key": issue["key"],
        "points": f.get(points_field),
        "status": f["status"]["name"],
        "category": f["status"].get("statusCategory", {}).get("key", ""),
        "account": assignee.get("accountId"),
        "assignee": assignee.get("displayName", "unassigned"),
        "level": itype.get("hierarchyLevel", -1 if itype.get("subtask") else 0),
        "parent": (f.get("parent") or {}).get("key"),
        "summary": f.get("summary", ""),
    }


def classify(rows: list[dict], mine: set[str] | None) -> dict[str, list[dict]]:
    """Split rows into counted, others, epics and subtasks.

    mine holds my ticket keys; None counts every assignee.
    """
    groups: dict[str, list[dict]] = {"counted": [], "others": [], "epics": [], "subtasks": []}
    for r in rows:
        if r["level"] >= 1:
            groups["epics"].append(r)
        elif r["level"] < 0:
            groups["subtasks"].append(r)
        elif mine is None or r["key"] in mine or r["account"] is None:
            groups["counted"].append(r)
        else:
            groups["others"].append(r)
    return groups


def points(rows: list[dict]) -> float:
    """Sum of points, unsized as 0."""
    return sum(r["points"] or 0 for r in rows)


def warnings(groups: dict[str, list[dict]]) -> list[str]:
    """Lines for scope that is excluded or suspect."""
    out = []
    counted = groups["counted"]
    unsized = [r["key"] for r in counted if r["points"] is None]
    if unsized:
        out.append(f"WARNING unsized, counted as 0: {', '.join(unsized)}")
    if others := groups["others"]:
        out.append(f"not counted, other assignees ({points(others):g} pts): "
                   + ", ".join(f"{r['key']} {r['assignee']}" for r in others))
    parents = {r["parent"] for r in counted + groups["others"]}
    for epic in groups["epics"]:
        if epic["key"] not in parents:
            out.append(f"WARNING epic {epic['key']} has no open children in scope; "
                       f"add `parent = {epic['key']}` to the filter if it should count")
    sized_subs = [r for r in groups["subtasks"] if r["points"]]
    if sized_subs:
        out.append("not counted, sub-task points (parent counts): "
                   + ", ".join(f"{r['key']} {r['points']:g} (of {r['parent']})" for r in sized_subs))
    return out


def forecast(total: float, params: dict, cal: Calendar) -> list[dict]:
    """One finish row per focus factor."""
    start = parse_date(params["start"])
    anchor = parse_date(params["sprint_anchor"]) if params["sprint_anchor"] else None
    rate = params["velocity"] / params["sprint_days"]
    rows = []
    for focus in params["focus"]:
        end = finish_date(start, total, rate * focus, cal)
        rows.append({
            "focus": focus,
            "pts_per_sprint": params["velocity"] * focus,
            "finish": str(end),
            "no_days_off": str(finish_date(start, total, rate * focus, {})),
            "days_lost": days_lost(start, end, cal),
            "sprint_end": str(sprint_end(end, anchor)) if anchor else None,
        })
    return rows


def fetch_json(url: str) -> dict:
    """GET public JSON.

    Raises OSError on network failure, ValueError on bad JSON.
    """
    req = urllib.request.Request(url, headers={"User-Agent": "jira-forecast"})
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read())


def firefox_for(day: dt.date, cutoff: str, get: Callable[[str], dict] | None = None,
                cache: dict | None = None) -> dict:
    """First Firefox release whose cutoff is on or after day.

    Raises ValueError if no scheduled release is late enough.
    """
    get = get or fetch_json
    cache = {} if cache is None else cache
    if "calendar" not in cache:
        cache["calendar"] = get(f"{TRAIN_API}/firefox/calendar/future/")
    trains = sorted(cache["calendar"].values(), key=lambda t: t["version"])
    for train in trains:
        merge_day = parse_date(train["beta_start"][:10])
        if merge_day < day:
            continue  # cutoffs fall on or before merge day
        version = train["version"]
        if version not in cache:
            cache[version] = get(f"{TRAIN_API}/release/schedule/?version={version}")
        when = cache[version].get(cutoff) or train["beta_start"]
        if parse_date(when[:10]) >= day:
            return {"version": version, "cutoff": cutoff, "cutoff_date": when[:10],
                    "release": train["release_date"][:10]}
    raise ValueError(f"no scheduled Firefox release has a {cutoff} after {day}")


def spare_days(after: dt.date, until: dt.date, cal: Calendar) -> int:
    """Working days in (after, until]."""
    return sum(1 for i in range(1, (until - after).days + 1)
               if capacity(after + dt.timedelta(i), cal) > 0)


def add_firefox(rows: list[dict], cutoff: str, get: Callable[[str], dict] | None = None,
                cal: Calendar | None = None) -> str | None:
    """Set each row's firefox field; return a warning on failure."""
    cache: dict = {}
    try:
        for row in rows:
            finish = parse_date(row["finish"])
            ff = firefox_for(finish, cutoff, get, cache)
            ff["spare_days"] = spare_days(finish, parse_date(ff["cutoff_date"]), cal or {})
            row["firefox"] = ff
    except (OSError, ValueError, KeyError) as e:
        for row in rows:
            row["firefox"] = None
        return f"WARNING Firefox lookup failed: {e}"
    return None


def fmt_firefox(ff: dict | None) -> str:
    """`166, release Tue 2027-02-23`."""
    return f"{ff['version']}, release {fmt_day(ff['release'])}" if ff else "-"


def snapshot(groups: dict[str, list[dict]], params: dict, cal: Calendar, jql: str) -> dict:
    """The whole run as plain JSON data."""
    total = points(groups["counted"])
    tickets = [{"group": g, **{k: r[k] for k in ("key", "points", "status", "category", "assignee", "summary")}}
               for g, rows in groups.items() for r in rows]
    return {
        "version": SNAPSHOT_VERSION,
        "run": dt.datetime.now().isoformat(timespec="minutes"),
        "jql": jql,
        "params": params,
        "total": total,
        "tickets": tickets,
        "calendar": [{"date": str(d), "factor": f, "label": label}
                     for d, (f, label) in sorted(cal.items())],
        "forecast": forecast(total, params, cal) if total > 0 else [],
    }


def fmt_day(text: str) -> str:
    """`Tue 2027-02-02` from an ISO date."""
    return f"{parse_date(text):%a %Y-%m-%d}"


def clip(text: str, width: int) -> str:
    """Strip, then cut to width with an ellipsis."""
    text = text.strip()
    return text if len(text) <= width else text[:width - 1] + "…"


def render(snap: dict) -> str:
    """Human report for a snapshot: answer first, details after."""
    params = snap["params"]
    counted = [t for t in snap["tickets"] if t["group"] == "counted"]
    rows = snap["forecast"]
    out = headline(rows) if rows else ["nothing remaining"]

    in_progress = sum(t["points"] or 0 for t in counted if t["category"] == "indeterminate")
    out += [f"\n{len(counted)} tickets, {snap['total']:g} pts remaining "
            f"({in_progress:g} pts in progress, counted in full)",
            f"{'key':<12} {'pts':>3}  {'status':<12} {'assignee':<14} summary"]
    for t in counted:
        pts = "?" if t["points"] is None else f"{t['points']:g}"
        out.append(f"{t['key']:<12} {pts:>3}  {t['status'][:12]:<12} "
                   f"{t['assignee'][:14]:<14} {clip(t['summary'], 60)}")
    out += snap.get("warnings", [])
    if not rows:
        return "\n".join(out)

    window_end = max(r["finish"] for r in rows)
    in_window = [(parse_date(c["date"]), (c["factor"], c["label"])) for c in snap["calendar"]
                 if params["start"] <= c["date"] <= window_end]
    if in_window:
        out.append("\ncalendar in window:")
        out += [f"  {fmt_range(a, b):<22}  {fmt_factor(v[0]):<5}  {v[1]}" for a, b, v in ranges(in_window)
                if any((a + dt.timedelta(i)).weekday() < 5 for i in range((b - a).days + 1))]

    out.append(f"\nvelocity {params['velocity']:g} pts / {params['sprint_days']} working days, "
               f"from {fmt_day(params['start'])}")
    has_ff = any(r.get("firefox") for r in rows)
    head = f"  {'focus':>5} {'pts/sprint':>10}  {'done by':<15} {'days off':>8}"
    head += f"  {'sprint ends':<14}" if params["sprint_anchor"] else ""
    head += f"  {'firefox':<7} {'cutoff':<14} {'spare':>5}  release" if has_ff else ""
    out.append(head)
    for row in rows:
        mark = "*" if row["focus"] == QUOTE_FOCUS else " "
        line = (f"{mark} {row['focus']:>5.2f} {row['pts_per_sprint']:>10.1f}  "
                f"{fmt_day(row['finish'])} {row['days_lost']:>8g}")
        if row["sprint_end"]:
            line += f"  {fmt_day(row['sprint_end'])}"
        if ff := row.get("firefox"):
            line += (f"  {ff['version']:<7} {fmt_day(ff['cutoff_date'])} "
                     f"{fmt_value(ff.get('spare_days')):>5}  {fmt_day(ff['release'])}")
        out.append(line)
    out.append(f"\nrun {snap['run']}  jql: {snap['jql']}")
    return "\n".join(out)


def headline(rows: list[dict]) -> list[str]:
    """The answer: quoted date, then cautious date."""
    quote = next((r for r in rows if r["focus"] == QUOTE_FOCUS), rows[len(rows) // 2])
    cautious = min(rows, key=lambda r: r["focus"])

    def phrase(label: str, row: dict) -> str:
        text = f"{label:<9} {fmt_day(row['finish'])} at {row['focus']:.2f} focus"
        if ff := row.get("firefox"):
            spare = ff.get("spare_days")
            margin = "" if spare is None else f", {spare} days spare"
            text += (f", Firefox {ff['version']} ({ff['cutoff']} {ff['cutoff_date']}{margin},"
                     f" release {ff['release']})")
        return text

    out = [phrase("FORECAST", quote)]
    if cautious is not quote:
        out.append(phrase("cautious", cautious))
    return out


def diff(old: dict, new: dict) -> str:
    """Report what changed between two snapshots."""
    out = [f"compare {old['run']} → {new['run']}"]
    for name in ("velocity", "sprint_days", "focus", "start", "sprint_anchor", "everyone",
                 "firefox_cutoff"):
        if old["params"].get(name) != new["params"].get(name):
            out.append(f"param {name}: {old['params'].get(name)} → {new['params'].get(name)}")
    if old["jql"] != new["jql"]:
        out.append(f"jql: {old['jql']}\n   → {new['jql']}")
    out.append(f"points remaining: {old['total']:g} → {new['total']:g} ({new['total'] - old['total']:+g})")

    out.append("\nforecast:")
    was = {r["focus"]: r for r in old["forecast"]}
    now = {r["focus"]: r for r in new["forecast"]}
    for focus in sorted(set(was) | set(now), reverse=True):
        a, b = was.get(focus, {}).get("finish"), now.get(focus, {}).get("finish")
        change = f"{(parse_date(b) - parse_date(a)).days:+d} days" if a and b else ""
        ff_a = (was.get(focus) or {}).get("firefox") or {}
        ff_b = (now.get(focus) or {}).get("firefox") or {}
        if ff_a.get("version") != ff_b.get("version"):
            change += f"  Firefox {ff_a.get('version', '-')} → {ff_b.get('version', '-')}"
        out.append(f"  {focus:>5.2f}  {a or '-':<10} → {b or '-':<10}  {change}")

    out.append("\ntickets:")
    before = {t["key"]: t for t in old["tickets"]}
    after = {t["key"]: t for t in new["tickets"]}
    lines = []
    for key in sorted(set(before) | set(after)):
        a, b = before.get(key), after.get(key)
        if a is None:
            lines.append(f"  + {key} {fmt_value(b['points'])} pts, "
                         f"{b['group']}, {b['summary'][:50]}")
        elif b is None:
            lines.append(f"  - {key} {fmt_value(a['points'])} pts, "
                         f"gone (done or out of scope), {a['summary'][:50]}")
        else:
            changes = [f"{f} {fmt_value(a[f])} → {fmt_value(b[f])}" for f in ("points", "status", "assignee", "group")
                       if a[f] != b[f]]
            if changes:
                lines.append(f"  ~ {key} " + "; ".join(changes))
    out += lines or ["  no changes"]

    out.append("\ncalendar:")
    cal_a = {c["date"]: (c["factor"], c["label"]) for c in old["calendar"]}
    cal_b = {c["date"]: (c["factor"], c["label"]) for c in new["calendar"]}
    changed = []
    for day in set(cal_a) | set(cal_b):
        a, b = cal_a.get(day), cal_b.get(day)
        if a == b:
            continue
        if a is None:
            change = ("+", f"{fmt_factor(b[0])} {b[1]}")
        elif b is None:
            change = ("-", f"{fmt_factor(a[0])} {a[1]}")
        else:
            change = ("~", f"{fmt_factor(a[0])} {a[1]} → {fmt_factor(b[0])} {b[1]}")
        changed.append((parse_date(day), change))
    out += [f"  {sign} {fmt_range(a, b)} {text}"
            for a, b, (sign, text) in ranges(changed)] or ["  no changes"]
    return "\n".join(out)


def parse_focus(text: str) -> list[float]:
    """Parse a comma list of factors in (0, 1]."""
    values = [float(v) for v in text.split(",")]
    if any(not 0 < v <= 1 for v in values):
        raise argparse.ArgumentTypeError("focus factors must be in (0, 1]")
    return values


class ArgsFileParser(argparse.ArgumentParser):
    """Reads `@FILE` args, skipping blanks and comments."""

    def convert_arg_line_to_args(self, arg_line: str) -> list[str]:
        line = arg_line.strip()
        return [] if not line or line.startswith("#") else [line]


def parse_args(argv: list[str] | None) -> argparse.Namespace:
    """Define and parse the command line."""
    p = ArgsFileParser(description=__doc__, fromfile_prefix_chars="@",
                                formatter_class=argparse.RawDescriptionHelpFormatter,
                                epilog="Example: jira-forecast.py --filter 'Q4 2026 6-week plan' "
                                       "--off holidays.txt --off leave.txt --adjust 0.75 oncall.txt "
                                       "--sprint-anchor 2026-11-18 --save ~/forecasts")
    src = p.add_mutually_exclusive_group(required=True)
    src.add_argument("--filter", help="saved filter ID or name")
    src.add_argument("--jql", help="raw JQL, without ORDER BY")
    src.add_argument("--diff", nargs="+", type=Path, metavar="OLD NEW | DIR",
                     help="compare two --save snapshots, or DIR's newest two; no Jira call")
    p.add_argument("--everyone", action="store_true", help="count every assignee's tickets")
    p.add_argument("--velocity", type=float, default=20,
                   help="total points per sprint (default 20)")
    p.add_argument("--sprint-days", type=int, default=10, help="working days per sprint (default 10)")
    p.add_argument("--focus", type=parse_focus, default=parse_focus(DEFAULT_FOCUS),
                   help=f"share of velocity on this scope, comma list (default {DEFAULT_FOCUS})")
    p.add_argument("--off", action="append", default=[], type=Path, metavar="FILE",
                   help="calendar file of days off, repeatable")
    p.add_argument("--adjust", action="append", default=[], nargs=2, metavar=("FACTOR", "FILE"),
                   help="calendar file of days at FACTOR capacity, e.g. 0.75, repeatable")
    p.add_argument("--start", type=parse_date, default=dt.date.today() + dt.timedelta(1),
                   help="first day to count, YYYY-MM-DD (default tomorrow)")
    p.add_argument("--sprint-anchor", type=parse_date, help="any sprint's start date, to show sprint ends")
    p.add_argument("--points-field", default=POINTS_FIELD, help=f"default {POINTS_FIELD}")
    p.add_argument("--firefox-cutoff", default=DEFAULT_CUTOFF, metavar="MILESTONE",
                   help=f"whattrainisitnow milestone to beat, e.g. merge_day (default {DEFAULT_CUTOFF})")
    p.add_argument("--no-firefox", action="store_true", help="skip the Firefox release lookup")
    p.add_argument("--save", type=Path, metavar="DIR", help="write a JSON snapshot into DIR")
    return p.parse_args(argv)


def load_calendar(off: list[Path], adjust: list[list[str]]) -> Calendar:
    """Merge every --off and --adjust file.

    Raises ValueError on a factor outside [0, 1].
    """
    cal: Calendar = {}
    specs = [(0.0, path) for path in off]
    for factor_text, path in adjust:
        factor = float(factor_text)
        if not 0 <= factor <= 1:
            raise ValueError(f"--adjust factor {factor_text} must be in [0, 1]")
        specs.append((factor, Path(path)))
    for factor, path in specs:
        merge(cal, parse_calendar(path.expanduser().read_text().splitlines(), factor, str(path)))
    return cal


def save(snap: dict, directory: Path) -> Path:
    """Write a snapshot as forecast-<run>.json."""
    directory = directory.expanduser()
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"forecast-{snap['run'].replace(':', '')}.json"
    path.write_text(json.dumps(snap, indent=2) + "\n")
    return path


def load_snapshot(path: Path) -> dict:
    """Read a snapshot, checking its version.

    Raises ValueError on an unknown version.
    """
    snap = json.loads(path.expanduser().read_text())
    if snap.get("version") != SNAPSHOT_VERSION:
        raise ValueError(f"{path}: snapshot version {snap.get('version')}, want {SNAPSHOT_VERSION}")
    return snap


def diff_paths(paths: list[Path]) -> tuple[Path, Path]:
    """Two snapshot files from `OLD NEW` or a directory.

    Raises ValueError on a bad count or fewer than two snapshots.
    """
    paths = [p.expanduser() for p in paths]
    if len(paths) == 2:
        return paths[0], paths[1]
    if len(paths) == 1 and paths[0].is_dir():
        snaps = sorted(paths[0].glob("forecast-*.json"))  # names sort by run time
        if len(snaps) < 2:
            raise ValueError(f"{paths[0]} has {len(snaps)} snapshot(s), need 2")
        return snaps[-2], snaps[-1]
    raise ValueError("--diff takes OLD NEW snapshot files or one directory")


def run(args: argparse.Namespace) -> None:
    """Query Jira, print the report, maybe save it."""
    cal = load_calendar(args.off, args.adjust)
    source = source_jql(args.filter, args.jql)
    jql = scope_jql(source)
    if missing := missing_secrets():
        raise ValueError(f"{', '.join(missing)} missing; set it or its _REF")
    fields = ["summary", "status", "assignee", "issuetype", "parent", args.points_field]
    rows = [to_row(i, args.points_field) for i in search(jql, fields)]
    mine = None if args.everyone else my_keys(source)
    groups = classify(rows, mine)
    params = {"velocity": args.velocity, "sprint_days": args.sprint_days, "focus": args.focus,
              "start": str(args.start), "everyone": args.everyone,
              "firefox_cutoff": None if args.no_firefox else args.firefox_cutoff,
              "sprint_anchor": str(args.sprint_anchor) if args.sprint_anchor else None}
    snap = snapshot(groups, params, cal, jql)
    snap["warnings"] = warnings(groups)
    if snap["forecast"] and not args.no_firefox:
        if problem := add_firefox(snap["forecast"], args.firefox_cutoff, cal=cal):
            snap["warnings"].append(problem)
    print(render(snap), flush=True)
    if args.save:
        print(f"\nsaved {save(snap, args.save)}", file=sys.stderr)


def main(argv: list[str] | None = None) -> int:
    """Entry point; return the process exit code."""
    args = parse_args(argv)
    try:
        if args.diff:
            old, new = diff_paths(args.diff)
            print(f"{old.name} → {new.name}")
            print(diff(load_snapshot(old), load_snapshot(new)))
        else:
            run(args)
    except (JiraError, OSError, ValueError, KeyError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
