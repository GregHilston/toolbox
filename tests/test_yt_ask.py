"""yt-ask.py: chunk math, follow-up cache, caption to speech-to-text order."""

from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from _loader import load

yt = load("yt-ask.py")


class TestParse(unittest.TestCase):
    def test_forms(self):
        for given in (
            "aJn5xVMKpGc",
            "https://www.youtube.com/watch?v=aJn5xVMKpGc&t=5",
            "https://youtu.be/aJn5xVMKpGc?si=x",
            "https://www.youtube.com/shorts/aJn5xVMKpGc",
        ):
            self.assertEqual(yt.parse_video_id(given), "aJn5xVMKpGc")

    def test_rejects_other(self):
        with self.assertRaises(ValueError):
            yt.parse_video_id("https://example.com/x")


class TestChunks(unittest.TestCase):
    def test_short_audio_is_one_chunk(self):
        self.assertEqual(yt.plan_chunks(120), [(0.0, 120.0)])

    def test_overlap_and_coverage(self):
        plan = yt.plan_chunks(700, chunk=300, overlap=2)
        self.assertEqual(plan, [(0.0, 300.0), (298.0, 302.0), (598.0, 102.0)])
        self.assertEqual(plan[-1][0] + plan[-1][1], 700)

    def test_exact_multiple_has_no_empty_tail(self):
        self.assertEqual(len(yt.plan_chunks(600, chunk=300, overlap=2)), 2)


class TestStitch(unittest.TestCase):
    def test_offsets_and_overlap_dedupe(self):
        out = yt.stitch([
            (0.0, [{"start": 1, "text": " hello"}, {"start": 299, "text": "tail"}]),
            (298.0, [{"start": 0.5, "end": 1.5, "text": "tail"}, {"start": 5, "end": 6, "text": "next"}]),
        ])
        self.assertEqual(out, "[00:01] hello\n[04:59] tail\n[05:03] next")

    def test_keeps_segment_running_through_overlap(self):
        out = yt.stitch([
            (0.0, [{"start": 1, "end": 2, "text": "a"}]),
            (298.0, [{"start": 0, "end": 8, "text": "long"}]),
        ])
        self.assertIn("[04:58] long", out)


class TestCache(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        yt.CACHE_DIR = Path(self.tmp.name)
        self.sent = []

    def llm(self, messages, model):
        self.sent.append((messages, model))
        return f"answer{sum(1 for s in self.sent if s != 'fetched')}"

    def get(self, vid):
        self.sent.append("fetched")
        return "Title", "the transcript"

    def test_follow_up_round_trip(self):
        a = yt.ask("vid", "summarise", "cloud", False, get=self.get, llm=self.llm)
        self.assertEqual(a, "answer1")
        b = yt.ask("vid", "and X?", "cloud", False, get=self.get, llm=self.llm)
        self.assertEqual(b, "answer2")
        self.assertEqual(self.sent.count("fetched"), 1)
        prompt = self.sent[-1][0][1]["content"]
        for s in ("the transcript", "Q: summarise", "A: answer1", "Question: and X?"):
            self.assertIn(s, prompt)
        self.assertEqual(yt.load_cache("vid")["qa"], [
            {"q": "summarise", "a": "answer1"}, {"q": "and X?", "a": "answer2"}])

    def test_transcript_cached_when_chat_fails(self):
        def boom(messages, model):
            raise RuntimeError("timeout")
        with self.assertRaises(RuntimeError):
            yt.ask("vid", "q", "cloud", False, get=self.get, llm=boom)
        self.assertEqual(yt.load_cache("vid")["transcript"], "the transcript")

    def test_fresh_drops_prior_qa(self):
        yt.ask("vid", "one", "cloud", False, get=self.get, llm=self.llm)
        yt.ask("vid", "two", "cloud", True, get=self.get, llm=self.llm)
        self.assertNotIn("Q: one", self.sent[-1][0][1]["content"])
        self.assertEqual([x["q"] for x in yt.load_cache("vid")["qa"]], ["two"])


class TestFallback(unittest.TestCase):
    def test_captions_win_and_skip_stt(self):
        def stt(v):
            raise AssertionError("stt must not run")
        self.assertEqual(yt.get_transcript("v", captions=lambda v: ("T", "c"), stt=stt), ("T", "c"))

    def test_stt_after_caption_failure(self):
        calls = []

        def caps(v):
            calls.append("captions")
            raise RuntimeError("no subs")

        def stt(v):
            calls.append("stt")
            return "T", "spoken"
        self.assertEqual(yt.get_transcript("v", captions=caps, stt=stt), ("T", "spoken"))
        self.assertEqual(calls, ["captions", "stt"])

    def test_both_fail_message(self):
        def boom(v):
            raise RuntimeError("down")
        with self.assertRaisesRegex(RuntimeError, "no captions and speech-to-text on moria is unavailable"):
            yt.get_transcript("v", captions=boom, stt=boom)


class TestGatewayKey(unittest.TestCase):
    def setUp(self):
        self.env = mock.patch.dict(os.environ, {}, clear=False)
        self.env.start()
        self.addCleanup(self.env.stop)
        os.environ.pop("YT_ASK_API_KEY", None)
        os.environ.pop("LITELLM_API_KEY", None)

    def test_yt_ask_key_wins(self):
        os.environ["LITELLM_API_KEY"] = "b"
        os.environ["YT_ASK_API_KEY"] = "a"
        self.assertEqual(yt.gateway_key(), "a")

    def test_falls_back_to_litellm_key(self):
        os.environ["LITELLM_API_KEY"] = "b"
        self.assertEqual(yt.gateway_key(), "b")

    def test_neither_set(self):
        with self.assertRaisesRegex(RuntimeError, "YT_ASK_API_KEY"):
            yt.gateway_key()


if __name__ == "__main__":
    unittest.main()
