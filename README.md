<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Thoth icon">
</p>

<h1 align="center">Thoth</h1>

<p align="center">
  Every call. Every stream. No language barrier.<br>
  Understand, speak back, and remember everything. Live meeting notes, bilingual transcripts, subtitles and interpreting on Mac, Linux, iPhone and iPad.
</p>

<p align="center">
  <a href="https://thoth.0xnullpath.work"><img src="https://img.shields.io/badge/Website-thoth.0xnullpath.work-C98B2B?style=for-the-badge" alt="Website: thoth.0xnullpath.work" height="36"></a>
  &nbsp;
  <a href="https://thoth.0xnullpath.work/en/download/"><img src="https://img.shields.io/badge/Download-Mac%20·%20Linux%20·%20iPhone%20·%20iPad-15171C?style=for-the-badge" alt="Download for Mac, Linux, iPhone and iPad" height="36"></a>
  &nbsp;
  <a href="https://x.com/wquguru"><img src="https://img.shields.io/badge/Follow-@wquguru-000000?style=for-the-badge&logo=x&logoColor=white" alt="Follow @wquguru on X" height="36"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.4%2B-black" alt="macOS 14.4+">
  <img src="https://img.shields.io/badge/Ubuntu-22.04%2B-black" alt="Ubuntu 22.04+">
  <img src="https://img.shields.io/badge/iOS-26%2B-black" alt="iOS 26+">
  <img src="https://img.shields.io/badge/license-Apache--2.0-blue" alt="Apache-2.0">
</p>

<p align="center">⭐ Star this repo if you find it useful so you can find it again later</p>

<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

> [!WARNING]
> **Notice**: Thoth has nothing to do with any cryptocurrency, token or NFT. We have never issued a coin and never will.

In meetings or livestreams, Thoth gives you live bilingual subtitles and writes structured meeting notes as it listens. When it's your turn to speak, hold the talk key (right `⌥` on Mac, customizable) and talk—the other side hears your translated voice right in the call. Thoth listens to system audio directly without sending bots into the meeting, so no one else notices a thing. On Apple silicon Macs, all speech recognition runs on device, so audio never leaves your computer.

**Where it works**: Anything that plays sound on your computer—Tencent Meeting, Feishu, DingTalk, WeCom, Zoom, Teams, Google Meet, Webex, Discord, and Telegram voice chats, plus X Spaces, YouTube, Twitch, Bilibili Live, podcasts, and web pages. On iPhone and iPad, call apps with echo cancellation come through silent in screen broadcasts—use room listening with the microphone instead.

<p align="center">
  <img src="docs/demo.gif" width="800" alt="A Bloomberg English livestream on YouTube with Thoth's live Chinese notes, topics, and fishbone diagram on the right and bilingual subtitles at the bottom">
</p>

## Platforms

