from __future__ import annotations

import base64
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

from cicada.core import jsonfmt, providers, voices  # noqa: E402
from cicada.core.ai import (INVALID, NONE, OK, TRANSLATE, AIKey, AIClient, AIError, Response,  # noqa: E402
                              StreamResponse)
from cicada.core.listen import problem  # noqa: E402
from cicada.core.settings import AppSettings  # noqa: E402
from cicada.core.support import Paths  # noqa: E402
from cicada.core.translator import Translator, is_noise  # noqa: E402


class Fake:
    def __init__(self, respond, speech=None):
        self.respond = respond
        self.speech = speech
        self.sent = []
        self.streamed = []

    def send(self, url, method, body, headers, timeout):
        self.sent.append((url, body or ""))
        return self.respond(url, body or "")

    def stream(self, url, body, headers, timeout):
        self.streamed.append((url, body))
        return self.speech(url, body)


def reply(content, finish="stop"):
    choice = {"message": {"content": content}}
    if finish is not None:
        choice["finish_reason"] = finish
    return Response(200, jsonfmt.write({"choices": [choice]}, pretty=False))


class Base(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp(prefix="cicada-providers-")
        Paths.home_override = self.home
        Paths.log_override = os.path.join(self.home, "debug.log")
        AIClient.spacing = 0.0

    def tearDown(self):
        AIClient.spacing = None
        Paths.home_override = None
        Paths.log_override = None

    def client(self, fake, provider="zenmux", key="sk-test-0000000000", **kw):
        s = AppSettings(aiProvider=provider, **kw)
        k = AIKey(service=lambda: providers.key_slot(s.ai_config(), s.ai_config().base))
        if key:
            k.save(key)
        return AIClient(k, fake, config=s.ai_config), s


class Table(Base):
    def test_defaults_are_the_recommended_models(self):
        self.assertIsNone(AppSettings().ai_config().base)
        self.assertIsNone(AppSettings(aiProvider="ling").ai_config().base)
        c = AppSettings(aiProvider="zenmux").ai_config()
        self.assertEqual(("https://zenmux.ai/api/v1/", "qwen/qwen3.8-flash"), (c.base, c.text_model))

    def test_chosen_models_and_a_custom_service(self):
        s = AppSettings(aiProvider="openrouter", aiHearModels={"openrouter": "google/gemini-3.1-flash-lite"})
        self.assertEqual("google/gemini-3.1-flash-lite", s.ai_config().hear_model)
        s = AppSettings(aiProvider="custom", aiCustomBase="localhost:11434/v1", aiModels={"custom": "qwen3:14b"})
        c = s.ai_config()
        self.assertEqual("http://localhost:11434/v1/", c.base)
        self.assertEqual("", c.hear_model)
        self.assertFalse(c.has_voices)
        s.aiVoiceModels["custom"], s.aiCustomVoice = "kokoro", "af_heart"
        self.assertEqual(("kokoro", "http://localhost:11434/v1/"), (s.ai_config().voice_model, s.ai_config().voice_base))
        self.assertEqual(["af_heart"], [v.id for v in s.ai_config().voices])

    def test_custom_address(self):
        self.assertEqual("https://api.example.com/v1/", providers.custom_base("api.example.com/v1"))
        self.assertEqual("http://127.0.0.1:1234/v1/", providers.custom_base("127.0.0.1:1234/v1"))
        self.assertIsNone(providers.custom_base("http://api.example.com/v1"))
        self.assertIsNone(providers.custom_base(" "))

    def test_settings_keep_the_service_across_a_restart(self):
        s = AppSettings(aiProvider="zenmux", aiHearModels={"zenmux": "bytedance/doubao-seed-2.0-mini"})
        s.save()
        back = AppSettings.load()
        self.assertEqual("zenmux", back.aiProvider)
        self.assertEqual("bytedance/doubao-seed-2.0-mini", back.ai_config().hear_model)



    def test_catalog_lists_chat_models_and_those_that_hear(self):
        data = {"data": [
            {"id": "qwen/qwen3.8-omni-flash", "input_modalities": ["text", "image", "audio", "video"], "output_modalities": ["text"]},
            {"id": "x/asr-only", "input_modalities": ["audio"], "output_modalities": ["text"]},
            {"id": "x/text-model", "architecture": {"input_modalities": ["text"], "output_modalities": ["text"]}},
            {"id": "x/tts", "input_modalities": ["text"], "output_modalities": ["audio"]},
            {"id": "x/embed-1"},
            {"id": "google/gemini-3.1-flash-lite:batch", "input_modalities": ["audio", "text"], "output_modalities": ["text"]},
        ]}
        self.assertEqual(["rec/one", "qwen/qwen3.8-omni-flash"], providers.catalog(data, ["rec/one"], hears=True))
        self.assertEqual(["qwen/qwen3.8-omni-flash", "x/text-model"], providers.catalog(data, [], hears=False))


class Keys(Base):
    def test_one_file_per_service_0600(self):
        s = AppSettings(aiProvider="custom", aiCustomBase="https://one.example/v1")
        k = AIKey(service=lambda: providers.key_slot(s.ai_config(), s.ai_config().base))
        self.assertTrue(k.save("first-token"))
        self.assertEqual(0o600, os.stat(k.path).st_mode & 0o777)
        for url in ("https://two.example/v1", "https://one.example:444/v1"):
            s.aiCustomBase = url
            self.assertIsNone(k.read())
        s.aiCustomBase = "https://one.example:443/prefix/v1"
        self.assertEqual("first-token", k.read())

    def test_a_local_custom_service_needs_no_key(self):
        ai, s = self.client(Fake(lambda u, b: reply("ok")), "custom", key=None, aiCustomBase="localhost:11434/v1",
                              aiModels={"custom": "qwen3:14b"})
        self.assertEqual("", ai.current_key())
        self.assertTrue(ai.has_key)
        s.aiCustomBase = "https://api.example.com/v1"
        self.assertFalse(ai.has_key)


class Client(Base):
    def test_custom_chat_uses_plain_openai_audio_and_fields(self):
        fake = Fake(lambda url, body: reply("ok", finish=None))
        ai, _ = self.client(fake, "custom", aiCustomBase="https://example.test/prefix/v1", aiModels={"custom": "manual"})
        self.assertEqual("ok", ai.chat("context", "listen", TRANSLATE, audio=b"abc", model="qwen-audio"))
        url, data = fake.sent[0]
        body = jsonfmt.parse(data)
        self.assertEqual("https://example.test/prefix/v1/chat/completions", url)
        self.assertEqual({"type": "input_audio", "input_audio": {"format": "wav", "data": "YWJj"}},
                         body["messages"][1]["content"][0])
        self.assertFalse({"thinking", "reasoning", "chat_template_kwargs"}.intersection(body))

    def test_requests_go_to_the_service_in_its_shape(self):
        fake = Fake(lambda u, b: reply("LANG: en\nORIGINAL: Hi.\nTRANSLATION: 嗨。", finish=None))
        ai, _ = self.client(fake)
        r = ai.chat("c", "i", TRANSLATE, model="qwen/qwen3.8-omni-flash", audio=bytes([1]))
        self.assertIn("ORIGINAL: Hi.", r)
        url, body = fake.sent[0]
        self.assertEqual("https://zenmux.ai/api/v1/chat/completions", url)
        b = jsonfmt.parse(body)
        self.assertNotIn("reasoning", b)
        self.assertNotIn("thinking", b)
        self.assertEqual("input_audio", b["messages"][1]["content"][0]["type"])
        ai.chat("c", "i", TRANSLATE)
        self.assertEqual("qwen/qwen3.8-flash", jsonfmt.parse(fake.sent[1][1])["model"])


    def test_check_finds_a_hear_model_that_refuses_audio(self):
        def respond(url, body):
            if url.endswith("models"):
                return Response(200, jsonfmt.write({"data": [{"id": "a/b", "input_modalities": ["text"], "output_modalities": ["text"]},
                                                              {"id": "qwen/qwen3.8-flash"}]}))
            return Response(400, "{}") if "input_audio" in body else reply("OK")
        ai, s = self.client(Fake(respond), aiHearModels={"zenmux": "x/text-only"})
        self.assertEqual(OK, ai.check())
        self.assertFalse(ai.hears)
        self.assertFalse(ai.can_hear)
        self.assertTrue(ai.usable)
        self.assertIn("a/b", ai.text_catalog)
        s.aiHearModels.clear()
        ai.key_changed()
        self.assertIsNone(ai.hears)

    def test_check_says_why(self):
        ai, _ = self.client(Fake(lambda u, b: Response(401, "")))
        self.assertEqual(INVALID, ai.check())
        ai, _ = self.client(Fake(lambda u, b: Response(404, "")))
        ai.check()
        self.assertEqual(("text", "noModel", 404), ai.check_result.failure)
        ai, _ = self.client(Fake(lambda u, b: Response(200, "")), "openrouter", key=None)
        self.assertEqual(NONE, ai.key_state)

    def test_speech_from_each_service(self):
        fake = Fake(lambda url, body: reply("ok"), lambda url, body: StreamResponse(200, iter([b"ab"])))
        ai, _ = self.client(fake)
        self.assertEqual([b"ab"], list(ai.speech("Hello", voice="Puck")))
        url, body = fake.streamed[0]
        self.assertEqual("https://zenmux.ai/api/v1/audio/speech", url)
        self.assertEqual({"model": "google/gemini-3.8-flash-tts", "voice": "Puck", "input": "Hello", "response_format": "pcm"},
                         jsonfmt.parse(body))

    def test_no_voice_model_no_speech(self):
        ai, _ = self.client(Fake(lambda u, b: reply("ok")), "custom", aiCustomBase="https://x.example/v1", aiModels={"custom": "m"})
        self.assertFalse(ai.speaks)
        with self.assertRaises(AIError):
            list(ai.speech("Hi"))

    def test_hearing_uses_the_hear_model(self):
        fake = Fake(lambda u, b: reply("LANG: en\nORIGINAL: We ship on Friday.\nTRANSLATION: 我们周五发布。"))
        ai, _ = self.client(fake, aiHearModels={"zenmux": "bytedance/doubao-seed-2.0-mini"})
        heard = Translator(ai).hear(b"RIFF" + bytes(40) + bytes(32000), "zh-CN", None)
        self.assertEqual("我们周五发布。", heard.translation)
        self.assertEqual("bytedance/doubao-seed-2.0-mini", jsonfmt.parse(fake.sent[0][1])["model"])


class Words(Base):
    def test_voices_follow_the_service(self):
        config = AppSettings(aiProvider="zenmux").ai_config()
        self.assertEqual(["Kore", "Aoede", "Charon", "Puck"], [v for v, _n, _t in voices.voices("ja", config)])
        self.assertIsNone(voices.default_voice("en", AppSettings().ai_config()))

    def test_problems_name_the_service(self):
        self.assertEqual("key", problem(AIError(AIError.HTTP, 400), "ZenMux")[0])
        self.assertIn("ZenMux", problem(AIError(AIError.NETWORK), "ZenMux")[1])
        self.assertEqual(("busy", "ZenMux 暂时出错（HTTP 502），稍后再试。"), problem(AIError(AIError.HTTP, 502), "ZenMux"))
        from cicada.core import strings
        res = [os.path.join(os.path.dirname(__file__), "..", "..", "Resources")]
        strings.load("en", res)
        try:
            self.assertEqual("Other (OpenAI-compatible) has a temporary error (HTTP 502). Try again shortly.",
                             problem(AIError(AIError.HTTP, 502), "其他（兼容 OpenAI）")[1])
        finally:
            strings.load("zh-Hans", res)

    def test_final_notes_keep_retrying_for_about_a_minute(self):
        from cicada.core.ai import NOTES, retry_waits
        self.assertEqual([], retry_waits(TRANSLATE))
        self.assertEqual([1, 2, 4, 8], retry_waits(TRANSLATE, audio=True))
        from cicada.core.ai import SPEAK
        self.assertEqual([1], retry_waits(SPEAK, audio=True))
        self.assertEqual([1, 2, 4], retry_waits(NOTES))
        self.assertTrue(50 <= sum(retry_waits(NOTES, patient=True)) <= 70)

    def test_a_clock_is_not_speech(self):
        for made_up in ("00:00", "00:00.", "1:02:03"):
            self.assertTrue(is_noise(made_up, 1.2), made_up)
        for said in ("Hello.", "3 点", "15%", "好的"):
            self.assertFalse(is_noise(said, 1.2), said)


if __name__ == "__main__":
    unittest.main()
