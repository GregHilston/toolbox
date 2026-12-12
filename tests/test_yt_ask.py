"""yt-ask.py: chunk math, follow-up cache, caption to speech-to-text order."""

from __future__ import annotations

import http.client
import json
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
        os.environ["TOOLBOX_HOME"] = "/nonexistent"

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


ENV = {"YT_ASK_DEBRIEF_URL": "https://d.example/", "YT_ASK_DEBRIEF_TOKEN": "t", "YT_ASK_DEBRIEF_EMAIL": "a@b.c"}


class FakeHttp:
    """Scripted responses in call order; records calls and timeouts."""

    def __init__(self, *responses, on_call=None):
        self.responses = list(responses)
        self.calls = []
        self.timeouts = []
        self.on_call = on_call

    def __call__(self, method, url, body, token, timeout):
        self.calls.append((method, url, body, token))
        self.timeouts.append(timeout)
        if self.on_call:
            self.on_call(timeout)
        r = self.responses.pop(0)
        if isinstance(r, Exception):
            raise r
        return r


class TestDebrief(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        yt.CACHE_DIR = Path(self.tmp.name)
        self.now = 0.0
        self.local_calls = 0

    def clock(self):
        return self.now

    def sleep(self, s):
        self.now += s

    def local(self, m, model):
        self.local_calls += 1
        return "local answer"

    def run_ask(self, http, fresh=False):
        def debrief(v, q, entry, f):
            return yt.debrief_ask(v, q, entry, f, env=ENV, http=http, sleep=self.sleep, clock=self.clock)

        return yt.ask("vid", "q?", "cloud", fresh, get=lambda v: ("T", "local transcript"), llm=self.local,
                      debrief=debrief, clock=self.clock)

    def test_success_creates_polls_and_caches_id(self):
        http = FakeHttp((200, {"id": 7, "status": "pending"}), (200, {"status": "processing"}),
                        (200, {"status": "done", "result": " the answer "}))
        self.assertEqual(self.run_ask(http), "the answer")
        method, url, body, token = http.calls[0]
        self.assertEqual((method, url, token), ("POST", "https://d.example/api/v1/bot/analyses", "t"))
        self.assertEqual(body, {"email": "a@b.c", "sourceUrl": "https://www.youtube.com/watch?v=vid",
                                "userPrompt": "q?"})
        self.assertIn("/analyses/7?email=a%40b.c", http.calls[1][1])
        self.assertEqual(yt.load_cache("vid")["analysis_id"], 7)
        self.assertNotIn("transcript", yt.load_cache("vid"))

    def test_id_cached_at_create_even_if_polling_fails(self):
        http = FakeHttp((200, {"id": 7}), *[(500, {})] * 5)
        self.assertEqual(self.run_ask(http), "local answer")
        # the local answer drops the id: debrief never saw it
        self.assertNotIn("analysis_id", yt.load_cache("vid"))

    def test_follow_up_uses_analysis_id(self):
        yt.save_cache({"video_id": "vid", "qa": [{"q": "a", "a": "b"}], "analysis_id": 7})
        http = FakeHttp((200, {"content": "more"}))
        self.assertEqual(self.run_ask(http), "more")
        method, url, body, _ = http.calls[0]
        self.assertEqual((method, url), ("POST", "https://d.example/api/v1/bot/analyses/7/follow-up"))
        self.assertEqual(body, {"email": "a@b.c", "content": "q?"})
        self.assertEqual(len(http.calls), 1)

    def test_follow_up_4xx_starts_fresh_analysis(self):
        yt.save_cache({"video_id": "vid", "qa": [{"q": "a", "a": "b"}], "analysis_id": 7})
        http = FakeHttp((404, {"error": "not_found"}), (200, {"id": 9}), (200, {"status": "done", "result": "x"}))
        self.assertEqual(self.run_ask(http), "x")
        self.assertEqual(yt.load_cache("vid")["analysis_id"], 9)

    def test_fresh_creates_new_analysis(self):
        yt.save_cache({"video_id": "vid", "qa": [], "analysis_id": 7})
        http = FakeHttp((200, {"id": 9}), (200, {"status": "done", "result": "x"}))
        self.run_ask(http, fresh=True)
        self.assertEqual(yt.load_cache("vid")["analysis_id"], 9)

    def test_local_history_keeps_video_local(self):
        yt.save_cache({"video_id": "vid", "qa": [{"q": "a", "a": "b"}], "transcript": "t", "title": "T"})
        http = FakeHttp()
        self.assertEqual(self.run_ask(http), "local answer")
        self.assertEqual(http.calls, [])

    def test_posts_are_never_retried(self):
        http = FakeHttp((502, {}))
        self.assertEqual(self.run_ask(http), "local answer")
        self.assertEqual(len(http.calls), 1)
        http = FakeHttp((200, {"id": 1}), (502, {}), (200, {"status": "done", "result": "ok"}))
        self.assertEqual(self.run_ask(http, fresh=True), "ok")

    def test_follow_up_post_not_retried(self):
        yt.save_cache({"video_id": "vid", "qa": [{"q": "a", "a": "b"}], "analysis_id": 7})
        http = FakeHttp((503, {}))
        self.assertEqual(self.run_ask(http), "local answer")
        self.assertEqual(len(http.calls), 1)

    def test_network_failure_falls_back_to_local(self):
        self.assertEqual(self.run_ask(FakeHttp(OSError("down"))), "local answer")
        self.assertEqual(yt.load_cache("vid")["transcript"], "local transcript")

    def test_4xx_falls_back(self):
        http = FakeHttp((403, {"error": "no_matching_user"}))
        self.assertEqual(self.run_ask(http), "local answer")
        self.assertEqual(len(http.calls), 1)

    def test_analysis_error_falls_back(self):
        http = FakeHttp((200, {"id": 1}), (200, {"status": "error", "errorMessage": "private video"}))
        self.assertEqual(self.run_ask(http), "local answer")

    def test_malformed_replies_fall_back(self):
        bad = [
            FakeHttp((200, {"status": "pending"})),
            FakeHttp((200, [1, 2])),
            FakeHttp((200, {"id": "abc"})),
            FakeHttp(http.client.IncompleteRead(b"x")),
            FakeHttp(json.JSONDecodeError("bad", "", 0)),
            FakeHttp((200, {"id": 1}), *[(200, "nope")] * 5),
        ]
        for h in bad:
            self.assertEqual(self.run_ask(h, fresh=True), "local answer")

    def test_hanging_server_respects_deadline_and_keeps_fallback_time(self):
        def hang(timeout):
            self.now += timeout
        http = FakeHttp((200, {"id": 1}), *[(200, {"status": "processing"})] * 100, on_call=hang)
        self.assertEqual(self.run_ask(http), "local answer")
        self.assertLessEqual(self.now, yt.DEBRIEF_DEADLINE + 1)
        self.assertTrue(all(t <= 30.0 for t in http.timeouts))

    def test_per_attempt_timeout_shrinks_with_the_clock(self):
        def slow(timeout):
            self.now += 100.0
        http = FakeHttp((200, {"id": 1}), (200, {"status": "processing"}), (200, {"status": "processing"}),
                        on_call=slow)
        self.assertEqual(self.run_ask(http), "local answer")
        self.assertEqual(http.timeouts[1], 30.0)
        self.assertEqual(len(http.timeouts), 2)

    def test_no_local_fallback_when_little_time_left(self):
        def eat(timeout):
            self.now += 220.0
        http = FakeHttp(OSError("late"), on_call=eat)
        with self.assertRaisesRegex(RuntimeError, "too little time"):
            self.run_ask(http)
        self.assertEqual(self.local_calls, 0)

    def test_missing_email_falls_back(self):
        env = {k: v for k, v in ENV.items() if k != "YT_ASK_DEBRIEF_EMAIL"}
        with self.assertRaises(yt.DebriefError):
            yt.debrief_ask("vid", "q", {}, False, env=env, http=FakeHttp())


class TestMainLocalFlag(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        yt.CACHE_DIR = Path(self.tmp.name)
        patcher = mock.patch.dict(os.environ, ENV)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_main(self, *extra):
        seen = {}

        def fake_ask(v, q, model, fresh, debrief=None):
            seen["debrief"] = debrief
            return "a"
        with mock.patch.object(yt, "ask", fake_ask), mock.patch("builtins.print"):
            yt.main([*extra, "aJn5xVMKpGc", "q"])
        return seen["debrief"]

    def test_debrief_used_when_configured(self):
        self.assertIs(self.run_main(), yt.debrief_ask)

    def test_local_flag_skips_debrief(self):
        self.assertIsNone(self.run_main("--local"))

    def test_unconfigured_skips_debrief(self):
        os.environ.pop("YT_ASK_DEBRIEF_TOKEN")
        self.assertIsNone(self.run_main())


if __name__ == "__main__":
    unittest.main()
