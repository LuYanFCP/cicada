from __future__ import annotations


def key(code: str) -> str:
    return (code or "en").split("-")[0].lower() or "en"


ROOM_LANGUAGES = ["en", "zh-CN", "zh-TW", "ja", "ko", "es", "fr", "de"]


def voices(code: str, config=None) -> list:
    return [(v.id, v.id, [v.gender] if v.gender else []) for v in config.voices] if config else []


def default_voice(code: str, config=None) -> str | None:
    v = voices(code, config)
    return v[0][0] if v else None


def chosen(choice: str | None, code: str, config=None) -> str | None:
    names = [v for v, _n, _t in voices(code, config)]
    return choice if choice in names else default_voice(code, config)


def sample(code: str) -> str:
    return {
        "zh": "谢谢大家。我们来看一下上线时间表，并确定谁负责麦克风测试。",
        "ja": "皆さん、ありがとうございます。発売スケジュールを確認しましょう。",
        "ko": "감사합니다. 출시 일정을 함께 확인해 보겠습니다.",
        "es": "Gracias a todos. Revisemos el calendario de lanzamiento.",
        "fr": "Merci à tous. Regardons ensemble le calendrier de lancement.",
        "de": "Danke an alle. Schauen wir uns den Zeitplan für den Start an.",
        "pt": "Obrigado a todos. Vamos ver o cronograma de lançamento.",
    }.get(key(code), "Thanks everyone. Let's look at the launch timeline and decide who owns the microphone tests.")
