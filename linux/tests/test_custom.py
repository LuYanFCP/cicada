from __future__ import annotations

import os
import sys
import unittest
from pathlib import Path

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))

from test_providers import Base, Fake, reply  # noqa: E402

from cicada.core import aicheck, jsonfmt, providers  # noqa: E402
from cicada.core.ai import INVALID, NOTES, OK, TRANSLATE, AIError, Response, silence_wav  # noqa: E402
from cicada.core.support import Paths  # noqa: E402
from cicada.core.settings import AppSettings  # noqa: E402


def custom(**kw):
    kw.setdefault("aiCustomBase", "http://192.168.1.20:8000/v1")
    kw.setdefault("aiModels", {"custom": "qwen3:14b"})
    kw.setdefault("aiHearModels", {"custom": "qwen3-omni"})
    return dict(kw)


def answer(content="周五发布。", **message):
    m = {"content": content, **message}
    return Response(200, jsonfmt.write({"choices": [{"message": m, "finish_reason": "stop"}]}, pretty=False))


class Nearby(unittest.TestCase):
    def test_the_local_network_may_use_plain_http(self):
        for ok in ("http://192.168.1.20:8000/v1", "10.0.0.5:8000/v1", "http://172.20.1.1/v1", "http://100.101.102.103:8000/v1",
                   "http://169.254.3.4/v1", "http://gpu.local:30000/v1", "http://[fd12:3456::1]:8000/v1", "http://[::1]:8000/v1",
                   "http://[fe80::1]/v1", "http://localhost:11434/v1"):
            self.assertTrue((providers.custom_base(ok) or "").startswith("http://"), ok)
        for no in ("http://172.32.0.1/v1", "http://172.15.0.1/v1", "http://100.128.0.1/v1", "http://100.63.0.1/v1",
                   "http://8.8.8.8/v1", "http://192.169.1.1/v1", "http://gpu.example.com/v1", "http://10.0.0.5.evil.com/v1",
                   "http://10.0.0.256/v1", "http://[2001:db8::1]/v1"):
            self.assertIsNone(providers.custom_base(no), no)
        self.assertEqual("http://192.168.1.20:8000/v1/", providers.custom_base("192.168.1.20:8000/v1"))
        self.assertEqual("https://10.0.0.5.evil.com/v1/", providers.custom_base("10.0.0.5.evil.com/v1"))
        self.assertEqual("https://gpu.example.com/v1/", providers.custom_base("https://gpu.example.com/v1"))
        self.assertTrue(providers.is_nearby("http://192.168.1.20:8000/v1/"))
        self.assertFalse(providers.is_local("http://192.168.1.20:8000/v1/"))
        self.assertIsNone(providers.custom_base("  "))

    def test_a_nearby_service_needs_no_key(self):
        from cicada.core.ai import AIKey, AIClient
        s = AppSettings(aiProvider="custom", **custom())
        ai = AIClient(AIKey(path=os.path.join(HERE, "no-such-key")), Fake(lambda u, b: answer()), config=s.ai_config)
        self.assertEqual("", ai.current_key())
        s.aiCustomBase = "https://gpu.example.com/v1"
        self.assertIsNone(ai.current_key())


