"""Share tokens would break clip dedupe."""

from __future__ import annotations

import unittest

from _loader import load

fetch = load("notes-triage-fetch.py")


class TestCleanUrl(unittest.TestCase):
    def test_drops_tracking_keeps_meaning(self):
        cases = {
            "https://www.instagram.com/reel/Dec-hkEAaXz/?xtok=MXR6==": "https://www.instagram.com/reel/Dec-hkEAaXz/",
            "https://www.instagram.com/reel/X/?igsh=abc&utm_source=ig": "https://www.instagram.com/reel/X/",
            "https://youtu.be/abc?si=xyz&t=42": "https://youtu.be/abc?t=42",
            "https://www.youtube.com/watch?v=abc&si=xyz": "https://www.youtube.com/watch?v=abc",
            "https://news.ycombinator.com/item?id=43753049": "https://news.ycombinator.com/item?id=43753049",
            "https://www.reddit.com/r/x/comments/1/y/?share_id=q&utm_medium=android_app": "https://www.reddit.com/r/x/comments/1/y/",
            "https://example.com/a#section": "https://example.com/a#section",
            "https://example.com/s?q=a%20b&flag&utm_source=x": "https://example.com/s?q=a%20b&flag",
        }
        for given, want in cases.items():
            self.assertEqual(fetch.clean_url(given), want)



class TestClassify(unittest.TestCase):
    def test_no_reddit_address_is_an_article(self):
        for host in ("www.reddit.com", "www.reddit.com:443", "new.reddit.com", "Reddit.com.", "redd.it"):
            self.assertEqual(fetch.classify(f"https://{host}/r/python/s/Abc123"), "reddit", host)
        self.assertEqual(fetch.classify("https://notreddit.com/r/python/s/Abc123"), "article")

    def test_a_saved_comment(self):
        self.assertEqual(fetch.classify("https://old.reddit.com/r/x/comments/1/y/2/"), "reddit-comment")

if __name__ == "__main__":
    unittest.main()
