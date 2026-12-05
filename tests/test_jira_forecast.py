"""jira-forecast.py parses days off, walks working days, scopes tickets."""

from __future__ import annotations

import datetime as dt
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

from _loader import load

jf = load("jira-forecast.py")
import jira_client as jc  # noqa: E402  on sys.path once jira-forecast.py loads

D = dt.date
ME = "acct-me"
MINE = {"A-1", "A-2", "A-3", "E-1", "S-1"}  # keys assignee = currentUser() would return
ENV = {"JIRA_EMAIL": "me@example.com", "JIRA_API_TOKEN": "t", "TOOLBOX_HOME": tempfile.mkdtemp()}


def _issue(key: str, pts, *, status: str = "To Do", category: str = "new",
           account: str | None = ME, level: int = 0, parent: str | None = None) -> dict:
    """Fake one search result."""
    assignee = {"accountId": account, "displayName": f"name-{account}"} if account else None
    return {"key": key, "fields": {
        "summary": f"s {key}", "status": {"name": status, "statusCategory": {"key": category}},
        "assignee": assignee, "issuetype": {"hierarchyLevel": level},
        "parent": {"key": parent} if parent else None, jf.POINTS_FIELD: pts}}


def _rows(*issues: dict) -> list[dict]:
    return [jf.to_row(i, jf.POINTS_FIELD) for i in issues]


def _response(body: dict) -> mock.MagicMock:
    """Fake a urlopen context manager."""
    resp = mock.MagicMock()
    resp.__enter__.return_value = resp
    resp.status = 200
    resp.read.return_value = json.dumps(body).encode()
    return resp


TRAINS = {  # version: (qa_feature_done, merge_day, release), shaped like whattrainisitnow
    164: ("2026-12-31", "2027-01-07", "2027-01-26"),
    165: ("2027-01-14", "2027-01-21", "2027-02-09"),
    166: ("2027-01-28", "2027-02-04", "2027-02-23"),
}


def fake_trains(url: str) -> dict:
    """Stand-in for fetch_json against whattrainisitnow."""
    if url.endswith("/firefox/calendar/future/"):
        return {f"{v}.0": {"version": v, "beta_start": f"{m} 16:00:00+00:00", "release_date": r}
                for v, (_, m, r) in TRAINS.items()}
    version = int(url.rsplit("=", 1)[1])
    qa, merge, _ = TRAINS[version]
    return {"qa_feature_done": f"{qa} 21:00:00+00:00", "merge_day": f"{merge} 16:00:00+00:00"}


def _off(*lines: str) -> dict:
    return jf.parse_calendar(list(lines), 0.0)


class ParseCalendar(unittest.TestCase):
    def test_single_range_label_comment(self):
        cal = _off("# holidays", "", "2026-11-26 Thanksgiving",
                   "2026-12-24..2026-12-26 break  # tentative")
        self.assertEqual(cal[D(2026, 11, 26)], (0.0, "Thanksgiving"))
        self.assertEqual(cal[D(2026, 12, 25)], (0.0, "break"))
        self.assertEqual(len(cal), 4)

    def test_factor_applied(self):
        self.assertEqual(jf.parse_calendar(["2026-12-01 on call"], 0.75)[D(2026, 12, 1)],
                         (0.75, "on call"))

    def test_tab_separated_label(self):
        self.assertEqual(_off("2026-12-01\tPTO")[D(2026, 12, 1)][1], "PTO")

    def test_unlabelled_uses_spec(self):
        self.assertEqual(_off("2026-12-01")[D(2026, 12, 1)][1], "2026-12-01")

    def test_bad_date_names_line(self):
        with self.assertRaisesRegex(ValueError, r"f.txt:2: bad date"):
            jf.parse_calendar(["2026-12-01", "2026-13-01"], 0.0, "f.txt")

    def test_reversed_range(self):
        with self.assertRaisesRegex(ValueError, "ends before"):
            _off("2026-12-05..2026-12-01")

    def test_merge_multiplies_and_joins_labels(self):
        cal = jf.merge(jf.parse_calendar(["2026-12-01 on call"], 0.75),
                       jf.parse_calendar(["2026-12-01 half day"], 0.5))
        self.assertEqual(cal[D(2026, 12, 1)], (0.375, "on call + half day"))

    def test_load_calendar_rejects_bad_factor(self):
        with self.assertRaisesRegex(ValueError, "must be in"):
            jf.load_calendar([], [["1.5", "/dev/null"]])