class Shape(unittest.TestCase):

    def test_a_thinking_model_is_seen_from_its_reply(self):
        def r(message, usage=None):
            root = {"choices": [{"message": message}]}
            if usage is not None:
                root["usage"] = usage
            return root
        self.assertFalse(providers.thought(r({"content": "周五发布。"})))
        self.assertTrue(providers.thought(r({"content": "周五发布。", "reasoning_content": "The user wants…"})))
        self.assertTrue(providers.thought(r({"content": "", "reasoning_content": "周五发布。"})))
        self.assertTrue(providers.thought(r({"content": "周五发布。", "reasoning": "hmm"})))
        self.assertTrue(providers.thought(r({"content": "<think>hmm</think>周五发布。"})))
        self.assertTrue(providers.thought(r({"content": "周五发布。"}, {"completion_tokens_details": {"reasoning_tokens": 212}})))
        self.assertFalse(providers.thought(r({"content": "周五发布。", "reasoning_content": "  "},
                                             {"completion_tokens_details": {"reasoning_tokens": 0}})))
        self.assertFalse(providers.thought({}))

    def test_a_slow_sentence_is_flagged(self):
        self.assertFalse(aicheck.Speed(0.4, False).slow)
        self.assertTrue(aicheck.Speed(0.4, True).slow)
        self.assertTrue(aicheck.Speed(3.0, False).slow)
        self.assertTrue(aicheck.Speed(6.4, False).slow)
        r = aicheck.AICheck()
        r.pass_up_to("hear", 1.0)
        r.translate = aicheck.Speed(4.2, True)
        self.assertTrue(r.slow)
        self.assertIn("4.2", r.slow_line())
        self.assertIn("思考", r.slow_line())
        self.assertIn("Google", r.slow_line())
        self.assertNotIn("Google", r.slow_line(google_off=True))
        self.assertIn("不等它了", r.slow_line(google_off=True))
        self.assertIn("思考", r.slow_line(google_off=True))
        r.translate = aicheck.Speed(3.5, False)
        self.assertNotIn("思考", r.slow_line())
        self.assertIn("不等它了", r.slow_line(google_off=True))
        self.assertNotIn("思考", r.slow_line(google_off=True))
        r.translate = aicheck.Speed(0.5, False)
        self.assertIsNone(r.slow_line())
        self.assertIn("translate=0.5s", r.summary())
        r = aicheck.AICheck()
        r.pass_up_to("text", 4.2)
        r.translate = aicheck.Speed(4.2, True)
        r.fail("hear", aicheck.DEAF)
        self.assertTrue(r.slow)
        r = aicheck.AICheck()
        r.translate = aicheck.Speed(4.2, True)
        r.fail("text", aicheck.NO_JSON)
        self.assertFalse(r.slow)

    def test_no_hear_model_yet_names_the_service(self):
        from cicada.core import problem
        r = aicheck.AICheck()
        r.fail("hear", aicheck.DEAF)
        self.assertEqual("这个服务 听不了声音。", r.message("这个服务", "10.0.2.2", "qwen3-8b", ""))
        self.assertEqual("这个服务 听不了声音。", problem.title(aicheck.DEAF, "这个服务", "qwen3-8b", ""))
        self.assertEqual("qwen3-omni 听不了声音。", r.message("这个服务", "10.0.2.2", "qwen3-8b", "qwen3-omni"))


class Check(Base):
    def test_the_check_translates_a_real_sentence(self):
        fake = Fake(lambda u, b: Response(404, "") if u.endswith("/models") else answer())
        ai, _ = self.client(fake, "custom", key=None, **custom())
        self.assertEqual(OK, ai.check())
        first = jsonfmt.parse_object(fake.sent[0][1])
        self.assertIn("We will ship the new version on Friday", first["messages"][0]["content"])
        self.assertEqual("Translate.", first["messages"][1]["content"])
        self.assertEqual(120, first["max_completion_tokens"])
        r = ai.check_result
        self.assertIsNotNone(r.translate)
        self.assertFalse(r.translate.thinks)
        self.assertFalse(r.slow)
        self.assertIn("translate=", r.summary())

    def test_a_thinking_model_is_slow(self):
        def respond(url, body):
            if url.endswith("/models"):
                return Response(404, "")
            return answer(reasoning_content="Let me think…")
        ai, _ = self.client(Fake(respond), "custom", key=None, **custom())
        ai.check()
        r = ai.check_result
        self.assertTrue(r.translate.thinks)
        self.assertTrue(r.slow)
        self.assertIn("思考", r.slow_line())

    def test_a_model_that_answers_json_without_json_mode_passes(self):
        def respond(url, body):
            if url.endswith("/models"):
                return Response(404, "")
            if "response_format" in body:
                return Response(400, '{"error":{"param":"response_format","code":"unsupported_parameter"}}')
            return answer('```json\n{"ok": true}\n```' if "JSON object" in body else "周五发布。")
        ai, _ = self.client(Fake(respond), "custom", key=None, **custom())
        ai.check()
        self.assertIsNone(ai.check_result.failure)
        fake = Fake(lambda u, b: Response(404, "") if u.endswith("/models") else Response(400, '{"error":{"param":"response_format","code":"unsupported_parameter"}}') if "response_format" in b else answer())
        ai, _ = self.client(fake, "custom", key=None, **custom())
        ai.check()
        self.assertEqual(("text", aicheck.NO_JSON, 400), ai.check_result.failure)

    def test_a_json_object_in_plain_text_counts_as_json(self):
        from cicada.core.ai import answers_json
        self.assertTrue(answers_json('{"ok": true}'))
        self.assertTrue(answers_json('```json\n{"ok": true}\n```'))
        self.assertFalse(answers_json("ok"))
        self.assertFalse(answers_json("} {"))
        self.assertFalse(answers_json(None))

    def test_bad_address_words_the_local_network(self):
        ai, _ = self.client(Fake(lambda u, b: answer()), "custom", key="sk-x", aiCustomBase="http://gpu.example.com/v1")
        ai.check()
        self.assertEqual(aicheck.BAD_ADDRESS, ai.check_result.reason)
        self.assertIn("局域网", ai.message())


