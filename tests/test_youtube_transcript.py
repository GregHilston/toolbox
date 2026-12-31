"""youtube-transcript.py: which caption track it picks."""

from __future__ import annotations

import unittest

from _loader import load

yt = load("youtube-transcript.py")


class TestPickEnglishLang(unittest.TestCase):
    def test_dubbed_video_takes_the_original_track(self):
        info = {"automatic_captions": {"ar": [], "en": [], "en-orig": []}}
        self.assertEqual(yt.pick_english_lang(info), ("en-orig", True))

    def test_auto_english_without_an_original(self):
        self.assertEqual(yt.pick_english_lang({"automatic_captions": {"en": []}}), ("en", True))

    def test_manual_beats_auto(self):
        info = {"subtitles": {"en-GB": []}, "automatic_captions": {"en-orig": []}}
        self.assertEqual(yt.pick_english_lang(info), ("en-GB", False))


if __name__ == "__main__":
    unittest.main()
