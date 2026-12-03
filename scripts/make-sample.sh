#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

say() {
  python3 - "$1" "$2" "$3" <<'PYCODE'
import os, sys
sys.path.insert(0, "linux")
from cicada.core.ai import AIClient, AIKey
from cicada.core.settings import AppSettings
from cicada.core.providers import key_slot

out, voice, text = sys.argv[1:]
settings = AppSettings(aiCustomBase=os.environ["THOTH_SAMPLE_BASE"], aiVoiceModels={"custom": os.environ["THOTH_SAMPLE_MODEL"]})
config = settings.ai_config()
key = AIKey(os.environ.get("THOTH_SAMPLE_KEY_FILE"), service=lambda: key_slot(config, config.base))
client = AIClient(key, config=settings.ai_config)
with open(out, "wb") as f:
    for chunk in client.speech(text, voice):
        f.write(chunk)
PYCODE
}
TRIM="silenceremove=start_periods=1:start_threshold=-45dB,areverse,silenceremove=start_periods=1:start_threshold=-45dB,areverse"
PCM="-f s16le -ar 24000 -ac 1"
if [ "${1:-}" = speak ]; then
  mkdir -p site/audio
  say "$T/en.pcm" "${THOTH_SAMPLE_VOICE_A:-alloy}" "I'll send the final draft to design today."
  say "$T/zh.pcm" "${THOTH_SAMPLE_VOICE_A:-alloy}" "我今天就把终稿发给设计。"
  for l in en zh; do
    ffmpeg -y -loglevel error $PCM -i "$T/$l.pcm" -af "$TRIM,loudnorm=I=-16:TP=-1.5,aresample=22050" -c:a aac -b:a 64k "site/audio/speak-$l.m4a"
    ffprobe -v error -show_entries format=duration -of csv=p=0 "site/audio/speak-$l.m4a"
  done
  exit 0
fi
if [ "${1:-}" = zh ]; then
  OUT=site/audio/meeting-zh.m4a
  say "$T/1.pcm" "${THOTH_SAMPLE_VOICE_A:-alloy}" "好，发布现在进展到哪了？"
  say "$T/2.pcm" "${THOTH_SAMPLE_VOICE_B:-nova}" "嗯，我觉得三月三号能上线，只要设计周五之前确认。"
  say "$T/3.pcm" "${THOTH_SAMPLE_VOICE_A:-alloy}" "好，那就这么定了。"
else
  OUT=Resources/sample/sample.m4a
  say "$T/1.pcm" "${THOTH_SAMPLE_VOICE_A:-alloy}" "Okay, so where are we on the launch?"
  say "$T/2.pcm" "${THOTH_SAMPLE_VOICE_B:-nova}" "Uh, I think we can ship March third, if design signs off by Friday."
  say "$T/3.pcm" "${THOTH_SAMPLE_VOICE_A:-alloy}" "Great, let's lock that in."
fi
mkdir -p "$(dirname "$OUT")"

ffmpeg -y -loglevel error $PCM -i "$T/1.pcm" $PCM -i "$T/2.pcm" $PCM -i "$T/3.pcm" -filter_complex \
  "[0]$TRIM,adelay=250,apad=pad_dur=0.22[a];[1]$TRIM,apad=pad_dur=0.2[b];[2]$TRIM,apad=pad_dur=0.35[c];[a][b][c]concat=n=3:v=0:a=1,loudnorm=I=-16:TP=-1.5,aresample=22050" \
  -c:a aac -b:a 64k "$OUT"
ffmpeg -i "$OUT" -af silencedetect=n=-40dB:d=0.12 -f null - 2>&1 | grep -o 'silence_[a-z]*: [0-9.]*' || true
ls -la "$OUT"