class HearAddress(Base):
    def test_the_hear_address_falls_back_to_the_text_one(self):
        c = AppSettings(aiProvider="custom", **custom()).ai_config()
        self.assertEqual("http://192.168.1.20:8000/v1/", c.hear_url)
        self.assertFalse(c.own_hear_address)
        c = AppSettings(aiProvider="custom", **custom(aiCustomHearBase="192.168.1.30:8001/v1")).ai_config()
        self.assertEqual("http://192.168.1.30:8001/v1/", c.hear_url)
        self.assertEqual("http://192.168.1.20:8000/v1/", c.base)
        self.assertTrue(c.own_hear_address)
        c = AppSettings(aiProvider="custom", **custom(aiCustomHearBase="http://gpu.example.com/v1")).ai_config()
        self.assertIsNone(c.hear_url)
        z = AppSettings(aiProvider="zenmux", aiCustomHearBase="http://192.168.1.30/v1").ai_config()
        self.assertEqual(z.base, z.hear_url)

    def test_hear_calls_and_the_check_go_to_the_hear_address(self):
        def respond(url, body):
            if url.endswith("/models"):
                return Response(404, "")
            return answer("NONE" if "input_audio" in body else "周五发布。")
        fake = Fake(respond)
        ai, _ = self.client(fake, "custom", key=None, **custom(aiCustomHearBase="http://192.168.1.30:8001/v1"))
        self.assertEqual(OK, ai.check())
        audio = [u for u, b in fake.sent if "input_audio" in b]
        text = [u for u, b in fake.sent if "chat/completions" in u and "input_audio" not in b]
        self.assertEqual(["http://192.168.1.30:8001/v1/chat/completions"], audio)
        self.assertTrue(text and all(u.startswith("http://192.168.1.20:8000/v1/") for u in text))
        self.assertEqual("ok", ai.check_result["hear"].kind)
        ai.chat("x", "y", TRANSLATE, model="qwen3-omni", audio=silence_wav())
        self.assertEqual("http://192.168.1.30:8001/v1/chat/completions", fake.sent[-1][0])

    def test_an_unreachable_hear_address_leaves_text_working(self):
        def respond(url, body):
            if "192.168.1.30" in url:
                raise OSError("no route")
            return Response(404, "") if url.endswith("/models") else answer()
        ai, _ = self.client(Fake(respond), "custom", key=None, **custom(aiCustomHearBase="http://192.168.1.30:8001/v1"))
        self.assertEqual(OK, ai.check())
        r = ai.check_result
        self.assertEqual(("hear", aicheck.UNREACHABLE, None), r.failure)
        self.assertFalse(r.down)
        self.assertIn("192.168.1.30", ai.message())
        self.assertEqual("192.168.1.30", ai.hear_host)

    def test_an_invalid_hear_address_fails_the_hear_step(self):
        fake = Fake(lambda u, b: Response(404, "") if u.endswith("/models") else answer())
        ai, _ = self.client(fake, "custom", key=None, **custom(aiCustomHearBase="http://gpu.example.com/v1"))
        ai.check()
        self.assertEqual(("hear", aicheck.BAD_ADDRESS, None), ai.check_result.failure)
        self.assertFalse(any("input_audio" in b for _u, b in fake.sent))


class AuthFake(Fake):
    def __init__(self, respond):
        super().__init__(respond)
        self.auth = []

    def send(self, url, method, body, headers, timeout):
        self.auth.append(headers.get("Authorization"))
        return super().send(url, method, body, headers, timeout)