class FinishDate(unittest.TestCase):
    def test_skips_weekends(self):
        # Fri 2026-11-20, 4 pts at 2/day: Fri + Mon
        self.assertEqual(jf.finish_date(D(2026, 11, 20), 4, 2, {}), D(2026, 11, 23))

    def test_skips_days_off(self):
        self.assertEqual(jf.finish_date(D(2026, 11, 20), 4, 2, _off("2026-11-23")), D(2026, 11, 24))

    def test_partial_day_rounds_up(self):
        self.assertEqual(jf.finish_date(D(2026, 11, 23), 5, 2, {}), D(2026, 11, 25))

    def test_float_rounding_not_an_extra_day(self):
        # 0.1 × 10 sums to 0.9999…; must still finish on day 10
        self.assertEqual(jf.finish_date(D(2026, 11, 23), 1.0, 0.1, {}), D(2026, 12, 4))

    def test_start_on_weekend(self):
        self.assertEqual(jf.finish_date(D(2026, 11, 21), 2, 2, {}), D(2026, 11, 23))

    def test_adjusted_days_slow_down(self):
        # 4 pts at 2/day, Mon and Tue at 0.5 → 1 + 1 + 2 = done Wed
        cal = jf.parse_calendar(["2026-11-23..2026-11-24 on call"], 0.5)
        self.assertEqual(jf.finish_date(D(2026, 11, 23), 4, 2, cal), D(2026, 11, 25))

    def test_never_finishes_on_a_day_off(self):
        # covered exactly on Mon; Tue off must not be the reported day
        self.assertEqual(jf.finish_date(D(2026, 11, 23), 2, 2, _off("2026-11-24")), D(2026, 11, 23))

    def test_all_off_raises(self):
        cal = _off("2026-01-01..2040-01-01")
        with self.assertRaisesRegex(ValueError, "10 years"):
            jf.finish_date(D(2026, 11, 23), 5, 2, cal)

    def test_zero_rate_raises(self):
        with self.assertRaises(ValueError):
            jf.finish_date(D(2026, 11, 23), 5, 0, {})

    def test_snapshot_matches_hand_calc(self):
        # 2026-11-19 note: 70 pts, 2/day, 0.8, Thanksgiving + Dec 16..Jan 1 → Feb 9
        cal = _off("2026-11-26..2026-11-27", "2026-12-16..2027-01-01")
        self.assertEqual(jf.finish_date(D(2026, 11, 19), 70, 1.6, cal), D(2027, 2, 9))


class Helpers(unittest.TestCase):
    def test_days_lost_counts_partial_weekdays(self):
        cal = jf.merge(_off("2026-11-27..2026-11-30", "2027-03-01"),
                       jf.parse_calendar(["2026-12-01"], 0.75))
        self.assertEqual(jf.days_lost(D(2026, 11, 19), D(2026, 12, 31), cal), 2.25)

    def test_ranges_groups_consecutive_equal(self):
        items = [(D(2026, 12, 2), "b"), (D(2026, 12, 1), "a"), (D(2026, 12, 3), "b"), (D(2026, 12, 5), "b")]
        self.assertEqual(jf.ranges(items), [(D(2026, 12, 1), D(2026, 12, 1), "a"),
                                            (D(2026, 12, 2), D(2026, 12, 3), "b"),
                                            (D(2026, 12, 5), D(2026, 12, 5), "b")])

    def test_sprint_end_wed_to_wed(self):
        anchor = D(2026, 11, 18)
        self.assertEqual(jf.sprint_end(D(2026, 11, 18), anchor), D(2026, 12, 1))
        self.assertEqual(jf.sprint_end(D(2026, 12, 2), anchor), D(2026, 12, 15))
        self.assertEqual(jf.sprint_end(D(2026, 11, 10), anchor), D(2026, 11, 17))

    def test_parse_focus_bounds(self):
        self.assertEqual(jf.parse_focus("1,0.8"), [1.0, 0.8])
        with self.assertRaises(Exception):
            jf.parse_focus("1.2")


