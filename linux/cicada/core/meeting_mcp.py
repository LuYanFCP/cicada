from __future__ import annotations

import json
import os
from pathlib import Path
import sys

from .. import VERSION
from .meeting_library import MeetingError, MeetingLibrary
from .support import Paths


CURRENT = "2026-07-28"
LEGACY = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
PREFIX = "io.modelcontextprotocol/"
SERVER_INFO = {"name": "thoth", "version": VERSION}
CAPABILITIES = {"tools": {}}


def client_config(launcher):
    server = {"command": launcher, "args": ["--mcp"]}
    env = {}
    if Paths.dev:
        env["THOTH_DEV"] = "1"
    home = os.environ.get("THOTH_HOME") or os.environ.get("CICADA_HOME")
    if home:
        env["THOTH_HOME"] = os.path.abspath(home)
    elif os.environ.get("XDG_DATA_HOME"):
        env["XDG_DATA_HOME"] = os.path.abspath(os.environ["XDG_DATA_HOME"])
    if env:
        server["env"] = env
    return json.dumps({"mcpServers": {"thoth": server}}, ensure_ascii=False, indent=2)


def _catalog():
    app = Path(__file__).resolve().parents[2]
    path = app / "mcp-tools.json"
    if not path.is_file():
        path = app.parent / "Resources/mcp-tools.json"
    return json.loads(path.read_text(encoding="utf-8"))


def _arguments(schema, supplied):
    properties = schema["properties"]
    if not isinstance(supplied, dict) or supplied.keys() - properties.keys():
        raise MeetingError("Expected an object containing only the tool's declared arguments.")
    if set(schema.get("required", ())) - supplied.keys():
        raise MeetingError("Supply a meeting_id from list_meetings.")
    values = {key: spec["default"] for key, spec in properties.items() if "default" in spec}
    for key, value in supplied.items():
        spec = properties[key]
        if spec["type"] == "string":
            if not isinstance(value, str) or len(value) < spec.get("minLength", 0):
                raise MeetingError(f"Invalid {key}. Expected a string.")
        elif (type(value) is not int or value < spec.get("minimum", value) or value > spec.get("maximum", value)):
            raise MeetingError(f"Invalid {key}. Check the integer range in tools/list.")
        values[key] = value
    return values


def _error(code, message, request_id=None, data=None):
    error = {"code": code, "message": message}
    if data is not None:
        error["data"] = data
    return {"jsonrpc": "2.0", "id": request_id, "error": error}


class MeetingMCP:
    def __init__(self, library, tools):
        self.tools = tools
        self.handlers = {"list_meetings": library.list_meetings, "get_meeting_notes": library.get_meeting_notes,
                         "get_meeting_transcript": library.get_meeting_transcript}
        self.schemas = {tool["name"]: tool["inputSchema"] for tool in tools}
        self.initialized = False

    def _call(self, name, supplied):
        try:
            args = _arguments(self.schemas[name], supplied)
            content = self.handlers[name](**args)
            text = json.dumps(content, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
            return {"content": [{"type": "text", "text": text}], "structuredContent": content}
        except MeetingError as e:
            message = str(e)
        except (OSError, ValueError, OverflowError, RecursionError):
            message = "Unable to read the meeting library."
        return {"content": [{"type": "text", "text": message}], "isError": True}

    def reply(self, request):
        if not isinstance(request, dict) or request.get("jsonrpc") != "2.0":
            return _error(-32600, "Invalid request")
        method = request.get("method")
        if not isinstance(method, str):
            if "result" in request or "error" in request:
                return None
            return _error(-32600, "Invalid request")
        if "id" not in request:
            return None
        request_id = request["id"]
        if type(request_id) not in (int, str):
            return _error(-32600, "Invalid request id")
        params = request.get("params", {})
        if not isinstance(params, dict) or not isinstance(params.get("_meta", {}), dict):
            return _error(-32602, "Invalid params", request_id)
        meta = params.get("_meta", {})
        modern = method == "server/discover" or any(PREFIX + key in meta for key in ("protocolVersion", "clientCapabilities", "clientInfo"))
        if modern:
            version = meta.get(PREFIX + "protocolVersion")
            if not isinstance(version, str):
                return _error(-32602, "Missing protocol version", request_id)
            if version != CURRENT:
                return _error(-32022, "Unsupported protocol version", request_id, {"requested": version, "supported": [CURRENT, *LEGACY]})
            client = meta.get(PREFIX + "clientInfo", {})
            if not isinstance(meta.get(PREFIX + "clientCapabilities"), dict) or not isinstance(client, dict):
                return _error(-32602, "Invalid client metadata", request_id)
            if PREFIX + "clientInfo" in meta and not all(isinstance(client.get(k), str) for k in ("name", "version")):
                return _error(-32602, "Invalid clientInfo", request_id)

        if method == "server/discover":
            result = {"supportedVersions": [CURRENT, *LEGACY], "capabilities": CAPABILITIES}
        elif method == "initialize" and not modern:
            offered = params.get("protocolVersion")
            if not isinstance(offered, str):
                return _error(-32602, "Missing protocolVersion", request_id)
            result = {"protocolVersion": offered if offered in LEGACY else LEGACY[0], "capabilities": CAPABILITIES, "serverInfo": SERVER_INFO}
            self.initialized = True
        elif method == "ping":
            result = {}
        elif method in ("tools/list", "tools/call"):
            if not (modern or self.initialized):
                return _error(-32600, "Initialize the MCP session first", request_id)
            if method == "tools/list":
                result = {"tools": self.tools}
            else:
                name = params.get("name")
                if not isinstance(name, str) or name not in self.schemas or name not in self.handlers:
                    return _error(-32602, "Unknown tool", request_id)
                result = self._call(name, params.get("arguments", {}))
        else:
            return _error(-32601, "Method not found", request_id)
        if modern:
            result.update({"resultType": "complete", "_meta": {PREFIX + "serverInfo": SERVER_INFO}})
        return {"jsonrpc": "2.0", "id": request_id, "result": result}


def _invalid_json_number(token):
    raise ValueError(f"Invalid JSON number: {token}")


def run():
    server = MeetingMCP(MeetingLibrary(Paths.sessions()), _catalog())
    try:
        for line in sys.stdin.buffer:
            try:
                request = json.loads(line.decode("utf-8"), parse_constant=_invalid_json_number)
            except (ValueError, RecursionError):
                reply = _error(-32700, "Parse error")
            else:
                reply = server.reply(request)
            if reply is not None:
                print(json.dumps(reply, separators=(",", ":")), flush=True)
    except BrokenPipeError:
        pass
    return 0
