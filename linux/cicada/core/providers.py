from __future__ import annotations

import base64
import hashlib
import re
import urllib.parse
from dataclasses import dataclass, replace

from .jsonfmt import arr, obj, string


@dataclass(frozen=True)
class Model:
    id: str
    note: str = ""


@dataclass(frozen=True)
class CloudVoice:
    id: str
    gender: str


@dataclass(frozen=True)
class Provider:
    id: str
    name: str
    base: str | None
    site: str | None
    text_models: tuple = ()
    hear_models: tuple = ()
    voice_models: tuple = ()
    voices: tuple = ()
    spacing: float = 0.1

    @property
    def has_voices(self) -> bool:
        return bool(self.voice_models)


GEMINI_VOICES = (CloudVoice("Kore", "女"), CloudVoice("Aoede", "女"), CloudVoice("Charon", "男"), CloudVoice("Puck", "男"))

OPENROUTER = Provider(
    "openrouter", "OpenRouter", "https://openrouter.ai/api/v1/", "https://openrouter.ai/settings/keys",
    text_models=(Model("qwen/qwen3.8-flash", "中文好"),),
    hear_models=(Model("qwen/qwen3.8-omni-flash", "没人说话时不乱写"), Model("google/gemini-3.1-flash-lite", "最快，偶尔把杂音写成字")),
    voice_models=(Model("google/gemini-3.8-flash-tts", "效果和价格最均衡"), Model("google/gemini-3.8-flash-lite-tts", "更省")),
    voices=GEMINI_VOICES)

ZENMUX = Provider(
    "zenmux", "ZenMux", "https://zenmux.ai/api/v1/", "https://zenmux.ai/settings/keys",
    text_models=(Model("qwen/qwen3.8-flash", "中文好"),),
    hear_models=(Model("qwen/qwen3.8-omni-flash", "没人说话时不乱写"), Model("bytedance/doubao-seed-2.0-mini", "更快"),
                 Model("google/gemini-3.1-flash-lite", "最快，偶尔把杂音写成字")),
    voice_models=(Model("google/gemini-3.8-flash-tts", "效果和价格最均衡"), Model("google/gemini-3.8-flash-lite-tts", "更省")),
    voices=GEMINI_VOICES)

CUSTOM = Provider("custom", "其他（兼容 OpenAI）", None, None)

ALL = (CUSTOM, OPENROUTER, ZENMUX)


def named(raw: str) -> Provider:
    return next((p for p in ALL if p.id == raw), CUSTOM)


def _host(host_or_url: str) -> str:
    s = (host_or_url or "").strip()
    if "://" not in s and s.count(":") > 1 and "/" not in s:
        return s.strip("[]").lower()
    try:
        host = urllib.parse.urlsplit(s if "://" in s else "http://" + s).hostname
    except ValueError:
        host = None
    return (host or s).strip("[]").lower()


def is_local(host_or_url: str) -> bool:
    return _host(host_or_url) in ("localhost", "127.0.0.1", "::1")


def is_nearby(host_or_url: str) -> bool:
    h = _host(host_or_url)
    if is_local(h) or h.endswith(".local"):
        return True
    parts = h.split(".")
    if len(parts) == 4 and all(p.isdigit() for p in parts):
        a, b = (int(p) for p in parts[:2])
        if not all(0 <= int(p) <= 255 for p in parts):
            return False
        return a == 10 or (a, b) in ((192, 168), (169, 254)) or (a == 172 and 16 <= b <= 31) or (a == 100 and 64 <= b <= 127)
    if ":" in h:
        return h.startswith(("fc", "fd", "fe80"))
    return False


def custom_base(raw: str) -> str | None:
    s = (raw or "").strip()
    if not s:
        return None
    if "://" not in s:
        s = ("http://" if is_nearby(s) else "https://") + s
    if not s.endswith("/"):
        s += "/"
    try:
        parts = urllib.parse.urlsplit(s)
        host = parts.hostname
        port = parts.port
    except ValueError:
        return None
    if not host or parts.username is not None or parts.password is not None or parts.query or parts.fragment or port == 0:
        return None
    if parts.scheme == "https":
        return s
    return s if parts.scheme == "http" and is_nearby(host) else None


def origin(base: str | None) -> str | None:
    if not base:
        return None
    url = urllib.parse.urlsplit(base)
    host = url.hostname
    if not host:
        return None
    if ":" in host:
        host = "[" + host + "]"
    return "%s://%s:%d" % (url.scheme, host, url.port or (443 if url.scheme == "https" else 80))


def key_slot(config, base: str | None, name: str | None = None) -> str:
    address = origin(base)
    service = name or config.provider.id
    if address is None:
        return "unconfigured"
    if not name and config.provider.base and address == origin(config.provider.base):
        return service
    return service + "-" + hashlib.sha256(address.encode()).hexdigest()


