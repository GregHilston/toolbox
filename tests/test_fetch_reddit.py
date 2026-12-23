"""fetch_reddit against mocked Arctic Shift responses."""

from __future__ import annotations

import io
import tempfile
import unittest
from pathlib import Path
from unittest import mock
from urllib.error import HTTPError

from _loader import load

fr = load("fetch_reddit.py")
triage = load("notes-triage-fetch.py")


def _post(**kw) -> dict:
    return {"id": "a1", "subreddit": "NixOS", "title": "t", "author": "u", "created_utc": 1700000000,
            "score": 1, "num_comments": 0, "permalink": "/r/NixOS/comments/a1/t/", "selftext": "", **kw}


def _node(cid: str, score: int, replies=(), parent: str = "t3_a1") -> dict:
    for r in replies:
        r["data"]["parent_id"] = f"t1_{cid}"
    kids = {"data": {"children": list(replies)}} if replies else ""
    return {"kind": "t1", "data": {"id": cid, "parent_id": parent, "author": "u", "score": score,
                                   "created_utc": 1700000000, "body": cid, "replies": kids}}


class TestExtractRedditInfo(unittest.TestCase):
    def test_forms(self):
        for source in (
            "https://www.reddit.com/r/python/comments/abc123/title/",
            "https://old.reddit.com/r/python/comments/abc123",
            "r/python/comments/abc123",
            "abc123 python",
        ):
            self.assertEqual(fr.extract_reddit_info(source), ("abc123", "python"), source)

    def test_garbage(self):
        with self.assertRaises(ValueError):
            fr.extract_reddit_info("https://example.com/")


class TestCommentContext(unittest.TestCase):
    def setUp(self):
        tree = [_node("top", 9, [_node("mid", 5, [_node("leaf", 2)]), _node("aside", 1)]), _node("other", 3)]
        self.comments = fr._arctic_comments(tree)

    def test_ancestors_the_comment_and_its_replies(self):
        self.assertEqual([c.id for c in triage.comment_context(self.comments, "mid")], ["top", "mid", "leaf"])

    def test_an_unloaded_comment_keeps_the_whole_thread(self):
        self.assertEqual(len(triage.comment_context(self.comments, "nothere")), 5)

    def test_an_unloaded_comment_is_called_out(self):
        it = triage.Item(url="https://www.reddit.com/r/NixOS/comments/a1/comment/nothere/")
        with mock.patch.object(triage, "fetch_reddit_thread", return_value=(fr._arctic_post(_post()), self.comments)):
            triage.fetch_reddit_comment(it)
        self.assertTrue(it.body.startswith("(saved comment nothere was not in the loaded comments"))


class TestSearch(unittest.TestCase):
    def test_top_sorts_by_comment_count(self):
        data = [_post(id="lo", num_comments=1), _post(id="hi", num_comments=9)]
        with mock.patch.object(fr, "_arctic", return_value=data) as arctic:
            posts = fr.search("flake", "NixOS", "top", "all", 1)
        self.assertEqual([p.id for p in posts], ["hi"])
        self.assertEqual(arctic.call_args.kwargs["subreddit"], "NixOS")
        self.assertEqual(posts[0].url, "https://www.reddit.com/r/NixOS/comments/a1/t/")


class TestFetchThread(unittest.TestCase):
    def test_nests_replies_and_sorts_by_score(self):
        tree = [_node("low", 1), _node("high", 5, [_node("kid", 2)])]
        with mock.patch.object(fr, "_arctic", side_effect=[[_post()], tree]):
            post, comments = fr.fetch_thread("a1", "NixOS")
        self.assertEqual(post.title, "t")
        self.assertEqual([(c.id, c.depth) for c in comments], [("high", 0), ("kid", 1), ("low", 0)])
        self.assertEqual([c.parent_id for c in comments], ["a1", "high", "a1"])

    def test_a_limit_of_none_keeps_every_comment(self):
        with mock.patch.object(fr, "_arctic", side_effect=[[_post()], [_node(str(i), i) for i in range(40)]]):
            self.assertEqual(len(fr.fetch_thread("a1", "NixOS", limit=None)[1]), 40)

    def test_missing_post_gets_a_stub(self):
        with mock.patch.object(fr, "_arctic", side_effect=[[], []]):
            post, _ = fr.fetch_thread("a1", "NixOS")
        self.assertIn("unavailable", post.body)


class TestArctic(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        for name, value in (("LOCK", Path(tmp.name) / "lock"), ("GAP_SECONDS", 6)):
            patch = mock.patch.object(fr, name, value)
            patch.start()
            self.addCleanup(patch.stop)
        self.naps = mock.patch.object(fr.time, "sleep").start()
        self.addCleanup(mock.patch.stopall)

    def _call(self, *bodies):
        effects = [b if isinstance(b, Exception) else io.BytesIO(b) for b in bodies]
        with mock.patch.object(fr.urllib.request, "urlopen", side_effect=effects) as self.urlopen:
            return fr._arctic("/posts/search", query="x")

    def test_it_only_asks_the_archive(self):
        self._call(b'{"data": []}')
        self.assertTrue(self.urlopen.call_args.args[0].full_url.startswith("https://arctic-shift.photon-reddit.com/"))

    def test_an_outage_says_to_try_later(self):
        down = HTTPError("u", 500, "no", {}, io.BytesIO(b'{"data": null, "error": "Technical difficulties"}'))
        with self.assertRaisesRegex(fr.RedditError, "Technical difficulties.*try again later"):
            self._call(down)

    def test_a_dropped_connection_is_a_reddit_error(self):
        with self.assertRaises(fr.RedditError):
            self._call(ConnectionResetError("reset"))

    def test_calls_are_spaced(self):
        self._call(b'{"data": []}')
        self.naps.assert_not_called()
        self._call(b'{"data": []}')
        self.assertAlmostEqual(self.naps.call_args.args[0], 6, delta=1)

    def test_a_call_killed_midway_still_spaces_the_next(self):
        during = []

        def killed(*_, **__):
            during.append(fr.LOCK.read_text())
            raise ConnectionResetError

        with mock.patch.object(fr.urllib.request, "urlopen", side_effect=killed), self.assertRaises(fr.RedditError):
            fr._arctic("/posts/search", query="x")
        self.assertTrue(float(during[0]))

    def test_timeout_is_retried_once(self):
        slow = b'{"data": null, "error": "Timeout. Maybe slow down a bit"}'
        self.assertEqual(self._call(slow, b'{"data": [1]}'), [1])
        with self.assertRaises(fr.RedditError):
            self._call(slow, slow)


if __name__ == "__main__":
    unittest.main()