MAIN, NOTES_AT = "https://main.example/v1/", "https://notes.example/v1/"


class EndpointProtocol(Base):
    def test_retry_keeps_the_original_credential_destination(self):
        settings = AppSettings(aiCustomBase=MAIN)
        old = Path(Paths.key_file("custom"))
        old.write_text("fixture-original")
        c = settings.ai_config()
        target = Path(Paths.key_file(providers.key_slot(c, c.base)))
        target.mkdir()
        settings.migrate_keys()
        self.assertFalse(AppSettings.load().endpointKeysMigrated)
        self.assertTrue(old.is_file())
        settings.aiCustomBase = NOTES_AT
        settings.save()
        target.rmdir()
        retry = AppSettings.load()
        retry.migrate_keys()
        self.assertTrue(AppSettings.load().endpointKeysMigrated)
        self.assertFalse(old.exists())
        self.assertEqual("fixture-original", target.read_text())
        self.assertEqual(0o600, target.stat().st_mode & 0o777)
        current = retry.ai_config()
        self.assertFalse(Path(Paths.key_file(providers.key_slot(current, current.base))).exists())

    def test_speech_and_chat_use_their_own_origins(self):
        from cicada.core.ai import StreamResponse
        fake = AuthFake(lambda u, b: answer())
        streamed = []

        def stream(url, body, headers, timeout):
            streamed.append((url, jsonfmt.parse_object(body), headers.get("Authorization")))
            return StreamResponse(200, iter([b"fixture"]))
        fake.stream = stream
        ai, s = self.client(fake, "custom", key="fixture-text", aiCustomBase=MAIN, aiCustomVoiceBase=NOTES_AT,
                            aiModels={"custom": "text"}, aiVoiceModels={"custom": "speech"}, aiCustomVoice="voice-id")
        c = s.ai_config()
        self.assertFalse(ai.speaks)
        with self.assertRaises(AIError):
            list(ai.speech("hello"))
        self.assertEqual([], streamed)
        self.assertTrue(ai.save_endpoint_key(c, c.voice_base, "fixture-voice"))
        self.assertTrue(ai.speaks)
        self.assertEqual([b"fixture"], list(ai.speech("hello")))
        self.assertEqual([(NOTES_AT + "audio/speech", {"model": "speech", "voice": "voice-id", "input": "hello",
                                                       "response_format": "pcm"}, "Bearer fixture-voice")], streamed)
        ai.chat("hi", "translate", TRANSLATE)
        self.assertEqual(["Bearer fixture-text"], fake.auth)
        s.aiCustomVoiceBase = "https://notes.example:8443/v1"
        self.assertFalse(ai.speaks)

    def test_token_limit_fallback_requires_an_explicit_parameter_error(self):
        def respond(url, raw):
            body = jsonfmt.parse_object(raw)
            if body["model"] == "old" and "max_completion_tokens" in body:
                return Response(400, '{"error":{"code":"unsupported_parameter","param":"max_completion_tokens"}}')
            if body["model"] == "missing":
                return Response(400, '{"error":{"message":"unknown model"}}')
            return answer()
        fake = Fake(respond)
        ai, _ = self.client(fake, "custom", key="fixture", aiCustomBase=MAIN)
        for model in ("modern", "old", "old"):
            self.assertEqual("周五发布。", ai.chat("x", "y", TRANSLATE, model=model))
        with self.assertRaises(AIError):
            ai.chat("x", "y", NOTES, model="missing", json=True)
        seen = [jsonfmt.parse_object(raw) for _, raw in fake.sent]
        self.assertEqual(["modern", "old", "old", "old", "missing"], [body["model"] for body in seen])
        self.assertEqual([True, True, False, False, True], ["max_completion_tokens" in body for body in seen])
        self.assertTrue(all(("max_tokens" in body) != ("max_completion_tokens" in body) for body in seen))


