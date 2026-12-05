"""delayed-rev.py picks the newest channel release past the age cutoff."""
from __future__ import annotations

import importlib.util
import unittest
from datetime import datetime, timezone
from pathlib import Path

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
        cutoff = datetime(2026, 12, 2, tzinfo=timezone.utc)
        self.assertEqual(dr.pick(entries, cutoff)[0], "nixos/unstable/nixos-27.05pre2.bbb")

    def test_pick_exits_when_nothing_is_old_enough(self):
        entries, _ = dr.parse_listing(LISTING.format(more="false"))
        with self.assertRaises(SystemExit):
            dr.pick(entries, datetime(2026, 1, 1, tzinfo=timezone.utc))


if __name__ == "__main__":
    unittest.main()
