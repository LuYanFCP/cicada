from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


LINUX = Path(__file__).resolve().parents[1]
LAUNCHER = LINUX / "bin/cicada"
META = {"io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": {},
        "io.modelcontextprotocol/clientInfo": {"name": "fixture", "version": "1"}}
sys.path.insert(0, str(LINUX))


def rpc(method, **params):
    return {"jsonrpc": "2.0", "id": "request", "method": method, "params": params}


def call(name, **args):
    return rpc("tools/call", name=name, arguments=args, _meta=META)


class MeetingMCPTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.sessions = self.home / "Sessions"
        self.env = {**os.environ, "THOTH_HOME": temp.name, "PYTHONDONTWRITEBYTECODE": "1", "DISPLAY": "", "WAYLAND_DISPLAY": ""}

    def exchange(self, *messages, config=None, env=None):
        command = [str(LAUNCHER), "--mcp"] if config is None else [config["command"], *config["args"]]
        env = dict(self.env if env is None else env)
        if config is not None:
            env.update(config.get("env", {}))
        data = "".join((m if isinstance(m, str) else json.dumps(m)) + "\n" for m in messages)
        run = subprocess.run(command, input=data, capture_output=True, text=True, env=env, cwd=self.home, timeout=10)
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertEqual(run.stderr, "")
        return [json.loads(line) for line in run.stdout.splitlines()]

    def save(self, sid="one", **values):
        record = {"id": sid, "title": "Roadmap", "startedAt": "2026-12-01T10:00:00Z", "lines": [], "hasAudio": False, **values}
        folder = self.sessions / sid
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "session.json").write_text(json.dumps(record), encoding="utf-8")
        return folder

    def content(self, reply):
        result = reply["result"]
        self.assertFalse(result.get("isError"), result)
        value = result["structuredContent"]
        self.assertEqual([{"type": "text", "text": result["content"][0]["text"]}], result["content"])
        self.assertEqual(json.loads(result["content"][0]["text"]), value)
        return value

    def test_headless_discovery_and_legacy_protocols_leave_empty_profile_untouched(self):
        versions = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
        notification = {"jsonrpc": "2.0", "method": "notifications/initialized"}
        discovered, listed, empty, *legacy = self.exchange(
            rpc("server/discover", _meta=META), notification, rpc("tools/list", _meta=META), call("list_meetings"),
            *(rpc("initialize", protocolVersion=v, clientInfo={"name": "legacy", "version": "1"}, capabilities={}) for v in versions))
        result = discovered["result"]
        self.assertIn("2026-07-28", result["supportedVersions"])
        self.assertEqual({"tools"}, set(result["capabilities"]))
        info = result["_meta"]["io.modelcontextprotocol/serverInfo"]
        self.assertTrue(info["name"] and info["version"])
        for reply in (discovered, listed, empty):
            self.assertEqual("complete", reply["result"]["resultType"])
            self.assertEqual(info, reply["result"]["_meta"]["io.modelcontextprotocol/serverInfo"])
        self.assertEqual(json.loads((LINUX.parent / "Resources/mcp-tools.json").read_text()), listed["result"]["tools"])
        self.assertEqual({"meetings": []}, self.content(empty))
        self.assertEqual(list(versions), [r["result"]["protocolVersion"] for r in legacy])
        self.assertEqual([], list(self.home.iterdir()))

    def test_protocol_errors_and_notifications_do_not_desynchronize_the_stream(self):
        bad, non_json, invalid, missing_caps, unsupported, unknown, tool, pong = self.exchange(
            "{", '{"jsonrpc":"2.0","id":1,"method":"ping","params":{"n":NaN}}', [],
            rpc("server/discover", _meta={"io.modelcontextprotocol/protocolVersion": "2026-07-28"}),
            rpc("tools/list", _meta={**META, "io.modelcontextprotocol/protocolVersion": "2999-01-01"}),
            {"jsonrpc": "2.0", "method": "unknown-notification"}, rpc("unknown", _meta=META),
            call("open_file", path="/etc/passwd"), rpc("ping", _meta=META))
        self.assertEqual([-32700, -32700, -32600, -32602, -32022, -32601, -32602],
                         [r.get("error", {}).get("code") for r in (bad, non_json, invalid, missing_caps, unsupported, unknown, tool)])
        self.assertIn("2026-07-28", unsupported["error"]["data"]["supported"])
        self.assertEqual("2999-01-01", unsupported["error"]["data"]["requested"])
        self.assertEqual("complete", pong["result"]["resultType"])

    def test_agent_project_cannot_shadow_the_real_thoth_launcher(self):
        local = self.home / "cicada"
        local.mkdir()
        (local / "__init__.py").write_text('raise RuntimeError("unrelated agent project")')
        reply, = self.exchange(rpc("server/discover", _meta={k: v for k, v in META.items() if not k.endswith("/clientInfo")}))
        self.assertEqual("thoth", reply["result"]["_meta"]["io.modelcontextprotocol/serverInfo"]["name"])

    def test_notes_and_transcript_project_only_public_fields_and_search_displayed_text(self):
        notes = {"summary": "Résumé", "topics": [{"title": "Gate", "start": 0, "summary": "Decide", "points": ["Launch"],
                 "private": "NEVER_EXPOSE"}], "todos": [{"text": "Do it", "owner": "João", "private": "NEVER_EXPOSE"}],
                 "conclusions": [{"text": "Proceed"}], "terms": [{"name": "Banane", "note": "Fruit", "heard": ["Banan"]}],
                 "private": "NEVER_EXPOSE"}
        line = {"id": "l1", "t": 2.5, "speaker": "me", "src": "We serve Kaffe.", "srcLang": "en", "dstLang": "zh",
                "dst": "只喝咖啡", "fixes": [{"from": "Kaffe", "to": "Straße"}], "via": "NEVER_EXPOSE"}
        self.save(lines=[line], notes=notes, sourcePath="/private/NEVER_EXPOSE", secret="NEVER_EXPOSE")
        fields, transcript, *searches = self.exchange(call("get_meeting_notes", meeting_id="one"),
                call("get_meeting_transcript", meeting_id="one"),
                *(call("list_meetings", query=q) for q in ("ROADMAP", "résumé", "LAUNCH", "joÃO", "PROCEED", "Banan",
                                                           "STRASSE", "咖啡", "Kaffe", "NEVER_EXPOSE", "topics")))
        public = self.content(fields)
        self.assertNotIn("NEVER_EXPOSE", json.dumps(public))
        self.assertEqual("João", public["notes"]["todos"][0]["owner"])
        self.assertEqual(["Launch"], public["notes"]["topics"][0]["points"])
        self.assertEqual("Proceed", public["notes"]["conclusions"][0]["text"])
        self.assertEqual(["Banan"], public["notes"]["terms"][0]["heard"])
        shown = self.content(transcript)["lines"][0]
        self.assertEqual("We serve Straße.", shown["src"])
        self.assertEqual(("l1", 2.5, "me", "只喝咖啡", "en", "zh"), tuple(shown[k] for k in ("id", "t", "speaker", "dst", "srcLang", "dstLang")))
        self.assertFalse({"via", "fixes", "voice"} & shown.keys())
        public_ids = [[m["id"] for m in self.content(r)["meetings"]] for r in searches]
        self.assertEqual([["one"]] * 8 + [[], [], []], public_ids)

    def test_default_pages_and_exhausted_offsets(self):
        for day in range(1, 22):
            self.save(f"d{day}", startedAt=f"2026-01-{day:02}T00:00:00Z")
        line = {"id": "line", "t": 0, "speaker": "them", "src": "hi", "srcLang": "en", "dstLang": "zh"}
        self.save("latest", lines=[{**line, "id": str(i)} for i in range(101)])
        first, last, transcript, tail, beyond, notes = map(self.content, self.exchange(
            call("list_meetings"), call("list_meetings", offset=20), call("get_meeting_transcript", meeting_id="latest"),
            call("get_meeting_transcript", meeting_id="latest", offset=100, limit=100),
            call("get_meeting_transcript", meeting_id="latest", offset=200), call("get_meeting_notes", meeting_id="latest")))
        self.assertEqual({"id": "latest", "title": "Roadmap", "startedAt": "2026-12-01T10:00:00Z", "hasNotes": False,
                          "lineCount": 101}, first["meetings"][0])
        self.assertEqual((20, 20), (len(first["meetings"]), first["nextOffset"]))
        self.assertEqual(["d2", "d1"], [r["id"] for r in last["meetings"]])
        self.assertNotIn("nextOffset", last)
        self.assertEqual((50, 50), (len(transcript["lines"]), transcript["nextOffset"]))
        self.assertEqual(["100"], [l["id"] for l in tail["lines"]])
        self.assertNotIn("dst", tail["lines"][0])
        self.assertNotIn("nextOffset", tail)
        self.assertEqual([], beyond["lines"])
        self.assertIsNone(notes["notes"])

    def test_linked_root_folders_files_nonregular_files_and_wrong_ids_are_not_meetings(self):
        visible = self.save()
        outside = self.home / "outside"
        outside.mkdir()
        record = json.loads((visible / "session.json").read_text())
        (outside / "session.json").write_text(json.dumps({**record, "id": "folder"}))
        (self.sessions / "folder").symlink_to(outside, target_is_directory=True)
        (self.sessions / "file").mkdir()
        (outside / "other.json").write_text(json.dumps({**record, "id": "file"}))
        (self.sessions / "file/session.json").symlink_to(outside / "other.json")
        (self.sessions / "wrong").mkdir()
        (self.sessions / "wrong/session.json").write_text(json.dumps(record))
        (self.sessions / "pipe").mkdir()
        os.mkfifo(self.sessions / "pipe/session.json")
        raw = visible / "system.m4a"
        raw.write_bytes(b"private")
        before = (visible / "session.json").stat().st_mtime_ns
        bad_ids = ("../outside", str(outside), "wrong", "folder", "file", "pipe", "one/system.m4a", ".", "one/../one", "missing")
        listed, *denied = self.exchange(call("list_meetings"), *(call("get_meeting_notes", meeting_id=k) for k in bad_ids))
        self.assertEqual(["one"], [m["id"] for m in self.content(listed)["meetings"]])
        self.assertTrue(all(reply["result"]["isError"] for reply in denied))
        self.assertEqual(before, (visible / "session.json").stat().st_mtime_ns)
        self.assertEqual(b"private", raw.read_bytes())
        self.sessions.rename(self.home / "moved")
        self.sessions.symlink_to(self.home / "moved", target_is_directory=True)
        listed, single = self.exchange(call("list_meetings"), call("get_meeting_notes", meeting_id="one"))
        self.assertEqual([], self.content(listed)["meetings"])
        self.assertTrue(single["result"]["isError"])

    def test_invalid_tool_arguments_return_tool_errors(self):
        invalid = [call("list_meetings", **args) for args in ({"limit": 0}, {"limit": 101}, {"limit": True}, {"limit": "3"},
                   {"offset": -1}, {"offset": 0.5}, {"query": []}, {"path": "/tmp"})]
        invalid += [call("get_meeting_notes"), call("get_meeting_notes", meeting_id=1),
                    call("get_meeting_notes", meeting_id="one", limit=1), rpc("tools/call", name="list_meetings", arguments=None, _meta=META)]
        self.assertTrue(all(r["result"]["isError"] and r["result"]["content"][0]["type"] == "text" for r in self.exchange(*invalid)))

    def test_copied_configuration_launches_matching_profile_from_unrelated_working_environment(self):
        from cicada.core.meeting_mcp import client_config
        from cicada.core.support import Paths
        base = self.home / "data dir"
        env = {k: v for k, v in self.env.items() if k not in ("THOTH_HOME", "CICADA_HOME", "THOTH_DEV", "CICADA_DEV", "XDG_DATA_HOME")}
        for dev, profile in ((False, "thoth"), (True, "thoth-dev")):
            self.sessions = base / profile / "Sessions"
            self.save(profile)
            with patch.dict(os.environ, {"XDG_DATA_HOME": str(base), "UNRELATED_SECRET": "never copy"}, clear=True), patch.object(Paths, "dev", dev):
                config = json.loads(client_config(str(LAUNCHER)))["mcpServers"]["thoth"]
            self.assertEqual(str(LAUNCHER), config["command"])
            self.assertEqual(["--mcp"], config["args"])
            self.assertNotIn("never copy", json.dumps(config))
            result, = self.exchange(call("list_meetings"), config=config, env=env)
            self.assertEqual([profile], [m["id"] for m in self.content(result)["meetings"]])