class NotesApart(Base):
    def notes_client(self, fake, own: bool, **kw):
        kw.setdefault("aiCustomNotesBase", NOTES_AT if own else "")
        s = dict(aiCustomBase=MAIN, aiModels={"custom": "mt", "custom.notes": "big"}, aiHearModels={"custom": "omni"},
                 aiCustomNotesOwn=own, **kw)
        return self.client(fake, "custom", key="sk-main-1111111111", **s)

    def test_notes_go_to_their_model_and_server_translation_stays(self):
        fake = AuthFake(lambda u, b: answer("{}"))
        ai, _ = self.notes_client(fake, own=True)
        ai.notes_key_file.save("sk-notes-222222222")
        ai.chat("x", "Notes.", NOTES, json=True)
        ai.chat("y", "Translate.", TRANSLATE)
        self.assertEqual(["big", "mt"], [jsonfmt.parse_object(b)["model"] for _u, b in fake.sent])
        self.assertEqual([NOTES_AT + "chat/completions", MAIN + "chat/completions"], [u for u, _b in fake.sent])
        self.assertEqual(["Bearer sk-notes-222222222", "Bearer sk-main-1111111111"], fake.auth)
        path = ai.notes_key_file.path
        self.assertEqual(0o600, os.stat(path).st_mode & 0o777)
        ai.chat("z", "Hear.", NOTES, model="omni", audio=silence_wav())
        self.assertEqual(MAIN + "chat/completions", fake.sent[-1][0])
        self.assertEqual("Bearer sk-main-1111111111", fake.auth[-1])

    def test_notes_without_their_own_key_use_the_translation_key(self):
        fake = AuthFake(lambda u, b: answer("{}"))
        ai, _ = self.notes_client(fake, own=True)
        self.assertFalse(ai.notes_has_own_key)
        with self.assertRaises(AIError):
            ai.chat("x", "Notes.", NOTES)
        self.assertEqual([], fake.auth)
        same, _ = self.notes_client(fake, own=False)
        same.notes_key_file.save("sk-notes-222222222")
        self.assertFalse(same.notes_has_own_key)
        same.chat("x", "Notes.", NOTES)
        self.assertTrue(fake.sent[-1][0].startswith(MAIN))
        self.assertEqual("Bearer sk-main-1111111111", fake.auth[-1])
        self.assertEqual("big", jsonfmt.parse_object(fake.sent[-1][1])["model"])

    def test_a_refused_notes_key_leaves_translation_working(self):
        fake = AuthFake(lambda u, b: Response(401, "{}") if '"big"' in b else answer("好"))
        ai, _ = self.notes_client(fake, own=True)
        ai.notes_key_file.save("fixture-refused")
        with self.assertRaises(AIError) as e:
            ai.chat("x", "Notes.", NOTES)
        self.assertEqual(AIError.INVALID_KEY, e.exception.kind)
        self.assertNotEqual(INVALID, ai.key_state)
        self.assertEqual("好", ai.chat("y", "Translate.", TRANSLATE))
        r = ai.check_result
        self.assertEqual(aicheck.INVALID_KEY, r.notes.reason)
        self.assertIsNone(r.failure)
        sent = len(fake.sent)
        with self.assertRaises(AIError):
            ai.chat("x", "Notes.", NOTES)
        self.assertEqual(sent, len(fake.sent))
        fake.respond = lambda u, b: Response(401, "{}")
        with self.assertRaises(AIError):
            ai.chat("y", "Translate.", TRANSLATE)
        self.assertEqual(INVALID, ai.key_state)

    def test_notes_fall_back_to_translation_until_set(self):
        plain = providers.AIConfig(providers.CUSTOM, MAIN, "mt", "h")
        self.assertFalse(plain.notes_apart)
        self.assertEqual(plain, plain.for_notes)
        model = providers.AIConfig(providers.CUSTOM, MAIN, "mt", "h", notes_model="big")
        self.assertTrue(model.notes_apart)
        self.assertEqual(("big", MAIN), (model.for_notes.text_model, model.for_notes.base))
        ai = providers.AIConfig(providers.OPENROUTER, providers.OPENROUTER.base, "x", "h", notes_model="big")
        self.assertFalse(ai.notes_apart)
        self.assertEqual("x", ai.for_notes.text_model)
        c = AppSettings(aiProvider="custom", aiCustomBase=MAIN, aiModels={"custom": "mt", "custom.notes": " mt "}).ai_config()
        self.assertFalse(c.notes_apart)
        c = AppSettings(aiProvider="custom", aiCustomBase=MAIN, aiModels={"custom": "mt"}, aiCustomNotesOwn=True,
                        aiCustomNotesBase="main.example/v1").ai_config()
        self.assertIsNone(c.notes_base)
        self.assertTrue(c.notes_apart)
        s = AppSettings(aiProvider="custom", aiCustomBase=MAIN, aiModels={"custom": "mt"}, aiCustomNotesOwn=False,
                        aiCustomNotesBase=NOTES_AT)
        self.assertFalse(s.ai_config().notes_apart)
        self.assertEqual(NOTES_AT, s.aiCustomNotesBase)
        s.aiCustomNotesOwn = True
        self.assertEqual(NOTES_AT, s.ai_config().for_notes.base)
        s.aiCustomNotesBase = "http://notes.example/v1"
        c = s.ai_config()
        self.assertTrue(c.notes_bad_address)
        self.assertEqual(MAIN, c.for_notes.base)

    def test_settings_keep_notes_across_a_restart(self):
        s = AppSettings(aiProvider="custom", aiCustomNotesOwn=True, aiCustomNotesBase=NOTES_AT,
                        aiModels={"custom": "mt", "custom.notes": "big"})
        s.save()
        back = AppSettings.load()
        self.assertTrue(back.aiCustomNotesOwn)
        self.assertEqual(NOTES_AT, back.aiCustomNotesBase)
        self.assertEqual("big", back.aiModels["custom.notes"])

    def test_a_429_at_the_notes_server_does_not_hold_translation(self):
        ai, _ = self.notes_client(AuthFake(lambda u, b: answer()), own=True)
        ai._rate_limited(10.0, None, base=NOTES_AT)
        self.assertEqual("周五发布。", ai.chat("y", "Translate.", TRANSLATE))
        with self.assertRaises(AIError) as e:
            ai._acquire(TRANSLATE, fail_if_paused=True, base=NOTES_AT)
        self.assertEqual(AIError.RATE_LIMITED, e.exception.kind)

    def test_the_check_tests_notes_on_their_side(self):
        listed = {"data": [{"id": "big"}, {"id": "bigger"}]}

        def respond(url, body):
            if url.endswith("/models"):
                return Response(200, jsonfmt.write(listed)) if url.startswith(NOTES_AT) else Response(404, "")
            if url.startswith(NOTES_AT):
                return Response(401, "{}")
            return answer("NONE" if "input_audio" in body else "周五发布。")
        fake = AuthFake(respond)
        ai, _ = self.notes_client(fake, own=True)
        ai.notes_key_file.save("fixture-refused")
        self.assertEqual(OK, ai.check())
        r = ai.check_result
        self.assertIsNone(r.failure)
        self.assertTrue(r.passed)
        self.assertEqual(aicheck.FAIL, r.notes.kind)
        self.assertTrue(r.notes_failed)
        self.assertIn("notes=fail(invalidKey)", r.summary())
        main_json = [b for u, b in fake.sent if u.startswith(MAIN) and "json_object" in b]
        self.assertEqual([], main_json)
        self.assertIn("不认上面的 key", r.notes_line("notes.example", "big", shared_key=True))
        self.assertIn("key 无效", r.notes_line("notes.example", "big", shared_key=False))
        self.assertEqual(["big", "bigger"], ai.notes_catalog)
        fake.respond = lambda u, b: (Response(404, "") if u.endswith("/models") else
                                     answer('{"ok": true}' if "JSON object" in b else "周五发布。"))
        ai.notes_key_file.save("sk-notes-222222222")
        ai.key_changed()
        self.assertEqual(OK, ai.check())
        self.assertEqual(aicheck.OK, ai.check_result.notes.kind)
        self.assertIsNone(ai.check_result.notes_line("notes.example", "big", True))
        notes_req = [a for (u, _b), a in zip(fake.sent, fake.auth) if u.startswith(NOTES_AT) and "chat" in u]
        self.assertEqual(["Bearer sk-notes-222222222"], notes_req[-1:])

    def test_a_bad_notes_address_fails_only_notes(self):
        fake = AuthFake(lambda u, b: Response(404, "") if u.endswith("/models") else answer())
        ai, _ = self.notes_client(fake, own=True, aiCustomNotesBase="http://notes.example/v1")
        self.assertEqual(OK, ai.check())
        self.assertEqual(aicheck.BAD_ADDRESS, ai.check_result.notes.reason)
        self.assertIn("局域网", ai.check_result.notes_line("x", "big", True))
        self.assertFalse(any("notes.example" in u for u, _b in fake.sent))


