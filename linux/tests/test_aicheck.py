from __future__ import annotations

import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))

from test_providers import Base, Fake, reply  # noqa: E402

from cicada.core import aicheck, jsonfmt, proxy  # noqa: E402
from cicada.core.aicheck import AICheck, State  # noqa: E402
from cicada.core.ai import INVALID, OK, TRANSLATE, UNREACHABLE, AIError, Response, silence_wav  # noqa: E402

MODELS = {"data": [
    {"id": "inclusionai/ling-3.0-flash", "input_modalities": ["text"], "output_modalities": ["text"]},
    {"id": "qwen/qwen3.8-flash", "input_modalities": ["text"], "output_modalities": ["text"]},
    {"id": "qwen/qwen3.8-omni-flash", "input_modalities": ["text", "audio"], "output_modalities": ["text"]},
    {"id": "x/text-only", "input_modalities": ["text"], "output_modalities": ["text"]}]}


def kinds(r: AICheck) -> list:
    return [r[s].kind for s in aicheck.STEPS]


class Rules(unittest.TestCase):
    def test_classify(self):
        c = aicheck.classify
        self.assertEqual(("reach", "unreachable", None), c(AIError(AIError.NETWORK), "text"))
        self.assertEqual(("reach", "unreachable", None), c(AIError(AIError.TIMEOUT), "hear", True))
        self.assertEqual(("key", "invalidKey", None), c(AIError(AIError.INVALID_KEY), "text"))
        self.assertEqual(("text", "busy", None), c(AIError(AIError.RATE_LIMITED), "text"))
        self.assertEqual(("hear", "busy", None), c(AIError(AIError.RATE_LIMITED), "hear", True))
        self.assertEqual(("key", "noCredit", 402), c(AIError(AIError.HTTP, 402), "text"))
        self.assertEqual(("text", "noModel", 404), c(AIError(AIError.HTTP, 404), "text"))
        self.assertEqual(("key", "serverError", 400), c(AIError(AIError.HTTP, 400), "key"))
        self.assertEqual(("text", "serverError", 503), c(AIError(AIError.HTTP, 503), "text"))
        for code in (400, 404, 415, 422):
            self.assertEqual(("hear", "deaf", code), c(AIError(AIError.HTTP, code), "hear", True))
        self.assertEqual(("hear", "serverError", 500), c(AIError(AIError.HTTP, 500), "hear", True))
        for kind in (AIError.NO_KEY, AIError.PARSE):
            self.assertIsNone(c(AIError(kind), "text"))

    def test_a_failed_step_skips_the_rest(self):
        r = AICheck()
        r.fail("key", "invalidKey")
        self.assertEqual(["ok", "fail", "skipped", "skipped"], kinds(r))
        self.assertEqual(("key", "invalidKey", None), r.failure)
        r = AICheck()
        r.fail("key", "mgmtKey", reached=False)
        self.assertEqual(["untested", "fail", "skipped", "skipped"], kinds(r))

    def test_passing_clears_a_failure_and_reopens_skipped_steps(self):
        r = AICheck()
        r.fail("reach", "unreachable")
        r.proxy = ("none",)
        r.pass_up_to("text", 1.5)
        self.assertEqual(["ok", "ok", "ok", "untested"], kinds(r))
        self.assertEqual(1.5, r["text"].seconds)
        self.assertIsNone(r.proxy)
        self.assertIsNone(r.failure)

    def test_busy_passes_and_needs_nobody(self):
        r = AICheck()
        r.pass_up_to("key", None)
        r["text"] = State(aicheck.BUSY_STATE)
        r.at = 1.0
        self.assertTrue(r.passed)
        self.assertTrue(r.busy)
        self.assertFalse(r.needs_user)
        self.assertIn("很忙", r.message("ZenMux", "zenmux.ai", "m", "h"))
        r.fail("text", "serverError", 503)
        self.assertFalse(r.needs_user)
        r.fail("hear", "deaf", 400)
        self.assertTrue(r.needs_user)
        self.assertFalse(r.down)

    def test_not_passed_until_a_result(self):
        r = AICheck()
        self.assertFalse(r.passed)
        r["reach"] = State(aicheck.RUNNING)
        r.at = 1.0
        self.assertFalse(r.passed)

    def test_key_prefixes(self):
        self.assertEqual(("openrouter", False), aicheck.owner("sk-or-v1-abc"))
        self.assertEqual(("zenmux", False), aicheck.owner(" sk-payg-abc\n"))
        self.assertEqual(("zenmux", True), aicheck.owner("sk-mgmt-abc"))
        self.assertIsNone(aicheck.owner("sk-abc"))


    def test_listed_models(self):
        every, hear = aicheck.listed(jsonfmt.write(MODELS))
        self.assertIn("x/text-only", every)
        self.assertEqual({"qwen/qwen3.8-omni-flash"}, hear)
        _, hear = aicheck.listed({"data": [{"id": "a", "architecture": {"input_modalities": ["audio", "text"]}}]})
        self.assertEqual({"a"}, hear)
        every, hear = aicheck.listed({"data": [{"id": "a"}]})
        self.assertEqual({"a"}, every)
        self.assertIsNone(hear)
        self.assertEqual((None, None), aicheck.listed("not json"))

    def test_messages(self):
        r = AICheck()
        r.fail("reach", "unreachable")
        self.assertEqual("这台电脑访问不到 zenmux.ai。", r.message("ZenMux", "zenmux.ai", "m", "h"))
        r = AICheck()
        r.fail("text", "noModel", 404)
        self.assertEqual("ZenMux 上找不到 x/y 这个模型。", r.message("ZenMux", "zenmux.ai", "x/y", "h"))
        r = AICheck()
        r.pass_up_to("text", 1.0)
        r.fail("hear", "deaf", 400)
        self.assertEqual("x/text-only 听不了声音。", r.message("ZenMux", "zenmux.ai", "m", "x/text-only"))
        r = AICheck()
        r.fail("text", "serverError", 502)
        self.assertEqual("ZenMux 暂时出错（HTTP 502），稍后再试。", r.message("ZenMux", "zenmux.ai", "m", "h"))

    def test_summary(self):
        r = AICheck()
        r.pass_up_to("text", 1.25)
        r.fail("hear", "deaf", 400)
        self.assertEqual("reach=ok key=ok text=ok(1.2s) hear=fail(deaf 400)", r.summary())

    def test_every_simulated_reason(self):
        for reason in aicheck.REASONS:
            r = aicheck.simulated(reason)
            if reason == "busy":
                self.assertTrue(r.busy)
            else:
                self.assertEqual(reason, r.reason)
        self.assertIsNone(aicheck.simulated("lowBalance").failure)


