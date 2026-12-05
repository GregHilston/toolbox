"""delayed-rev.py picks the newest channel release past the age cutoff."""
from __future__ import annotations

import importlib.util
import io
import json
import os
import unittest
import urllib.error
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parent.parent / "nixos" / "scripts" / "delayed-rev.py"
spec = importlib.util.spec_from_file_location("delayed_rev", SCRIPT)
dr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dr)

LISTING = """<?xml version="1.0"?>
<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
<IsTruncated>{more}</IsTruncated><NextMarker>nixos/unstable/nixos-27.05pre2.bbb</NextMarker>
<Contents><Key>nixos/unstable/nixos-27.05pre1.aaa</Key><LastModified>2026-11-28T15:00:48.000Z</LastModified></Contents>
<Contents><Key>nixos/unstable/nixos-27.05pre2.bbb</Key><LastModified>2026-12-01T01:00:00.000Z</LastModified></Contents>
<Contents><Key>nixos/unstable/nixos-27.05pre3.ccc</Key><LastModified>2026-12-04T01:00:00.000Z</LastModified></Contents>
</ListBucketResult>"""
PAGE = """<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
<IsTruncated>{more}</IsTruncated><NextMarker>m1</NextMarker>
<Contents><Key>{key}</Key><LastModified>2026-12-01T00:00:00.000Z</LastModified></Contents>
</ListBucketResult>"""
UTC = timezone.utc


def lock(ts: int, rev: str = "old") -> str:
    return '{"nodes":{"root":{"inputs":{"nixpkgs":"n"}},"n":{"locked":{"lastModified":%d,"rev":"%s"}}}}' % (ts, rev)


class DelayedRev(unittest.TestCase):
    def test_prefix_from_channel_redirect(self):
        url = "https://releases.nixos.org/nixos/unstable/nixos-27.05pre1133805.c555305170f8/nixexprs.tar.zst"
        self.assertEqual(dr.release_prefix(url), "nixos/unstable/nixos-27.05pre")

    def test_parse_listing_and_marker(self):
        entries, marker = dr.parse_listing(LISTING.format(more="true"))
        self.assertEqual(len(entries), 3)
        self.assertEqual(marker, "nixos/unstable/nixos-27.05pre2.bbb")
        self.assertIsNone(dr.parse_listing(LISTING.format(more="false"))[1])

    def test_pick_newest_before_cutoff(self):
        entries, _ = dr.parse_listing(LISTING.format(more="false"))
        got = dr.pick(entries, datetime(2026, 12, 2, tzinfo=UTC), "p")
        self.assertEqual(got[0], "nixos/unstable/nixos-27.05pre2.bbb")

    def test_pick_exit_names_prefix_and_cutoff(self):
        entries, _ = dr.parse_listing(LISTING.format(more="false"))
        with self.assertRaises(SystemExit) as cm:
            dr.pick(entries, datetime(2026, 1, 1, tzinfo=UTC), "nixos/unstable/nixos-27.05pre")
        self.assertIn("nixos-27.05pre", str(cm.exception))
        self.assertIn("2026-01-01", str(cm.exception))

    def test_list_all_follows_marker(self):
        pages = [PAGE.format(more="true", key="k1"), PAGE.format(more="false", key="k2")]
        urls = []

        def fake_get(url, method="GET"):
            urls.append(url)
            return io.BytesIO(pages[len(urls) - 1].encode())

        with mock.patch.object(dr, "get", fake_get):
            entries = dr.list_all("p")
        self.assertEqual([e[0] for e in entries], ["k1", "k2"])
        self.assertIn("marker=m1", urls[1])

    def test_locked_reads_nixpkgs(self):
        self.assertEqual(dr.locked(lock(1796087880, "r")), (datetime(2026, 12, 1, 1, 18, tzinfo=UTC), "r"))

    def test_release_url_carries_rev_and_last_modified(self):
        url = dr.release_url("nixos/unstable/n-1.a", "abc", datetime(2026, 12, 1, 1, 18, tzinfo=UTC))
        self.assertEqual(url, "https://releases.nixos.org/nixos/unstable/n-1.a/nixexprs.tar.zst?rev=abc&lastModified=1796087880")

    def test_commit_time_reads_committer_date_and_sends_token(self):
        body = {"commit": {"author": {"date": "2020-01-01T00:00:00Z"}, "committer": {"date": "2026-12-01T01:18:00Z"}}}
        with mock.patch("urllib.request.urlopen", return_value=io.BytesIO(json.dumps(body).encode())) as uo, \
             mock.patch.dict(os.environ, {"GH_TOKEN": "tok"}):
            got = dr.commit_time("abc")
        self.assertEqual(got, datetime(2026, 12, 1, 1, 18, tzinfo=UTC))
        self.assertEqual(uo.call_args[0][0].get_header("Authorization"), "Bearer tok")

    def test_release_rev_strips_whitespace(self):
        with mock.patch.object(dr, "get", return_value=io.BytesIO(b"abc123\n")):
            self.assertEqual(dr.release_rev("k"), "abc123")

    def test_get_retries_5xx_then_succeeds(self):
        err = urllib.error.HTTPError("u", 503, "x", {}, None)
        with mock.patch("urllib.request.urlopen", side_effect=[err, err, "ok"]) as uo, mock.patch("time.sleep"):
            self.assertEqual(dr.get("http://x"), "ok")
        self.assertEqual(uo.call_count, 3)

    def test_get_does_not_retry_404(self):
        err = urllib.error.HTTPError("u", 404, "x", {}, None)
        with mock.patch("urllib.request.urlopen", side_effect=err) as uo, mock.patch("time.sleep"):
            with self.assertRaises(urllib.error.HTTPError):
                dr.get("http://x")
        self.assertEqual(uo.call_count, 1)

    def run_main(self, locked_ts: int, locked_rev: str = "old") -> tuple[str, str]:
        entries, _ = dr.parse_listing(LISTING.format(more="false"))
        out, err = io.StringIO(), io.StringIO()
        with mock.patch.object(dr, "get") as g, mock.patch.object(dr, "list_all", return_value=entries), \
             mock.patch.object(dr, "release_rev", return_value="newrev"), \
             mock.patch.object(dr, "commit_time", return_value=datetime(2026, 12, 1, tzinfo=UTC)), \
             mock.patch("builtins.open", mock.mock_open(read_data=lock(locked_ts, locked_rev))), \
             mock.patch("sys.argv", ["x", "--days", "0"]), \
             mock.patch("sys.stdout", out), mock.patch("sys.stderr", err):
            g.return_value.geturl.return_value = "https://r/nixos/unstable/nixos-27.05pre9.z/x"
            dr.main()
        return out.getvalue(), err.getvalue()

    def test_pins_when_lock_is_older(self):
        out, _ = self.run_main(1700000000)
        self.assertIn("nixos-27.05pre3.ccc/nixexprs.tar.zst?rev=newrev&lastModified=", out)

    def test_pins_when_lock_date_is_the_1980_placeholder(self):
        out, _ = self.run_main(315532800)
        self.assertIn("rev=newrev", out)

    def test_no_pin_when_lock_has_the_same_rev(self):
        out, _ = self.run_main(315532800, "newrev")
        self.assertEqual(out, "")

    def test_no_pin_when_lock_is_newer(self):
        out, err = self.run_main(4102444800)
        self.assertEqual(out, "")
        self.assertIn("no pin", err)


if __name__ == "__main__":
    unittest.main()
