"""Does Arctic Shift still answer in the shape fetch_reddit.py reads? Opt-in.

    REDDIT_LIVE=1 python3 -m unittest test_fetch_reddit_live -v

A failure here, with test_fetch_reddit.py passing, means the archive is down or changed.
"""

from __future__ import annotations

import os
import unittest

from _loader import load

fr = load("fetch_reddit.py")


@unittest.skipUnless(os.environ.get("REDDIT_LIVE"), "set REDDIT_LIVE=1 to call Arctic Shift")
class TestArcticLive(unittest.TestCase):
    def test_search(self):
        posts = fr.search("hermes", "hermesagent")
        self.assertTrue(posts)
        self.assertTrue(all(p.title and p.subreddit and p.created for p in posts))

    def test_thread(self):
        post, comments = fr.fetch_thread("1wmbj0u", "hermesagent")
        self.assertTrue(post.title and post.body)
        self.assertEqual(len(comments), 25)
        self.assertTrue(any(c.depth for c in comments), "no nested replies")


if __name__ == "__main__":
    unittest.main()