| Platform | Requirements | Notes |
|---|---|---|
| Mac | macOS 14.4+, Apple silicon / Intel | On-device recognition on Apple silicon. On Intel, configure a compatible speech recognition or audio understanding service. |
| Linux | Ubuntu 22.04 / 24.04 desktop | Requires a configured audio model; the notes window is visible in screen sharing; see [linux/](linux/README.md) |
| iPhone / iPad | iOS / iPadOS 26+ | Public beta on TestFlight. On-device recognition (works without a key); listens to the room, and to other apps through a screen broadcast; face-to-face interpreting; see [below](#iphone-and-ipad) |

Installers are available on [the download page](https://thoth.0xnullpath.work/en/download/) and [Releases](https://github.com/wquguru/cicada/releases). The iPhone and iPad app installs from [TestFlight](https://testflight.apple.com/join/6qzpqJQf). Every platform shares the same version number and meeting record format. The sections below use the Mac app to walk through the features.

## Features

### Live notes and bilingual transcript

As you listen, Thoth organizes a summary, topics and key points, conclusions, to-dos, a fishbone diagram, and a glossary of names and terms. Click any conclusion or to-do to jump straight back to the original lines. Press `⌘F` to search—even misrecognized homophones show up.

With an AI service connected, misheard names and terms are fixed on the spot: homophones are corrected right away, while unfamiliar names are asked about once and fixed automatically once you confirm. You can paste common terms into **Word list** in Settings ahead of time. After the meeting, select **Edit line…** to batch-fix the same misheard word across the whole session, with full undo support.

### Live subtitles and language detection

Thoth detects the spoken language within seconds and translates it into your system language; press `⌃⌥S` to switch display modes. The subtitle bar only appears when someone speaks and turns see-through under your pointer so it stays out of the way. On macOS 26 with Apple silicon, Thoth also re-listens on device to refine each line 15 to 30 seconds later, fixing typos and missed words.

### In-person and hybrid meetings

Click **Turn on mic** to capture people speaking in the room. Hybrid meetings use this same button: computer audio is marked **Online** and microphone audio is marked **In room**, combined in a single record (on macOS 14 and 15, turning on the mic listens only to the room). On speakers, Thoth automatically deduplicates audio; with headphones on, both sides can talk at once and both are kept. Linux follows the same rules.

On a Mac, the small arrow beside the button picks which microphone to use (an iPhone or a conference mic, say) without changing the system default. What the mic hears only goes into the notes, never into the meeting; for the other side to hear you, use simultaneous interpreting below.

### Simultaneous interpreting

Hold the right `⌥` key and speak so the other side hears your translated voice in the meeting app.

On a Mac, you can also turn on **Hands-free** in **Settings › Interpreting**: just start talking while listening to a meeting, the meeting audio automatically ducks, and your translated voice goes out after a 1-second pause. It pauses while the mic is on, and we recommend switching back to the talk key when others are nearby so their voices aren't mistaken for yours.

On Mac, interpreting switches the microphone to BlackHole 2ch. Thoth guides you through installation. Choose a built-in voice or enter a speech model and voice ID supported by your service.

<p align="center">
  <img src="docs/interpreting.png" width="640" alt="Mac interpreting settings showing the talk key, target language, on-device voice and virtual microphone">
</p>

### Meeting records

Bilingual transcripts, notes, and raw audio recordings are saved on your device. Click any line to play from that point while the text highlights and scrolls along. The on-device voiceprint model automatically separates speakers (and fills in their names when a text model is configured), and you can rename or merge them anytime if someone is misidentified. On the Mac, name a speaker and click **Remember this voice** (check with them first) and later meetings recognize them; the voiceprint stays on this Mac, and **Settings › General › Remember speakers** manages or deletes it. Right now "you" in the record only covers what you say while holding the talk key; capturing what you say directly in the meeting is on the [roadmap](#roadmap).

After a meeting, you can generate notes retroactively, click the summary, a conclusion or a to-do in the main window to fix it in place, use **Transcribe Again** on the recording if the wrong language was picked, export to Markdown, Word, and SRT subtitles, or transcribe local audio and video files via **File › Import Recording or Video…**. On the Mac, **Copy Notes** (⇧⌘C) pastes into Feishu, Notion or Word with its headings, lists and fishbone picture, and as Markdown into a chat. Turn on **Settings › General › Save to folder** and each meeting is also automatically saved as Markdown (with frontmatter at the top for agents) into an Obsidian vault or another folder, updating automatically whenever you rename it or regenerate its notes.


On Mac, turn on **Settings › General › Use calendar meeting titles** and allow calendar access. When a recording starts during a single timed event, Thoth saves its calendar title. Search that title in meeting records or through MCP, even after renaming the record. This includes Outlook and Teams meetings that appear in Apple Calendar, such as those synced from an Exchange account. If two events overlap, Thoth keeps the usual record title.

On Mac and Linux, open **Settings › General › Meeting MCP › Copy MCP config** and paste the configuration into your agent’s local MCP settings. If it asks for a command and arguments separately, use the copied command and the argument `--mcp`. You can then ask “What did we decide in the launch review, and who owns the follow-ups?” The agent can search saved meetings and read notes and bilingual transcripts even when Thoth is closed. Connecting a client gives it read access to all meetings saved in that edition of Thoth.

<p align="center">
  <img src="docs/records.png" width="640" alt="Meeting records window showing identified speakers and a line-by-line English and Chinese transcript">
</p>

## Privacy & Permissions

**Apple silicon Macs** recognize speech on device by default. Recognized text goes to the selected translation and notes services. If you enable remote recognition or audio understanding, that service receives audio. Recordings and meeting records stay on your Mac.

**iPhone and iPad** recognize speech on device. Subtitles, translation and meeting records work without a key. Live notes use the configured text model.

**Intel Macs and Linux** send speech segments to the configured recognition or audio understanding service. This can be a server on your local network. Recordings and meeting records are saved on your device.

The Mac app only asks for a permission when you use the corresponding feature, and everything else works normally if you decline:

| Permission | What it's for | Without it |
|---|---|---|
| System audio recording (Screen & System Audio Recording) | Hears system audio for subtitles; never records the screen | Subtitles and notes won't work |
| Microphone | Hold to talk or **Hands-free** for interpreting; click **Turn on mic** to listen to a meeting room | Can't speak to translate or listen to the room |
| Input Monitoring | Detects the right `⌥` key (doesn't block or log other keys) | Switch to a `⌃`/`⌘` shortcut to skip this permission |
| Administrator password | Installs the BlackHole 2ch virtual microphone (asked once) | The other side can't hear interpreting; everything else works |

- **Transparent networking**: Only connects to the internet for translation (`translate.googleapis.com`), your configured AI service (such as `api.example.com`), downloading the Apple-notarized BlackHole driver (verified against SHA-256), fetching the built-in engine's speech model from Hugging Face when you click download (through the mirror `hf-mirror.com` when it can't be reached; verified against SHA-256 too), and checking GitHub once a day for updates. No analytics, no tracking, and no server of our own.
- **Local storage**: Records and recordings live in `~/Library/Application Support/Thoth`. Your API keys are readable only by your current system account and excluded from Time Machine and logs.
- **Hidden from screen capture**: On Mac, screen sharing, screen recordings, and screenshots cannot capture the notes window. You can manually turn on **Show in screen sharing** when recording a demo.

## Models

The table below shows the setup on Apple silicon Macs. When using a self-hosted service (**Other (OpenAI-compatible)**), you can turn on **Send audio and text only to your service** in **Settings › AI Service** to bypass Google completely.

| Feature | Configured service | Fallback |
|---|---|---|
| Speech recognition and language detection | Apple `SpeechAnalyzer` / `SpeechTranscriber` (on device); macOS 14.4–15 uses `SFSpeechRecognizer` (on device, needs Dictation); or Qwen3-ASR running on this Mac (see below) | Same |
| Translating finished sentences | Configured text model | Google Translate → Apple `Translation` (on device, macOS 26 only) |
| Translating the sentence still being spoken | Google Translate | Shows original text until replaced by the full-sentence translation |
| Live notes and post-meeting full version | Configured text model | Not available |
| Connection check | Translates a sample sentence with the entered model | — |
| Interpreting speech | Audio model with `input_audio` | On-device recognition and translation |
| Interpreting voice | Speech model and voice ID for `/audio/speech` | Built-in Mac voices |
| Speaker identification | WeSpeaker ResNet34-LM (bundled, runs on device via Core ML) | Same |

On Mac, **Settings › AI Service** lets you select separate services for translation and notes, speech recognition, and audio understanding. Enter each service’s base URL, model ID and key. Use **Read models** to browse when available, or type the model ID directly. Partial subtitles keep their existing translation fallback.

Audio understanding sends WAV in a standard chat `input_audio` part. A separate recognition service receives audio at `/audio/transcriptions`. For remote voice output, configure a speech model, voice ID and the key for its address. Apple devices also offer system voices.

**Speech recognition** stays on device by default on Apple silicon Macs. For more accurate Chinese, dialects and mixed-language speech, the easiest way is **Built-in** under **Per-feature services › Speech recognition** (macOS 15 or later): Thoth carries its own Qwen3-ASR engine, so click **Download Model** (1.7B, about 2.5 GB, or the lighter 0.6B, about 0.7 GB) and that is all. Nothing else to install, and the meeting's audio never leaves this Mac. The engine loads when a meeting starts and gives its memory back two minutes after it ends; if it can't start, Thoth goes back to on-device recognition by itself.

Or switch it to **Your service** and run a recognition server yourself: we recommend running Qwen3-ASR on this Mac with [mlx-audio](https://github.com/Blaizzy/mlx-audio), so the meeting's audio still stays on this Mac, whatever the main service is. Install it once in Terminal and start it:

```bash
uv tool install --upgrade "mlx-audio[stt,server]"   # without uv: pip3 install -U "mlx-audio[stt,server]" (Python 3.10+)
mlx_audio.server --port 8000
```

Then under **Per-feature services › Speech recognition**, choose **Your service**: the address `http://localhost:8000/v1` and the model `mlx-community/Qwen3-ASR-1.7B-8bit` are already filled in, so click **Save and check**. The first check downloads about 2.5 GB of model and takes a few minutes. To save memory, use `mlx-community/Qwen3-ASR-0.6B-8bit` (about 1 GB). Measured on an M4 Pro, a 9-second stretch takes about 0.5 s once the model is loaded. With the server on this Mac or the local network, a line shows as a draft while it is still being said, updated about once a second, and the final text replaces it when the sentence ends. It recognizes meetings from the next one on, and when the server is off or unreachable Thoth goes back to on-device recognition by itself. If the first check says the model can't be found, the download most likely failed: see the errors in the Terminal window running the server; if large downloads fail through a proxy, start it with `HF_HUB_DISABLE_XET=1`. Any server with `/audio/transcriptions` works (Qwen3-ASR on vLLM, Whisper…), and addresses on your local network can use http. MLX runs only on Apple silicon: an Intel Mac can use another Apple silicon Mac on the local network (start it there with `--host 0.0.0.0`). Recognition set up earlier under **Other (OpenAI-compatible)** moves here by itself; the steps are also on the website's [setup page](https://thoth.0xnullpath.work/en/start/#local-asr).

## Connecting an AI service

1. Open **Settings › AI Service** and enter the OpenAI-compatible Base URL, including any prefix such as `/v1`.
2. Enter the model ID and the key issued for that address. Local or LAN servers can use HTTP and can run without a key.

3. Save and check the service. A model ID works even when the server has no `/models` endpoint. Keys stay in private files on this device and are bound to the scheme, host and port. Mac and iOS also offer OpenAI, OpenRouter and ZenMux presets. On Linux, choose OpenRouter, ZenMux or a compatible URL.

## Requirements & Installation

Installers are on the [Releases page](https://github.com/wquguru/cicada/releases/latest) and [the website](https://thoth.0xnullpath.work), and you can verify SHA-256 checksums against `checksums.txt` in Releases. If you run into questions, reach out to the author [@wquguru](https://x.com/wquguru) on X.

### Mac

Requires macOS 14.4+ (Apple silicon and Intel). On Apple silicon with macOS 14.4–15, first go to **System Settings › Keyboard** to turn on **Dictation** and add the languages you want heard; macOS 26 uses the new on-device model directly without needing Dictation; Intel Macs use the recognition service you configure.

Download `Thoth-<version>-macOS-AppleSilicon.dmg` or `Thoth-<version>-macOS-Intel.dmg` and drag Thoth into Applications (verify with `shasum -a 256 Thoth-*.dmg`). The app is signed and notarized by Apple, so it opens with a double-click. Follow the onboarding guide to grant permissions and try the sample meeting.

<p align="center">
  <img src="docs/onboarding.png" width="640" alt="Onboarding step 2 playing a two-person sample meeting with live bilingual subtitles">
</p>


### Linux

Requires Ubuntu 22.04 or 24.04 desktop (x86_64 or arm64). Download `Thoth-<version>-Linux.tar.gz` and run `tar xzf Thoth-<version>-Linux.tar.gz && thoth-linux/install.sh` in a terminal. Interpreting automatically creates a "Thoth Microphone" with no driver to install. Linux windows cannot hide from screen sharing, so the notes window indicates that it is visible when sharing your screen. To enable **Settings › General › Save meeting audio**, first install system third-party media formats (such as `ubuntu-restricted-extras`) to provide an AAC encoder. Turning on **Settings › Word list › Fix misheard words live** sends one extra text request per sentence.


### iPhone and iPad

Requires iOS / iPadOS 26+. The app is in public beta: install TestFlight from the App Store, then open [the invite link](https://testflight.apple.com/join/6qzpqJQf) on your iPhone or iPad. Speech is recognized on the device, and **Auto-detect** picks the language. Subtitles, translation and meeting records work without a key; live notes need a configured AI service.

It listens to the room through the microphone, and **Face-to-Face Interpreting** speaks the translation through the speaker (hands-free too). To hear another app, such as an X Space or a video, choose **Phone's sound** under **Audio source** and start the screen broadcast; call apps with echo cancellation come through silent, and what you say in a Space isn't included. It can't speak into other apps. Recordings and videos import from Files, Photos or the share sheet. Records use the Mac's format and export to Markdown, Word and SRT and it can remember people by voice. While listening, it shows in a Live Activity and the Dynamic Island; the Action Button, Control Center and Siri start it.

## Roadmap

In rough order of priority; feel free to open an Issue for what you'd like to see. See [docs/ROADMAP.md](docs/ROADMAP.md) for details.

- **Speaker recognition on the other platforms**: The Mac already remembers frequent coworkers' voices and recognizes them in later meetings; Linux comes next.
- **Notes without a key**: Generate meeting notes on supported Macs using Apple's on-device models.
- **iPhone and iPad on the App Store**: The app is in public beta on TestFlight now; an App Store listing comes next.

## Uninstall

Quit Thoth and drag it from the Applications folder to the Trash. Meeting records and recordings are in `~/Library/Application Support/Thoth` and can be deleted manually if no longer needed. To clear settings, run:

```bash
defaults delete work.0xnullpath.thoth
```

## Development

The Mac app only requires Xcode Command Line Tools (`xcode-select --install`) and has no third-party dependencies. On macOS 27, if `SwiftUIMacros` is reported missing, install full Xcode and run `sudo xcode-select -s /Applications/Xcode.app`. For building on other platforms, see [linux/README.md](linux/README.md) and [ios/AGENTS.md](ios/AGENTS.md).

```bash
scripts/build.sh            # dev build → build/Thoth.app ("Thoth Dev", runs alongside the release app)
open build/Thoth.app
scripts/package.sh          # package release DMG, zip, and SHA-256 checksums
```

See [AGENTS.md](AGENTS.md) for code architecture. The website source is in `site/` (generated by `scripts/site.py`), and release history is in [CHANGELOG.md](CHANGELOG.md) or on the [website changelog](https://thoth.0xnullpath.work/changelog/).

## License

This project is licensed under [Apache-2.0](LICENSE), derived from [Cicada](https://github.com/wquguru/cicada) (Apache-2.0). The BlackHole 2ch virtual microphone driver is licensed under the GPL; it is not bundled in the installer and is downloaded from its official URL when you click install. The built-in speech recognition engine is [SGLang-Omni](https://github.com/sgl-project/sglang-omni)'s native Qwen3-ASR server (Apache-2.0) running on [MLX](https://github.com/ml-explore/mlx) (MIT); the licences of its parts ship in the app under `Resources/engine/LICENSES`, and the model is fetched from Hugging Face only when you click download. The bundled voiceprint model is [WeSpeaker](https://github.com/wenet-e2e/wespeaker)'s ResNet34-LM trained on VoxCeleb (CC BY 4.0), converted to Core ML by `scripts/convert-voiceprint.py`.