class SourceJql(unittest.TestCase):
    def test_filter_id_unquoted(self):
        self.assertEqual(jf.source_jql("37521", None), "filter = 37521")

    def test_filter_name_escaped(self):
        self.assertEqual(jf.source_jql('Q4 "big" plan', None), r'filter = "Q4 \"big\" plan"')

    def test_jql_passthrough(self):
        self.assertEqual(jf.source_jql(None, "project = X"), "project = X")

    def test_jql_order_by_rejected(self):
        with self.assertRaisesRegex(ValueError, "ORDER BY"):
            jf.source_jql(None, "project = X order  by rank")

    def test_scope_excludes_done(self):
        self.assertEqual(jf.scope_jql("filter = 1"),
                         "(filter = 1) AND statusCategory != Done ORDER BY Rank ASC")


class Classify(unittest.TestCase):
    def test_mine_and_unassigned_counted(self):
        g = jf.classify(_rows(_issue("A-1", 5), _issue("A-2", 3, account=None),
                              _issue("A-3", 8, account="rafee")), {"A-1"})
        self.assertEqual([r["key"] for r in g["counted"]], ["A-1", "A-2"])
        self.assertEqual([r["key"] for r in g["others"]], ["A-3"])

    def test_everyone(self):
        g = jf.classify(_rows(_issue("A-1", 5), _issue("A-3", 8, account="rafee")), None)
        self.assertEqual(len(g["counted"]), 2)

    def test_epics_and_subtasks_split_out(self):
        g = jf.classify(_rows(_issue("E-1", 13, level=1), _issue("S-1", 2, level=-1, parent="A-1"),
                              _issue("A-1", 5)), MINE)
        self.assertEqual([r["key"] for r in g["counted"]], ["A-1"])
        self.assertEqual([r["key"] for r in g["epics"]], ["E-1"])
        self.assertEqual([r["key"] for r in g["subtasks"]], ["S-1"])

    def test_subtask_flag_without_hierarchy(self):
        issue = _issue("S-1", 2)
        issue["fields"]["issuetype"] = {"subtask": True}
        self.assertEqual(jf.to_row(issue, jf.POINTS_FIELD)["level"], -1)


class Warnings(unittest.TestCase):
    def _warn(self, *issues):
        mine = {i["key"] for i in issues if i["fields"]["assignee"] and
                i["fields"]["assignee"]["accountId"] == ME}
        return "\n".join(jf.warnings(jf.classify(_rows(*issues), mine)))

    def test_unsized(self):
        self.assertIn("unsized, counted as 0: A-2", self._warn(_issue("A-1", 5), _issue("A-2", None)))

    def test_others_listed_with_points(self):
        self.assertIn("other assignees (6 pts): A-3 name-rafee",
                      self._warn(_issue("A-3", 6, account="rafee")))

    def test_epic_without_children_warns(self):
        text = self._warn(_issue("E-1", None, level=1), _issue("A-1", 5, parent="E-9"))
        self.assertIn("epic E-1 has no open children", text)

    def test_epic_with_children_quiet(self):
        self.assertNotIn("epic", self._warn(_issue("E-1", None, level=1), _issue("A-1", 5, parent="E-1")))

    def test_sized_subtask_listed(self):
        self.assertIn("S-1 2 (of A-1)", self._warn(_issue("S-1", 2, level=-1, parent="A-1")))


class Search(unittest.TestCase):
    def test_follows_page_token(self):
        pages = [(200, {"issues": [_issue("A-1", 1)], "nextPageToken": "t"}),
                 (200, {"issues": [_issue("A-2", 2)]})]
        with mock.patch.object(jf, "request", side_effect=pages) as send:
            self.assertEqual([i["key"] for i in jf.search("x", [])], ["A-1", "A-2"])
        self.assertEqual(send.call_args_list[1].args[2]["nextPageToken"], "t")


