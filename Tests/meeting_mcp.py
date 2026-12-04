import json
import os
import select
import subprocess
import sys
import tempfile
from pathlib import Path


class Client:
    def __init__(self, command, env):
        self.proc = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env)
        self.sequence = 0

    def send(self, message):
        self.proc.stdin.write((message + "\n").encode())
        self.proc.stdin.flush()

    def read(self):
        assert select.select([self.proc.stdout], [], [], 10)[0], "No MCP response within 10 seconds"
        line = self.proc.stdout.readline()
        assert line, "MCP server closed stdout before replying"
        return json.loads(line)

    def request(self, method, params=None):
        self.sequence += 1
        self.send(json.dumps({"jsonrpc": "2.0", "id": self.sequence, "method": method, "params": params or {}}))
        reply = self.read()
        assert reply["id"] == self.sequence and reply["jsonrpc"] == "2.0", reply
        return reply

    def call(self, name, **arguments):
        return self.request("tools/call", {"name": name, "arguments": arguments})["result"]

    def output(self, name, **arguments):
        result = self.call(name, **arguments)
        assert not result.get("isError"), result
        return json.loads(result["content"][0]["text"])

    def close(self):
        self.proc.stdin.close()
        try:
            assert self.proc.wait(timeout=5) == 0
        finally:
            if self.proc.poll() is None:
                self.proc.kill()
                self.proc.wait()


