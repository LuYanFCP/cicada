#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
ctl="$here/scripts/cicadactl"; [ -x "$ctl" ] || ctl="$here/bin/cicadactl"
export THOTH_HOME="${THOTH_HOME:-$(mktemp -d)}"
python3 - "$THOTH_HOME" <<'PYCODE' &
import json, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

class Fixture(BaseHTTPRequestHandler):
    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"choices":[{"message":{"content":"{}"}}]}')

with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    base = "http://127.0.0.1:%d/v1" % server.server_port
    Path(sys.argv[1], "settings.json").write_text(json.dumps({"onboarded": True, "aiProvider": "custom", "aiCustomBase": base,
        "aiModels": {"custom": "fixture"}, "aiHearModels": {"custom": "fixture-audio"}}))
    server.serve_forever()
PYCODE
fixture=$!
trap 'kill "$fixture" 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do [ -s "$THOTH_HOME/settings.json" ] && break; sleep 0.1; done
bin="$here/bin/thoth"; [ -x "$bin" ] || bin="$here/bin/cicada"
"$bin" --dev > "$THOTH_HOME/app.out" 2>&1 &
app=$!
trap 'kill "$app" "$fixture" 2>/dev/null || true' EXIT
for _ in $(seq 1 50); do "$ctl" state >/dev/null 2>&1 && break; sleep 0.2; done
"$ctl" state | grep -q '"ok":true' || { echo "app didn't start"; cat "$THOTH_HOME/app.out"; exit 1; }
"$ctl" show records >/dev/null
"$ctl" start >/dev/null
python3 - "$THOTH_HOME/tone.wav" <<'PY'
import math, struct, sys, wave
w = wave.open(sys.argv[1], "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
w.writeframes(b"".join(struct.pack("<h", int(12000 * math.sin(2 * math.pi * 440 * i / 16000))) for i in range(32000))); w.close()
PY
sleep 1
(command -v pw-play >/dev/null && pw-play "$THOTH_HOME/tone.wav") || paplay "$THOTH_HOME/tone.wav"
sleep 1
state="$("$ctl" state)"
echo "$state"
"$ctl" windows
python3 -c 'import json,sys; s=json.loads(sys.argv[1]); assert s["listening"], "not listening"; assert s["peak"] > 0.05, "monitor heard nothing (peak %s)" % s["peak"]' "$state"
[ -z "${SMOKE_VOICES:-}" ] || python3 -c 'import json,sys; assert json.loads(sys.argv[1])["speakers"]["available"], "voiceprint library did not load"' "$state"
"$ctl" stop >/dev/null
"$ctl" quit >/dev/null || true
wait $app 2>/dev/null || true
echo "smoke: ok"