class ProxyHint(unittest.TestCase):
    def test_cases(self):
        nothing = lambda: ""  # noqa: E731
        up, down = (lambda h, p: True), (lambda h, p: False)  # noqa: E731
        gnome = ("org.gnome.system.proxy mode '%s'\norg.gnome.system.proxy.https host '10.0.2.2'\n"
                 "org.gnome.system.proxy.https port 7890\n")
        self.assertEqual(("system",), proxy.hint({"https_proxy": "http://10.0.2.2:7890"}, nothing, lambda p: False, up))
        self.assertEqual(("system",), proxy.hint({}, lambda: gnome % "manual", lambda p: False, up))
        self.assertEqual(("dead", "10.0.2.2:7890"), proxy.hint({}, lambda: gnome % "manual", lambda p: True, down))
        self.assertEqual(("pac",), proxy.hint({}, lambda: gnome % "auto", lambda p: False, up))
        self.assertEqual(("app", 7897), proxy.hint({}, lambda: gnome % "none", lambda p: p == 7897, up))
        self.assertEqual(("none",), proxy.hint({"https_proxy": " "}, nothing, lambda p: False, up))
        self.assertEqual(("dead", "127.0.0.1:1"), proxy.hint({"all_proxy": "socks5://127.0.0.1:1"}, nothing, lambda p: False, down))

    def test_words(self):
        r = AICheck()
        r.fail("reach", "unreachable")
        for hint, words in ((("system",), "开了代理也连不上：换一个节点，或检查代理软件是否放过 zenmux.ai。"),
                            (("app", 7890), "代理软件在运行（端口 7890），但没开系统代理。在代理软件里打开“系统代理”。"),
                            (("none",), "这台电脑没开代理。在国内通常要开代理才能用 ZenMux。"),
                            (("dead", "10.0.2.2:7890"), "代理 10.0.2.2:7890 没有回应。打开代理软件，或在 设置 › 网络 › 网络代理 里改正。"),
                            (("pac",), "系统代理设成了“自动”，Thoth 用不了。在 设置 › 网络 › 网络代理 里改成“手动”。")):
            r.proxy = hint
            self.assertEqual(words, r.proxy_line("ZenMux", "zenmux.ai"))
        r.fail("key", "invalidKey")
        self.assertIsNone(r.proxy_line("ZenMux", "zenmux.ai"))

    def test_help_url(self):
        self.assertEqual("https://thoth.0xnullpath.work/start/#proxy", aicheck.help_url("zh-Hans"))
        self.assertEqual("https://thoth.0xnullpath.work/ja/start/#proxy", aicheck.help_url("ja"))