def exercise(client, sessions, meeting):
    client.send("invalid json")
    assert client.read()["error"]["code"] == -32700
    meta = {"io.modelcontextprotocol/protocolVersion": "2026-07-28",
            "io.modelcontextprotocol/clientInfo": {"name": "test", "version": "1"},
            "io.modelcontextprotocol/clientCapabilities": {}}
    discovery = client.request("server/discover", {"_meta": meta})["result"]
    assert "2026-07-28" in discovery["supportedVersions"] and "tools" in discovery["capabilities"]
    assert discovery["resultType"] == "complete"
    reply = client.request("tools/list", {"_meta": {**meta, "io.modelcontextprotocol/protocolVersion": "2099-01-01"}})
    assert reply["error"]["code"] == -32022
    anonymous = {k: v for k, v in meta.items() if not k.endswith("/clientInfo")}
    modern = client.request("tools/list", {"_meta": anonymous})["result"]
    assert client.request("tools/list", {"_meta": {"io.modelcontextprotocol/clientCapabilities": {}}})["error"]["code"] == -32602
    init = client.request("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                         "clientInfo": {"name": "test", "version": "1"}})["result"]
    assert init["protocolVersion"] == "2025-11-25" and "tools" in init["capabilities"]
    client.send('{"jsonrpc":"2.0","method":"notifications/initialized"}')
    catalog = client.request("tools/list")["result"]["tools"]
    assert {t["name"] for t in catalog} == {"list_meetings", "get_meeting_notes", "get_meeting_transcript"}
    assert catalog == modern["tools"] and all(t["annotations"]["readOnlyHint"] for t in catalog)
    assert client.request("nonexistent")["error"]["code"] == -32601
    assert client.request("tools/call", {"name": "delete_meeting", "arguments": {}})["error"]["code"] == -32602

    sid = meeting["id"]
    first = client.output("list_meetings", limit=1)
    assert [s["id"] for s in first["meetings"]] == [sid] and first["nextOffset"] == 1, first
    second = client.output("list_meetings", offset=1)
    assert [s["id"] for s in second["meetings"]] == ["older"] and second.get("nextOffset") is None
    assert client.output("get_meeting_notes", meeting_id="older")["notes"] is None
    for query in ("产品路线评审", "周五前", "reschedule", "还是会丢最后一句"):
        assert [s["id"] for s in client.output("list_meetings", query=query)["meetings"]] == [sid], query
    notes = client.output("get_meeting_notes", meeting_id=sid)["notes"]
    assert notes["todos"][0]["owner"] == "Emma" and notes["conclusions"][0]["text"] == "发布挪到 11 月 20 日"
    assert notes["topics"][0]["points"] == ["重连时丢最后一句"] and "privateField" not in notes
    page = client.output("get_meeting_transcript", meeting_id=sid, limit=1)
    assert page["lines"][0]["src"] == "Let's reschedule the launch to the 20th."
    assert page["lines"][0]["dst"] == "我们把发布挪到 20 号。" and page["nextOffset"] == 1
    assert client.output("get_meeting_transcript", meeting_id=sid, offset=3)["lines"][0]["id"] == "l4"
    for bad in ("../outside", "linked-folder", "linked-file", "wrong-id", "does-not-exist"):
        assert client.call("get_meeting_notes", meeting_id=bad)["isError"], bad
    for args in ({"limit": 0}, {"limit": True}, {"offset": -1}, {"limit": 101}, {"path": "/tmp"}):
        assert client.call("list_meetings", **args)["isError"], args
    assert not (sessions / "does-not-exist").exists()
    meeting["notes"]["summary"] = "Updated while the agent is connected"
    (sessions / sid / "session.json").write_text(json.dumps(meeting))
    assert client.output("get_meeting_notes", meeting_id=sid)["notes"]["summary"] == meeting["notes"]["summary"]
    meeting.update(calendarTitle="Engineering design sync", title="Personal notes", renamed=True)
    (sessions / sid / "session.json").write_text(json.dumps(meeting))
    found = client.output("list_meetings", query="Design SYNC")["meetings"]
    assert [(row["id"], row["title"]) for row in found] == [(sid, "Personal notes")], found
    assert client.output("get_meeting_notes", meeting_id=found[0]["id"])["notes"]["summary"] == meeting["notes"]["summary"]
    meeting["notes"].update(summary="", topics=[])
    (sessions / sid / "session.json").write_text(json.dumps(meeting))
    assert [s["id"] for s in client.output("list_meetings", query="周五前")["meetings"]] == [sid]
    assert (sessions / sid / "system.aac").read_bytes() == b"unfinished audio"
    sessions.rename(sessions.with_name("archived"))
    assert client.output("list_meetings")["meetings"] == []
    assert not sessions.exists()


def main(command):
    fixture = Path(__file__).parent / "fixtures/folder-export/session.json"
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        if sys.platform == "darwin" and "--linux" not in command:
            support = home / "Library/Application Support"
            sessions = support / "Thoth Dev/Sessions"
            sessions.mkdir(parents=True)
            (support / "Thoth").symlink_to(sessions.parent, target_is_directory=True)
        else:
            sessions = home / "Sessions"
            sessions.mkdir()
        if "--linux" in command:
            command = [arg for arg in command if arg != "--linux"]
        env = dict(os.environ, HOME=tmp, CFFIXED_USER_HOME=tmp, THOTH_HOME=tmp, PYTHONDONTWRITEBYTECODE="1")
        meeting = json.loads(fixture.read_text())
        meeting["lines"][0]["fixes"] = [{"from": "move", "to": "reschedule"}]
        meeting["notes"]["privateField"] = "not for export"
        other = {**meeting, "id": "older", "title": "Older", "startedAt": "2022-01-01T00:00:00Z", "lines": [], "notes": None}
        for name, record in ((meeting["id"], meeting), ("older", other), ("wrong-id", other)):
            (sessions / name).mkdir()
            (sessions / name / "session.json").write_text(json.dumps(record))
        (sessions / meeting["id"] / "system.aac").write_bytes(b"unfinished audio")
        outside = home / "outside"
        outside.mkdir()
        (outside / "session.json").write_text(json.dumps({**other, "id": "linked-folder"}))
        (sessions / "linked-folder").symlink_to(outside, target_is_directory=True)
        (sessions / "linked-file").mkdir()
        (outside / "private.json").write_text(json.dumps({**other, "id": "linked-file"}))
        (sessions / "linked-file/session.json").symlink_to(outside / "private.json")
        client = Client(command, env)
        try:
            exercise(client, sessions, meeting)
        except BaseException:
            client.proc.kill()
            client.proc.wait()
            raise
        else:
            client.close()
    print("Meeting MCP: local stdio, search, notes, transcript and read boundaries passed")


if __name__ == "__main__":
    main(sys.argv[1:])