class Firefox(unittest.TestCase):
    def test_first_release_whose_cutoff_is_not_past(self):
        ff = jf.firefox_for(D(2027, 1, 14), "qa_feature_done", fake_trains)
        self.assertEqual(ff, {"version": 165, "cutoff": "qa_feature_done",
                              "cutoff_date": "2027-01-14", "release": "2027-02-09"})

    def test_past_cutoff_snaps_to_next(self):
        self.assertEqual(jf.firefox_for(D(2027, 1, 15), "qa_feature_done", fake_trains)["version"], 166)

    def test_merge_day_cutoff_is_later(self):
        self.assertEqual(jf.firefox_for(D(2027, 1, 20), "merge_day", fake_trains)["version"], 165)

    def test_unknown_milestone_falls_back_to_merge_day(self):
        ff = jf.firefox_for(D(2027, 1, 20), "soft_code_freeze", fake_trains)
        self.assertEqual((ff["version"], ff["cutoff_date"]), (165, "2027-01-21"))

    def test_beyond_schedule_raises(self):
        with self.assertRaisesRegex(ValueError, "no scheduled Firefox release"):
            jf.firefox_for(D(2027, 6, 1), "qa_feature_done", fake_trains)

    def test_cache_avoids_refetch(self):
        get = mock.Mock(side_effect=fake_trains)
        rows = [{"finish": "2027-01-10"}, {"finish": "2027-01-12"}]
        self.assertIsNone(jf.add_firefox(rows, "qa_feature_done", get))
        self.assertEqual(get.call_count, 2)  # calendar + version 165 once
        self.assertEqual(rows[1]["firefox"]["version"], 165)

    def test_spare_days_skip_weekends_and_days_off(self):
        # Thu 2027-01-07 → cutoff Thu 2027-01-14: Fri, Mon, Tue, Wed, Thu = 5, minus Mon off
        self.assertEqual(jf.spare_days(D(2027, 1, 7), D(2027, 1, 14), _off("2027-01-11")), 4)
        self.assertEqual(jf.spare_days(D(2027, 1, 14), D(2027, 1, 14), {}), 0)

    def test_add_firefox_sets_spare_days(self):
        rows = [{"finish": "2027-01-14"}]
        jf.add_firefox(rows, "qa_feature_done", fake_trains)
        self.assertEqual(rows[0]["firefox"]["spare_days"], 0)

    def test_network_failure_is_a_warning(self):
        rows = [{"finish": "2027-01-10"}]
        warn = jf.add_firefox(rows, "qa_feature_done", mock.Mock(side_effect=OSError("offline")))
        self.assertIn("Firefox lookup failed: offline", warn)
        self.assertIsNone(rows[0]["firefox"])