class StubAI:
    def __init__(self, answer=None):
        self.usable = True
        self.answer = answer
        self.asked = []
        self.check_result = aicheck.AICheck()

    def chat(self, prompt, user, priority, **kw):
        self.asked.append(prompt)
        if self.answer is None:
            raise AIError("unreachable")
        return self.answer


GOOGLE = Response(200, '[[["周五发布。","We ship on Friday",null,null,1]]]')


class GoogleOff(unittest.TestCase):
    def translator(self, ai, google=GOOGLE):
        from cicada.core.translator import Translator
        fake = Fake(lambda u, b: google)
        return Translator(ai, transport=fake), fake

    def test_partial_lines_show_the_original_without_asking_anyone(self):
        from cicada.core.translator import Translator
        ai = StubAI("周五发布。")
        t, fake = self.translator(ai)
        t.google_off = True
        for _ in range(3):
            self.assertIsNone(t.translate("We ship on Friday", "en", "zh-CN", Translator.DRAFT))
        self.assertEqual([], fake.sent)
        self.assertEqual([], ai.asked)
        self.assertFalse(t.sentences_untranslated)

    def test_finished_sentences_go_to_the_service_only(self):
        from cicada.core.translator import Translator
        ai = StubAI("周五发布。")
        t, fake = self.translator(ai)
        t.google_off = True
        self.assertEqual("周五发布。", t.translate("We ship on Friday", "en", "zh-CN", Translator.SENTENCE))
        self.assertFalse(t.sentences_untranslated)
        ai.answer = None
        self.assertIsNone(t.translate("We ship on Friday", "en", "zh-CN", Translator.SENTENCE))
        self.assertTrue(t.sentences_untranslated)
        self.assertEqual([], fake.sent)

    def test_off_google_still_stands_in(self):
        from cicada.core.translator import Translator
        t, fake = self.translator(StubAI(None))
        self.assertEqual("周五发布。", t.translate("We ship on Friday", "en", "zh-CN", Translator.SENTENCE))
        self.assertEqual("周五发布。", t.translate("We ship on Friday", "en", "zh-CN", Translator.DRAFT))
        self.assertEqual(2, len(fake.sent))

    def test_flipping_it_clears_a_stale_google_backoff(self):
        from cicada.core.translator import Translator
        t, fake = self.translator(StubAI(None), google=Response(429, ""))
        self.assertIsNone(t.translate("Hello", "en", "zh-CN", Translator.DRAFT))
        self.assertGreater(t._google_backoff_until, 0)
        t.google_off = True
        self.assertEqual(0.0, t._google_backoff_until)
        t.translate("Hello", "en", "zh-CN", Translator.SENTENCE)
        self.assertTrue(t.sentences_untranslated)
        t.google_off = False
        self.assertFalse(t.sentences_untranslated)
        fake.respond = lambda u, b: GOOGLE
        self.assertEqual("周五发布。", t.translate("Hello", "en", "zh-CN", Translator.DRAFT))

    def test_only_with_the_custom_service(self):
        s = AppSettings(aiProvider="custom", aiCustomOnly=True, **custom())
        self.assertTrue(s.google_off)
        s.aiProvider = "ling"
        self.assertFalse(s.google_off)
        self.assertTrue(s.aiCustomOnly)
        self.assertFalse(AppSettings(aiProvider="custom", **custom()).google_off)

    def test_the_footnote_names_one_host_only_when_every_use_shares_it(self):
        s = AppSettings(aiProvider="custom", **custom())
        self.assertEqual("192.168.1.20", providers.only_host(s.ai_config()))
        s.aiCustomHearBase = "http://192.168.1.30:8000/v1"
        self.assertIsNone(providers.only_host(s.ai_config()))
        s.aiCustomHearBase = ""
        s.aiVoiceModels = {"custom": "qwen3-tts"}
        s.aiCustomVoiceBase = "http://192.168.1.40:8000/v1"
        self.assertIsNone(providers.only_host(s.ai_config()))


if __name__ == "__main__":
    unittest.main()