def service(text=200, hear=200, models=MODELS, json_ok=True, key_info=None, credits=None):
    def respond(url, body):
        if url.endswith("/models"):
            return Response(200, jsonfmt.write(models)) if models is not None else Response(404, "")
        if url.endswith("/key"):
            return Response(200, jsonfmt.write(key_info or {"data": {"limit_remaining": None}}))
        if url.endswith("/credits"):
            return Response(200, jsonfmt.write(credits or {"data": {"total_credits": 5, "total_usage": 1}}))
        status = hear if "input_audio" in body else text
        if status != 200:
            return Response(status, "{}")
        if "json_object" in body and not json_ok:
            return Response(400, '{"error":{"param":"response_format","code":"unsupported_parameter"}}')
        return reply("OK")
    return Fake(respond)


class Checks(Base):
    def setUp(self):
        super().setUp()
        proxy_calls = []
        self.proxy_calls = proxy_calls

    def client(self, fake, provider="zenmux", key="sk-payg-test-000000", **kw):
        ai, s = super().client(fake, provider, key, **kw)
        ai.proxy_hint = lambda: (self.proxy_calls.append(1), ("none",))[1]
        return ai, s

    def test_zenmux_passes_every_step(self):
        ai, _ = self.client(service())
        self.assertEqual(OK, ai.check())
        r = ai.check_result
        self.assertEqual(["ok"] * 4, kinds(r))
        self.assertIsNotNone(r["text"].seconds)
        self.assertIsNotNone(r["hear"].seconds)
        self.assertTrue(r.passed)
        self.assertTrue(ai.hears)

    def test_a_missing_text_model(self):
        ai, _ = self.client(service(text=404), aiModels={"zenmux": "no/such"})
        self.assertEqual(UNREACHABLE, ai.check())
        self.assertEqual(("text", "noModel", 404), ai.check_result.failure)
        self.assertEqual(["ok", "ok", "fail", "skipped"], kinds(ai.check_result))
        self.assertTrue(ai.usable)
        ai, _ = self.client(service(), aiModels={"zenmux": "old/model"})
        self.assertEqual(OK, ai.check())
        self.assertIsNone(ai.check_result.failure)

    def test_a_deaf_hear_model(self):
        ai, _ = self.client(service(hear=400), aiHearModels={"zenmux": "x/text-only"})
        self.assertEqual(OK, ai.check())
        self.assertEqual(("hear", "deaf", 400), ai.check_result.failure)
        self.assertFalse(ai.hears)
        self.assertFalse(ai.can_hear)
        ai, _ = self.client(service(), aiHearModels={"zenmux": "x/text-only"})
        ai.check()
        self.assertIsNone(ai.check_result.failure)
        ai, _ = self.client(service(models={"data": [{"id": "inclusionai/ling-3.0-flash"}]}))
        ai.check()
        self.assertIsNone(ai.check_result.failure)

    def test_an_invalid_key_stops_there(self):
        ai, _ = self.client(service(text=401))
        self.assertEqual(INVALID, ai.check())
        self.assertEqual(["ok", "fail", "skipped", "skipped"], kinds(ai.check_result))
        self.assertEqual("ZenMux 说这个 key 无效，可能没复制全，或已删除。", ai.message())

    def test_no_credit(self):
        ai, _ = self.client(service(text=402))
        ai.check()
        self.assertEqual(("key", "noCredit", 402), ai.check_result.failure)

    def test_a_management_key_sends_nothing(self):
        fake = service()
        ai, _ = self.client(fake, key="sk-mgmt-000000")
        self.assertEqual(INVALID, ai.check())
        self.assertEqual(("key", "mgmtKey", None), ai.check_result.failure)
        self.assertEqual([], fake.sent)

    def test_busy_counts_as_passed(self):
        ai, _ = self.client(service(text=429))
        self.assertEqual(OK, ai.check())
        r = ai.check_result
        self.assertTrue(r.passed)
        self.assertEqual("busy", r["text"].kind)

    def test_unreachable_words_the_proxy(self):
        def down(url, body):
            raise OSError("no route")
        ai, _ = self.client(Fake(down))
        self.assertEqual(UNREACHABLE, ai.check())
        r = ai.check_result
        self.assertEqual(["fail", "skipped", "skipped", "skipped"], kinds(r))
        self.assertEqual(("none",), r.proxy)
        self.assertEqual("这台电脑访问不到 zenmux.ai。", ai.message())

    def test_custom_without_json(self):
        ai, _ = self.client(service(json_ok=False, models=None), "custom", key="sk-x",
                              aiCustomBase="https://x.example/v1", aiModels={"custom": "m"}, aiHearModels={"custom": "h"})
        ai.check()
        self.assertEqual(("text", "noJSON", 400), ai.check_result.failure)
        ai, _ = self.client(service(), "custom", key="sk-x", aiCustomBase="http://x.example/v1")
        ai.check()
        self.assertEqual(("reach", "badAddress", None), ai.check_result.failure)



    def test_real_requests_update_the_steps(self):
        status = {"text": 200}
        ai, _ = self.client(Fake(lambda u, b: Response(status["text"], "{}") if status["text"] != 200 else reply("OK")))
        ai.check()
        self.assertIsNone(ai.check_result.failure)
        status["text"] = 401
        with self.assertRaises(AIError):
            ai.chat("c", "i", TRANSLATE)
        self.assertEqual(("key", "invalidKey", None), ai.check_result.failure)
        self.assertTrue(ai.check_result.passive)
        status["text"] = 200
        ai.key_state = OK
        ai.chat("c", "i", TRANSLATE)
        self.assertIsNone(ai.check_result.failure)
        status["text"] = 503
        with self.assertRaises(AIError):
            ai.chat("c", "i", TRANSLATE)
        self.assertIsNone(ai.check_result.failure)
        status["text"] = 415
        with self.assertRaises(AIError):
            ai.chat("c", "i", TRANSLATE, audio=silence_wav())
        self.assertEqual(("hear", "deaf", 415), ai.check_result.failure)
        self.assertEqual("ok", ai.check_result["text"].kind)

    def test_network_change_rechecks_only_after_unreachable(self):
        ai, _ = self.client(service())
        ai.check()
        self.assertFalse(ai.network_changed())
        ai.check_result = aicheck.simulated("unreachable")
        self.assertTrue(ai.network_changed())

    def test_a_stale_check_is_dropped(self):
        ai, s = self.client(service())
        seq = ai._check_seq
        r = aicheck.simulated("invalidKey")
        ai.key_changed()
        ai._finish_check(r, ai.config(), seq)
        self.assertIsNone(ai.check_result.failure)

    def test_simulated_check(self):
        ai, _ = self.client(service())
        ai.simulate = "deaf"
        ai.check()
        self.assertEqual(("hear", "deaf", 400), ai.check_result.failure)


if __name__ == "__main__":
    unittest.main()