def thought(root: dict) -> bool:
    choices = arr((root or {}).get("choices"))
    message = obj((obj(choices[0]) or {}).get("message")) if choices else None
    message = message or {}
    for k in ("reasoning_content", "reasoning"):
        r = message.get(k)
        if isinstance(r, str) and r.strip():
            return True
    details = obj((obj((root or {}).get("usage")) or {}).get("completion_tokens_details")) or {}
    n = details.get("reasoning_tokens")
    if isinstance(n, (int, float)) and not isinstance(n, bool) and n > 0:
        return True
    content = message.get("content")
    return isinstance(content, str) and "<think>" in content


@dataclass
class AIConfig:
    provider: Provider
    base: str | None
    text_model: str
    hear_model: str
    voice_model: str | None = None
    voice_base: str | None = None
    custom_voice: str | None = None
    hear_base: str | None = None
    notes_model: str | None = None
    notes_base: str | None = None
    notes_own_service: bool = False
    notes_bad_address: bool = False

    @property
    def notes_apart(self) -> bool:
        return self.provider.id == "custom" and (self.notes_model is not None or self.notes_base is not None
                                                 or self.notes_own_service)

    @property
    def for_notes(self) -> "AIConfig":
        if not self.notes_apart:
            return self
        return replace(self, text_model=self.notes_model or self.text_model, base=self.notes_base or self.base)

    @property
    def hear_url(self) -> str | None:
        return self.base if self.hear_base is None else (self.hear_base or None)

    @property
    def own_hear_address(self) -> bool:
        return self.hear_base is not None and self.hear_base != self.base

    @property
    def has_voices(self) -> bool:
        return self.voice_model is not None and self.voice_base is not None

    @property
    def voices(self) -> tuple:
        if not self.has_voices:
            return ()
        if self.provider.id == "custom":
            return (CloudVoice(self.custom_voice or "alloy", ""),)
        return self.provider.voices

    def shape(self, body: dict, max_tokens: int) -> None:
        body["max_completion_tokens"] = max_tokens

    def audio_part(self, wav: bytes, model: str) -> dict:
        return {"type": "input_audio", "input_audio": {"data": base64.b64encode(wav).decode(), "format": "wav"}}


def config_from(settings) -> AIConfig:
    p = named(settings.aiProvider)
    models, hears, voices = settings.aiModels, settings.aiHearModels, settings.aiVoiceModels
    if p.id == "custom":
        base = custom_base(settings.aiCustomBase)
        voice = (voices.get("custom") or "").strip()
        voice_base = custom_base(settings.aiCustomVoiceBase) if settings.aiCustomVoiceBase.strip() else base
        name = settings.aiCustomVoice.strip()
        typed = (getattr(settings, "aiCustomHearBase", "") or "").strip()
        hear_base = (custom_base(typed) or "") if typed else None
        text = (models.get("custom") or "").strip()
        notes_model = (models.get("custom.notes") or "").strip()
        own = bool(getattr(settings, "aiCustomNotesOwn", False))
        notes_typed = (getattr(settings, "aiCustomNotesBase", "") or "").strip() if own else ""
        notes_base = custom_base(notes_typed) if notes_typed else None
        return AIConfig(p, base, text, (hears.get("custom") or "").strip(),
                        voice or None, voice_base if voice else None, name or None, hear_base=hear_base,
                        notes_model=None if not notes_model or notes_model == text else notes_model,
                        notes_base=None if notes_base == base else notes_base, notes_own_service=own,
                        notes_bad_address=bool(notes_typed) and notes_base is None)
    return AIConfig(p, p.base, models.get(p.id) or p.text_models[0].id, hears.get(p.id) or p.hear_models[0].id,
                    voices.get(p.id) or p.voice_models[0].id, p.base)


_NOT_CHAT = re.compile(r"(embed|whisper|tts|asr|transcribe|dall-e|image|moderation|realtime|sora|search|video|seedance|wan\d)")


def catalog(data: str | dict, recommended: list, hears: bool) -> list:
    from .jsonfmt import parse_object
    root = parse_object(data) if isinstance(data, str) else data
    ids = []
    for m in arr((root or {}).get("data")):
        m = obj(m) or {}
        mid = string(m.get("id"))
        if not mid or mid.endswith(":batch"):
            continue
        a = obj(m.get("architecture")) or {}
        ins = arr(m.get("input_modalities") or a.get("input_modalities"))
        outs = arr(m.get("output_modalities") or a.get("output_modalities"))
        if outs and "text" not in outs:
            continue
        if ins and ins == ["audio"]:
            continue
        if hears and "audio" not in ins:
            continue
        if not outs and _NOT_CHAT.search(mid):
            continue
        ids.append(mid)
    rest = sorted(i for i in ids if i not in recommended)
    return list(recommended) + rest


def hosts(c: AIConfig, notes: bool = True) -> list:
    urls = [c.base] + ([c.for_notes.base] if notes and c.notes_apart else []) + [c.hear_url] \
        + ([c.voice_base] if c.has_voices else [])
    out = []
    for u in urls:
        h = urllib.parse.urlsplit(u).hostname if u else None
        if h and h not in out:
            out.append(h)
    return out


def only_host(c: AIConfig) -> str | None:
    h = hosts(c)
    return h[0] if len(h) == 1 else None