class ArgsAndDiffPaths(unittest.TestCase):
    def test_args_file_skips_comments_keeps_spaces(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "q4.args"
            f.write_text("# my plan\n--filter\nQ4 2026 6-week plan\n\n  --velocity  \n18\n")
            args = jf.parse_args([f"@{f}", "--velocity", "15"])
        self.assertEqual(args.filter, "Q4 2026 6-week plan")
        self.assertEqual(args.velocity, 15)  # later flag overrides the file

    def test_diff_dir_picks_newest_two(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            for name in ("forecast-2026-11-19T1504.json", "forecast-2026-11-20T1201.json",
                         "forecast-2026-11-19T1456.json", "notes.txt"):
                (tmp / name).write_text("{}")
            old, new = jf.diff_paths([tmp])
        self.assertEqual((old.name, new.name),
                         ("forecast-2026-11-19T1504.json", "forecast-2026-11-20T1201.json"))

    def test_diff_dir_needs_two(self):
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "forecast-a.json").write_text("{}")
            with self.assertRaisesRegex(ValueError, "1 snapshot"):
                jf.diff_paths([Path(tmp)])

    def test_diff_bad_count(self):
        with self.assertRaisesRegex(ValueError, "OLD NEW"):
            jf.diff_paths([Path("a"), Path("b"), Path("c")])


class Main(unittest.TestCase):
    def setUp(self):
        jc.secret.cache_clear()
        self.addCleanup(jc.secret.cache_clear)
        patcher = mock.patch.object(jf, "fetch_json", side_effect=fake_trains)
        patcher.start()
        self.addCleanup(patcher.stop)

    def _run(self, argv, responses):
        out, err = io.StringIO(), io.StringIO()
        with mock.patch.dict(os.environ, ENV), \
                mock.patch.object(jc.urllib.request, "urlopen",
                                  side_effect=[_response(r) for r in responses]) as urlopen, \
                redirect_stdout(out), redirect_stderr(err):
            code = jf.main(argv)
        return code, out.getvalue(), err.getvalue(), urlopen

    def test_end_to_end_through_http(self):
        with tempfile.TemporaryDirectory() as tmp:
            off = Path(tmp) / "off.txt"
            off.write_text("2026-11-26..2026-11-27 Thanksgiving\n2026-11-28..2026-11-29 weekend only\n")
            issues = [_issue("MNTOR-1", 6, category="indeterminate"), _issue("MNTOR-2", 2, account=None),
                      _issue("MNTOR-3", 3, account="rafee"), _issue("MNTOR-4", None, status="Blocked")]
            code, text, err, urlopen = self._run(
                ["--filter", "Q4 plan", "--off", str(off), "--start", "2026-11-23",
                 "--focus", "1", "--sprint-anchor", "2026-11-18"],
                [{"issues": issues}, {"issues": [{"key": "MNTOR-1"}, {"key": "MNTOR-4"}]}])
        self.assertEqual(code, 0, err)
        scope, mine = (json.loads(c.args[0].data)["jql"] for c in urlopen.call_args_list)
        self.assertIn('filter = "Q4 plan"', scope)
        self.assertTrue(mine.endswith("assignee = currentUser()"))
        self.assertNotIn("/myself", " ".join(c.args[0].full_url for c in urlopen.call_args_list))
        self.assertIn("8 pts remaining (6 pts in progress", text)
        self.assertIn("unsized, counted as 0: MNTOR-4", text)
        self.assertIn("other assignees (3 pts): MNTOR-3", text)
        # 8 pts at 2/day from Mon 11-23 skipping Thu/Fri → Mon 11-30; no leave Thu 11-26
        self.assertIn("1.00       20.0  Mon 2026-11-30        2  Tue 2026-12-01", text)
        self.assertIn("2026-11-26..2026-11-27  off    Thanksgiving", text)
        self.assertIn("164     Thu 2026-12-31    23  Tue 2027-01-26", text)
        self.assertNotIn("weekend only", text)
        self.assertTrue(text.startswith("FORECAST  Mon 2026-11-30 at 1.00 focus, Firefox 164 "
                                        "(qa_feature_done 2026-12-31, 23 days spare, release 2027-01-26)"), text)

    def test_adjust_save_then_diff(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            oncall = tmp / "oncall.txt"
            oncall.write_text("2026-11-23..2026-11-24 on call\n")
            base = ["--filter", "37521", "--start", "2026-11-23", "--save", str(tmp / "snaps")]
            code, text, err, _ = self._run(
                base + ["--adjust", "0.5", str(oncall)],
                [{"issues": [_issue("MNTOR-1", 4), _issue("MNTOR-2", 2)]},
                 {"issues": [{"key": "MNTOR-1"}, {"key": "MNTOR-2"}]}])
            self.assertEqual(code, 0, err)
            self.assertIn("FORECAST ", text)
            self.assertIn("2026-11-23..2026-11-24  x0.5   on call", text)
            old = Path(err.split("saved ", 1)[1].strip())
            old_snap = json.loads(old.read_text())
            self.assertEqual(old_snap["total"], 6)
            self.assertEqual(old_snap["forecast"][0]["finish"], "2026-11-26")  # 1+1+2+2

            oncall.write_text("2026-11-23..2026-11-24 on call\n2026-11-30 on call\n")
            old_snap["run"] = "2026-11-19T09:00"  # distinct file name
            old.unlink()
            old = tmp / "old.json"
            old.write_text(json.dumps(old_snap))
            code, _, err, _ = self._run(
                base + ["--velocity", "25", "--adjust", "0.75", str(oncall)],
                [{"issues": [_issue("MNTOR-1", 5, status="In Progress", category="indeterminate"),
                             _issue("MNTOR-3", 3), _issue("MNTOR-2", 2, account="rafee")]},
                 {"issues": [{"key": "MNTOR-1"}, {"key": "MNTOR-3"}]}])
            self.assertEqual(code, 0, err)
            new = Path(err.split("saved ", 1)[1].strip())
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(jf.main(["--diff", str(old), str(new)]), 0)
        report = out.getvalue()
        self.assertIn("param velocity: 20 → 25", report)
        self.assertIn("points remaining: 6 → 8 (+2)", report)
        self.assertIn("~ MNTOR-1 points 4 → 5; status To Do → In Progress", report)
        self.assertIn("~ MNTOR-2 assignee name-acct-me → name-rafee; group counted → others", report)
        self.assertIn("+ MNTOR-3 3 pts, counted", report)
        self.assertIn("~ 2026-11-23..2026-11-24 x0.5 on call → x0.75 on call", report)
        self.assertIn("+ 2026-11-30 x0.75 on call", report)
        self.assertRegex(report, r"1\.00  2026-11-26 → \S+ +[+-]\d+ days")

    def test_diff_reports_firefox_change(self):
        row = {"focus": 0.8, "finish": "2027-02-02", "firefox": {"version": 166}}
        old = {"run": "a", "jql": "j", "total": 1, "params": {}, "tickets": [], "calendar": [],
               "forecast": [row]}
        new = dict(old, run="b", forecast=[dict(row, finish="2027-02-16", firefox={"version": 167})])
        self.assertIn("0.80  2027-02-02 → 2027-02-16  +14 days  Firefox 166 → 167", jf.diff(old, new))

    def test_diff_gone_ticket_and_version_check(self):
        snap = {"version": 1, "run": "a", "jql": "j", "total": 3, "forecast": [],
                "params": {}, "calendar": [{"date": "2026-12-01", "factor": 0.0, "label": "PTO"}],
                "tickets": [{"key": "A-1", "points": 3, "status": "To Do", "assignee": "g",
                             "group": "counted", "summary": "s"}]}
        empty = dict(snap, run="b", total=0, tickets=[], calendar=[])
        report = jf.diff(snap, empty)
        self.assertIn("- A-1 3 pts, gone (done or out of scope)", report)
        self.assertIn("~ B-1 points 5 → ?", jf.diff(
            dict(snap, tickets=[dict(snap["tickets"][0], key="B-1", points=5.0)]),
            dict(snap, tickets=[dict(snap["tickets"][0], key="B-1", points=None)])))
        self.assertIn("- 2026-12-01 off PTO", report)
        with tempfile.TemporaryDirectory() as tmp:
            bad = Path(tmp) / "bad.json"
            bad.write_text(json.dumps(dict(snap, version=99)))
            with self.assertRaisesRegex(ValueError, "version 99"):
                jf.load_snapshot(bad)

    def test_nothing_remaining(self):
        code, text, err, _ = self._run(["--jql", "project = X"], [{"issues": []}, {"issues": []}])
        self.assertEqual(code, 0, err)
        self.assertIn("nothing remaining", text)

    def test_missing_secret_fails_before_http(self):
        err = io.StringIO()
        env = dict(ENV, JIRA_API_TOKEN="", JIRA_API_TOKEN_REF="")
        with mock.patch.dict(os.environ, env), \
                mock.patch.object(jc.urllib.request, "urlopen") as urlopen, redirect_stderr(err):
            self.assertEqual(jf.main(["--jql", "x"]), 1)
        urlopen.assert_not_called()
        self.assertIn("JIRA_API_TOKEN missing", err.getvalue())

    def test_default_start_is_tomorrow(self):
        self.assertEqual(jf.parse_args(["--jql", "x"]).start, D.today() + dt.timedelta(1))

    def test_bad_off_file_exits_1(self):
        err = io.StringIO()
        with redirect_stderr(err):
            code = jf.main(["--jql", "x", "--off", "/nonexistent/off.txt"])
        self.assertEqual(code, 1)
        self.assertIn("error:", err.getvalue())


if __name__ == "__main__":
    unittest.main()
