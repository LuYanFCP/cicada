import argparse
import json
import os
import re
import statistics
import sys
import time
import wave
from array import array

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "linux"))
from cicada.core import translator  # noqa: E402
from cicada.core.segmenter import Segmenter  # noqa: E402

from cicada.core.ai import AIClient, AIError, AIKey, TRANSLATE  # noqa: E402
from cicada.core.providers import key_slot  # noqa: E402
from cicada.core.settings import AppSettings  # noqa: E402


def wav_bytes(samples: array) -> bytes:
    import io
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
        w.writeframes(samples.tobytes())
    return buf.getvalue()


def clips(folder):
    out = []
    for f in sorted(os.listdir(folder)):
        if f.endswith(".wav") and f != "sample.wav":
            name = f[:-4]
            text = open(os.path.join(folder, name + ".txt")).read().strip()
            lang = None if name.startswith("none") else "zh-CN" if name.startswith(("zh", "mix")) else name.split("-")[0]
            out.append((name, open(os.path.join(folder, f), "rb").read(), text, lang))
    path = os.path.join(folder, "sample.pcm")
    if not os.path.exists(path):
        return out
    raw = open(path, "rb").read()
    at = 12
    while raw[at:at + 4] != b"data":
        at += 8 + int.from_bytes(raw[at + 4:at + 8], "little")
    samples = array("h", raw[at + 8:at + 8 + int.from_bytes(raw[at + 4:at + 8], "little")])
    seg = Segmenter()
    got = []
    seg.on_segment = got.append
    seg.feed(samples); seg.flush()
    for s in got:
        out.append(("sample-%d" % s.index, wav_bytes(s.samples), None, None))
    return out


def ask(client, model, wav, target, hint):
    seconds = (len(wav) - 44) / 32000.0
    started = time.monotonic()
    try:
        text = client.chat(translator.hear_prompt(target, hint, []), translator.hear_instruction(target), TRANSLATE,
                           max_tokens=translator.hear_tokens(seconds), audio=wav, model=model)
        return (time.monotonic() - started) * 1000, text, None
    except AIError as error:
        return (time.monotonic() - started) * 1000, None, error.kind


def distance(a, b):
    def norm(s):
        s = re.sub(r"[^\w]+", " ", s.lower()).strip()
        return s.split() if re.search(r"[a-z]", s) and not re.search(r"[぀-鿿가-힯]", s) else list(s.replace(" ", ""))
    x, y = norm(a), norm(b)
    if not y:
        return 0.0 if not x else 1.0
    prev = list(range(len(y) + 1))
    for i, cx in enumerate(x, 1):
        cur = [i]
        for j, cy in enumerate(y, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (cx != cy)))
        prev = cur
    return prev[-1] / len(y)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--runs", type=int, default=2)
    ap.add_argument("--models", required=True)
    ap.add_argument("--base", required=True)
    ap.add_argument("--key-file")
    a = ap.parse_args()
    models = a.models.split(",")
    settings = AppSettings(aiCustomBase=a.base)
    config = settings.ai_config()
    client = AIClient(AIKey(a.key_file, service=lambda: key_slot(config, config.base)), config=settings.ai_config)
    items = clips(a.folder)
    results = {m: [] for m in models}
    for name, wav, text, lang in items:
        target = "en" if (lang or "").startswith("zh") else "zh-CN"
        for m in models:
            for run in range(a.runs):
                ms, reply, err = ask(client, m, wav, target, None)
                heard = translator.parse_heard(reply, target, None, (len(wav) - 44) / 32000.0) if reply is not None else None
                row = {"clip": name, "run": run, "ms": round(ms), "err": err, "reply": reply,
                       "lang": heard.lang if heard else None, "original": heard.original if heard else None,
                       "translation": heard.translation if heard else None,
                       "cer": None if text is None or not text or heard is None else round(distance(heard.original, text), 3),
                       "expected": text, "spoken": lang}
                results[m].append(row)
                print("%-34s %-9s %5d ms %s" % (m, name, ms, err or (heard.original[:40] if heard else "(dropped)")), file=sys.stderr)
    json.dump(results, open(os.path.join(a.folder, "..", "results.json"), "w"), ensure_ascii=False, indent=1)
    report(results)


def report(results):
    print("| model | median ms | p90 ms | errors | speech heard | language right | mean CER | no-speech dropped |")
    print("|---|---|---|---|---|---|---|---|")
    for m, rows in results.items():
        ok = [r for r in rows if not r["err"]]
        ms = sorted(r["ms"] for r in ok) or [0]
        speech = [r for r in ok if r["spoken"]]
        heard = [r for r in speech if r["original"]]
        lang_ok = [r for r in heard if r["lang"].split("-")[0] == r["spoken"].split("-")[0]]
        cers = [r["cer"] for r in heard if r["cer"] is not None]
        none = [r for r in ok if r["clip"].startswith("none")]
        print("| %s | %d | %d | %d/%d | %d/%d | %d/%d | %s | %d/%d |" % (
            m, statistics.median(ms), ms[min(len(ms) - 1, int(len(ms) * 0.9))], len(rows) - len(ok), len(rows),
            len(heard), len(speech), len(lang_ok), len(heard), "%.3f" % statistics.mean(cers) if cers else "-",
            sum(1 for r in none if not r["original"]), len(none)))


if __name__ == "__main__":
    main()
