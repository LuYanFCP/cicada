<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Thoth 아이콘">
</p>

<h1 align="center">Thoth</h1>

<p align="center">
  어떤 회의도, 어떤 방송도 언어 장벽 없이.<br>
  알아듣고, 말하고, 기록합니다. Mac, Linux, iPhone, iPad에서 실시간 회의록, 이중 언어 기록, 자막, 동시통역을 제공합니다.
</p>

<p align="center">
  <a href="https://thoth.0xnullpath.work/ko/"><img src="https://img.shields.io/badge/%EC%9B%B9%EC%82%AC%EC%9D%B4%ED%8A%B8-thoth.0xnullpath.work-C98B2B?style=for-the-badge" alt="웹사이트: thoth.0xnullpath.work" height="36"></a>
  &nbsp;
  <a href="https://thoth.0xnullpath.work/ko/download/"><img src="https://img.shields.io/badge/%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-Mac%20·%20Linux%20·%20iPhone%20·%20iPad-15171C?style=for-the-badge" alt="Mac, Linux, iPhone, iPad 다운로드" height="36"></a>
  &nbsp;
  <a href="https://x.com/wquguru"><img src="https://img.shields.io/badge/%ED%8C%94%EB%A1%9C%EC%9A%B0-@wquguru-000000?style=for-the-badge&logo=x&logoColor=white" alt="X에서 @wquguru 팔로우" height="36"></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.4%2B-black" alt="macOS 14.4+">
  <img src="https://img.shields.io/badge/Ubuntu-22.04%2B-black" alt="Ubuntu 22.04+">
  <img src="https://img.shields.io/badge/iOS-26%2B-black" alt="iOS 26+">
  <img src="https://img.shields.io/badge/%EB%9D%BC%EC%9D%B4%EC%84%A0%EC%8A%A4-Apache--2.0-blue" alt="Apache-2.0">
</p>

<p align="center">⭐ 쓸 만하다면 나중에 다시 찾기 쉽게 Star를 눌러 주세요</p>

<p align="center"><a href="README.md">English</a> · <a href="README.zh-CN.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a></p>

> [!WARNING]
> **공지**: Thoth는 어떤 암호화폐, 토큰, NFT와도 관련이 없습니다. 코인을 발행한 적이 없고 앞으로도 발행하지 않습니다.

회의를 하거나 라이브 방송을 볼 때, Thoth는 실시간으로 이중 언어 자막을 보여주고 들으면서 체계적인 회의록을 작성합니다. 발언 차례가 되면 말하기 키(Mac은 오른쪽 `⌥`, 변경 가능)를 누른 채 말하면 상대방이 회의에서 바로 번역된 음성을 듣습니다. Thoth는 시스템 소리를 직접 읽기 때문에 회의에 봇을 넣지 않아 상대방은 전혀 눈치채지 못합니다. Apple silicon Mac에서는 인식이 모두 기기 안에서 이루어져 소리가 컴퓨터 밖으로 나가지 않습니다.

**사용 가능한 곳**: 컴퓨터에서 소리가 나는 모든 곳에서 쓸 수 있습니다. Tencent Meeting, Feishu, DingTalk, WeCom, Zoom, Teams, Google Meet, Webex, Discord, Telegram 음성 채팅은 물론 X Spaces, YouTube, Twitch, Bilibili 라이브, 팟캐스트 및 웹페이지도 지원합니다. iPhone과 iPad에서는 반향 제거를 쓰는 통화 앱이 화면 방송에서 무음으로 들어오므로 마이크로 회의실 소리를 들으세요.

<p align="center">
  <img src="docs/demo.gif" width="800" alt="YouTube에서 재생 중인 Bloomberg 영어 라이브 방송과 오른쪽의 Thoth가 실시간으로 정리한 중국어 회의록, 안건, 피시본 다이어그램, 하단의 이중 언어 자막">
</p>

## 지원 플랫폼

| 플랫폼 | 요구 사항 | 비고 |
|---|---|---|
| Mac | macOS 14.4 이상, Apple silicon / Intel | Apple silicon은 기기 내에서 인식합니다. Intel은 호환 음성 인식 또는 음성 이해 서비스를 설정해야 합니다. |
| Linux | Ubuntu 22.04 / 24.04 데스크톱 | 오디오 모델 설정 필요. 화면 공유 시 회의록 창이 보임. [linux/](linux/README.md) 참고 |
| iPhone / iPad | iOS / iPadOS 26+ | TestFlight 공개 베타. 기기 내 음성 인식(키 없이도 사용 가능). 마이크로 회의실을 듣고, 화면 방송으로 다른 앱 소리도 들음. 대면 통역. [아래](#iphone-및-ipad) 참고 |

설치 파일은 [웹사이트 다운로드 페이지](https://thoth.0xnullpath.work/ko/download/)와 [Releases](https://github.com/wquguru/cicada/releases)에서 받을 수 있습니다. iPhone·iPad 버전은 [TestFlight](https://testflight.apple.com/join/6qzpqJQf)에서 설치합니다. 모든 플랫폼이 버전 번호와 회의 기록 형식을 공유하며, 아래 기능은 Mac 버전을 기준으로 설명합니다.

## 주요 기능

### 실시간 회의록 및 이중 언어 기록

들으면서 요약, 안건 요점, 결론, 할 일, 피시본 다이어그램, 인명·용어집을 정리하며, 결론이나 할 일을 클릭하면 원래 발언으로 바로 이동합니다. `⌘F`로 검색하면 잘못 인식된 동음이의어까지 함께 찾아줍니다.

AI 서비스를 연결하면 잘못 들은 인명과 용어를 그 자리에서 고칩니다. 발음이 같은 오타는 바로 고치고, 낯선 이름은 먼저 한 번 물어본 뒤 "네"라고 답하면 그다음부터 자동으로 고칩니다. 자주 쓰는 단어는 설정의 "단어 목록"에 미리 붙여 넣을 수 있습니다. 회의 후에도 "이 줄 고치기…"로 회의 전체의 같은 오류를 한꺼번에 고칠 수 있으며 언제든 되돌릴 수 있습니다.

### 실시간 자막 및 언어 감지

상대방이 말하기 시작하면 몇 초 안에 언어를 감지해 시스템 언어로 번역하며, `⌃⌥S`로 표시 방식을 전환합니다. 자막 바는 누군가 말할 때만 나타나고 마우스를 올리면 자동으로 투명해져 시야를 가리지 않습니다. Apple silicon 탑재 macOS 26에서는 15~30초 뒤에 기기에서 다시 듣고 보정하여 오타와 빠진 글자를 고칩니다.

### 오프라인 및 하이브리드 회의

"마이크 켜기"를 누르면 현장의 말을 기록합니다. 하이브리드 회의도 이 버튼 하나로 됩니다. 컴퓨터 소리는 "온라인", 마이크는 "현장"으로 표시해 하나의 기록에 함께 남깁니다(macOS 14와 15에서는 마이크를 켜면 현장 소리만 듣습니다). 스피커를 쓸 때는 자동으로 중복을 제거하며, 이어폰을 끼면 양쪽이 동시에 말해도 모두 기록합니다. Linux도 규칙이 같습니다.

Mac에서는 버튼 옆 작은 화살표로 마이크(iPhone이나 회의용 마이크 등)만 따로 바꿀 수 있으며, 시스템 기본 설정은 건드리지 않습니다. 마이크로 들은 내용은 회의록에만 남고 회의로 보내지지 않습니다. 상대가 내 말을 듣게 하려면 아래 동시통역을 쓰세요.

### 동시통역

오른쪽 `⌥` 키를 누른 채 말하면 상대방이 회의 앱에서 번역된 음성을 듣습니다.

Mac에서는 "설정 › 동시통역"에서 "키 없이 말하기"를 켤 수도 있습니다. 회의를 듣는 동안 그냥 말을 꺼내면 회의 소리가 자동으로 줄고, 1초 멈추면 번역이 전달됩니다. 마이크를 켜 둔 동안에는 일시 정지되며, 주변에 사람이 있으면 다른 사람의 말이 내 말로 처리되지 않도록 다시 키 입력 방식으로 바꾸는 것이 좋습니다.

Mac에서 동시통역을 켜면 마이크가 BlackHole 2ch로 바뀝니다. 앱에서 설치를 안내합니다. 시스템 음성을 선택하거나 서비스에서 지원하는 음성 합성 모델과 음성 ID를 입력하세요.

<p align="center">
  <img src="docs/interpreting.png" width="640" alt="말하기 키, 대상 언어, 기기 내 음성 및 가상 마이크를 선택하는 Mac 동시통역 설정">
</p>

### 회의 기록

이중 언어 기록, 회의록, 원본 녹음은 모두 기기에 저장됩니다. 아무 문장이나 클릭하면 그 위치부터 다시 들을 수 있고, 글자가 강조되며 함께 스크롤됩니다. 기기 내 성문 모델이 화자를 자동으로 구분하며(텍스트 모델을 설정하면 이름도 채움), 잘못 구분되면 언제든 이름을 바꾸거나 합칠 수 있습니다. Mac에서는 화자에게 이름을 붙이고 "이 목소리 기억"을 누르면(먼저 상대에게 알려 주세요) 이후 회의에서 바로 알아봅니다. 성문은 이 Mac에만 저장되며 "설정 › 일반 › 발화자 기억"에서 관리하거나 삭제할 수 있습니다. 현재 기록에 남는 내 발언은 말하기 키를 누르고 말한 내용뿐이며, 회의에서 바로 말한 부분은 [로드맵](#로드맵)을 참고하세요.

회의 후 회의록을 추가로 생성하거나 메인 창에서 요약·결론·할 일을 클릭해 바로 고치고, 언어를 잘못 골랐다면 녹음으로 "다시 받아쓰기"를 할 수 있으며, Markdown, Word, SRT 자막으로 내보내거나, "파일 › 녹음 또는 동영상 가져오기…"로 로컬 오디오·비디오를 변환할 수 있습니다. Mac의 "회의록 복사하기"(⇧⌘C)는 Feishu, Notion, Word에 붙이면 제목·목록·피시본 다이어그램이 그대로 들어가고, 채팅창에는 Markdown으로 붙습니다. "설정 › 일반 › 폴더에 저장"을 켜면 회의마다 Markdown(앞부분에 에이전트용 frontmatter 포함)으로 Obsidian 보관함 등의 폴더에 자동 저장되고, 이름을 바꾸거나 다시 정리하면 파일도 함께 갱신됩니다.


Mac의 **설정 › 일반 › 캘린더 회의 이름 사용**을 켜고 캘린더 접근을 허용하세요. 기록을 시작할 때 진행 중인 시간 지정 일정이 하나면 Thoth가 회의 이름을 저장합니다. 기록 이름을 바꾼 뒤에도 원래 회의 이름으로 회의 기록이나 MCP에서 회의록을 찾을 수 있습니다. Exchange 계정 동기화 등으로 Apple 캘린더에 표시되는 Outlook 및 Teams 회의도 포함됩니다. 일정이 겹치면 평소처럼 기록 이름을 정합니다.

Mac과 Linux에서는 **설정 › 일반 › 회의 MCP › MCP 설정 복사**를 눌러 에이전트의 로컬 MCP 설정에 붙여 넣으세요. 명령과 인수를 따로 입력하는 경우 복사한 경로를 명령에, `--mcp`를 인수에 입력합니다. “지난 출시 회의에서 무엇을 결정했고, 각 후속 작업은 누가 맡았어?”라고 물어볼 수 있습니다. 연결한 에이전트는 이 Thoth에 저장된 모든 회의를 검색하고 회의록과 이중 언어 대화록을 읽을 수 있습니다. Thoth를 종료한 후에도 이용할 수 있습니다.

<p align="center">
  <img src="docs/records.png" width="640" alt="구분된 화자 이름과 문장별 영중 이중 언어 기록이 표시된 회의 기록 창">
</p>

## 개인정보 보호 및 권한

**Apple silicon Mac**은 기본적으로 기기에서 음성을 인식합니다. 인식한 텍스트는 선택한 번역 및 회의록 서비스로 전송됩니다. 원격 음성 인식이나 음성 이해를 켜면 해당 서비스로 음성이 전송됩니다. 녹음과 회의 기록은 Mac에 저장됩니다.

**iPhone과 iPad**는 기기에서 음성을 인식합니다. 키 없이도 자막, 번역, 회의 기록을 사용할 수 있습니다. 실시간 회의록에는 설정한 텍스트 모델을 사용합니다.

**Intel Mac과 Linux**는 설정한 인식 또는 음성 이해 서비스에 음성 구간을 보냅니다. LAN 서버도 사용할 수 있습니다. 녹음과 회의 기록은 기기에 저장됩니다.

Mac 버전은 필요한 기능을 쓸 때만 권한을 요청하며, 거부해도 다른 기능은 문제없이 작동합니다.

| 권한 | 용도 | 허용하지 않을 경우 |
|---|---|---|
| 시스템 오디오 녹음(화면 및 시스템 오디오 녹음) | 시스템 소리를 듣고 자막 생성, 화면은 녹화하지 않음 | 자막과 회의록 사용 불가 |
| 마이크 | 길게 눌러 말하기나 "키 없이 말하기"로 동시통역, "마이크 켜기"를 눌러 회의실 소리 듣기 | 말하기 번역 및 회의실 듣기 불가 |
| 입력 모니터링 | 오른쪽 `⌥` 키 입력 감지(가로채거나 다른 키를 기록하지 않음) | `⌃`/`⌘` 조합 키로 바꾸면 권한 불필요 |
| 관리자 암호 | 가상 마이크 BlackHole 2ch 설치(한 번만 물어봄) | 상대방이 동시통역을 들을 수 없음, 나머지는 정상 작동 |

- **투명한 네트워크 연결**: 번역(`translate.googleapis.com`), 설정한 AI 서비스(예: `api.example.com`), Apple 공증을 받은 BlackHole 드라이버 다운로드(SHA-256 대조), 다운로드를 클릭했을 때 내장 엔진의 음성 모델 받기(Hugging Face에서, 연결되지 않으면 미러 `hf-mirror.com`에서, 역시 SHA-256 대조), 하루 한 번 GitHub 업데이트 확인에만 인터넷에 연결합니다. 통계 수집이나 추적 코드, 자체 서버가 없습니다.
- **로컬 데이터 저장**: 기록과 녹음은 `~/Library/Application Support/Thoth`에 저장됩니다. API 키는 현재 시스템 계정만 읽을 수 있으며 Time Machine과 로그에 들어가지 않습니다.
- **화면 녹화 방지**: Mac에서 화면 공유, 화면 기록, 스크린샷에 회의록 창이 찍히지 않습니다. 시연 영상을 녹화하려면 "화면 공유 시 상대방에게 표시"를 수동으로 켜면 됩니다.

## 사용 모델

아래는 Apple silicon Mac 기준 구성입니다. 자체 서비스("기타(OpenAI 호환)")를 쓸 때는 "설정 › AI 서비스"에서 "음성과 텍스트를 내 서비스로만 전송"을 켜면 Google을 전혀 거치지 않습니다.

| 기능 | 설정한 서비스 | 대체 수단 |
|---|---|---|
| 음성 인식, 언어 감지 | Apple `SpeechAnalyzer` / `SpeechTranscriber`(기기 내); macOS 14.4–15는 `SFSpeechRecognizer`(기기 내, 받아쓰기 켜야 함); 이 Mac에서 실행하는 Qwen3-ASR도 가능(아래 참고) | 왼쪽과 같음 |
| 끝난 문장 번역 | 설정한 텍스트 모델 | Google 번역 → Apple `Translation`(기기 내, macOS 26 전용) |
| 말하는 중인 문장 번역 | Google 번역 | 원문만 표시, 말이 끝나면 전체 문장 번역으로 교체 |
| 실시간 회의록, 회의 후 전체본 | 설정한 텍스트 모델 | 사용 불가 |
| 연결 확인 | 입력한 모델로 예문 번역 | — |
| 동시통역 음성 이해 | `input_audio` 지원 오디오 모델 | 기기 내 인식 후 번역 |
| 동시통역 음성 출력 | `/audio/speech` 합성 모델 및 음성 ID | Mac 시스템 음성 |
| 화자 구분 | WeSpeaker ResNet34-LM(앱에 포함, 기기 내 Core ML 실행) | 왼쪽과 같음 |

Mac의 설정 › AI 서비스에서 번역·회의록, 음성 인식, 음성 이해에 각각 다른 서비스를 지정할 수 있습니다. 서비스별 기본 URL, 모델 ID, 키를 입력하세요. 모델 목록을 불러오거나 ID를 직접 입력할 수 있습니다. 문장 중간 자막은 기존 번역 경로를 사용합니다.

음성 이해는 채팅 요청의 `input_audio`로 WAV를 보냅니다. 별도 인식 서비스에는 `/audio/transcriptions`를 사용합니다. 원격 음성 출력에는 합성 모델, 음성 ID, 해당 주소의 키를 설정하세요. Apple 기기에서는 시스템 음성도 선택할 수 있습니다.

**음성 인식**은 Apple 실리콘 Mac에서 기본적으로 기기 내에서 처리합니다. 중국어, 방언, 여러 언어가 섞인 말을 더 정확하게 인식하려면 **기능별 서비스 › 음성 인식**에서 **내장**을 고르는 것이 가장 간편합니다(macOS 15 이상). Thoth에는 Qwen3-ASR 엔진이 들어 있어 **모델 다운로드**(1.7B 약 2.5 GB, 메모리를 아끼는 0.6B 약 0.7 GB)만 클릭하면 됩니다. 따로 설치할 것이 없고, 회의 음성이 이 Mac 밖으로 나가지 않습니다. 엔진은 회의가 시작될 때 불러오고 끝난 지 2분 뒤에 메모리를 돌려주며, 시작되지 않으면 자동으로 기기 내 인식으로 돌아갑니다.

**내 서비스**로 바꿔 인식 서버를 직접 실행할 수도 있습니다. 추천하는 방법은 이 Mac에서 [mlx-audio](https://github.com/Blaizzy/mlx-audio)로 Qwen3-ASR을 실행하는 것으로, 기본 서비스가 무엇이든 회의 음성은 이 Mac 밖으로 나가지 않습니다. 터미널에서 한 번 설치하고 시작하세요:

```bash
uv tool install --upgrade "mlx-audio[stt,server]"   # uv가 없으면: pip3 install -U "mlx-audio[stt,server]"(Python 3.10 이상)
mlx_audio.server --port 8000
```

그다음 **기능별 서비스 › 음성 인식**에서 **내 서비스**를 고르세요. 주소 `http://localhost:8000/v1`와 모델 `mlx-community/Qwen3-ASR-1.7B-8bit`가 이미 채워져 있으니 **저장 및 확인**을 클릭하면 됩니다. 처음에는 약 2.5 GB의 모델을 내려받느라 몇 분 걸립니다. 메모리를 아끼려면 `mlx-community/Qwen3-ASR-0.6B-8bit`(약 1 GB)를 쓰세요. M4 Pro에서 측정해 보니 모델을 불러온 뒤에는 9초 분량의 말을 약 0.5초 만에 인식합니다. 서버가 이 Mac이나 로컬 네트워크에 있으면 말하는 도중에도 초안이 약 1초마다 표시되고, 문장이 끝나면 확정된 문장으로 바뀝니다. 다음 회의부터 인식에 쓰이며, 서버가 꺼져 있거나 연결되지 않으면 자동으로 기기 내 인식으로 돌아갑니다. 처음 확인할 때 모델을 찾을 수 없다고 나오면 대개 다운로드에 실패한 것이니, 서버를 실행한 터미널 창의 오류를 확인하세요. 프록시를 거쳐 큰 파일을 내려받지 못하면 `HF_HUB_DISABLE_XET=1`을 붙여 시작합니다. `/audio/transcriptions`를 지원하는 서버라면 모두 쓸 수 있고(vLLM의 Qwen3-ASR, Whisper 등), 로컬 네트워크 주소는 http도 됩니다. MLX는 Apple 실리콘에서만 실행되므로 Intel Mac에서는 로컬 네트워크의 다른 Apple 실리콘 Mac을 지정할 수 있습니다(그쪽에서 `--host 0.0.0.0`을 붙여 시작). 예전에 **기타 (OpenAI 호환)**에서 설정한 음성 인식은 자동으로 이곳으로 옮겨집니다. 단계는 웹사이트의 [설정 페이지](https://thoth.0xnullpath.work/ko/start/#local-asr)에도 있습니다.

## AI 서비스 연결

1. 설정 › AI 서비스에서 `/v1` 등의 경로를 포함한 OpenAI 호환 기본 URL을 입력합니다.
2. 모델 ID와 해당 주소용 키를 입력합니다. 로컬 또는 LAN 서버에는 HTTP를 사용할 수 있고 키를 생략할 수 있습니다.

3. 저장하고 연결을 확인합니다. 서비스에 `/models`가 없어도 입력한 모델 ID를 쓸 수 있습니다. 키는 기기 내 비공개 파일에 저장되며 프로토콜, 호스트, 포트에 연결됩니다. Mac과 iOS에서는 OpenAI, OpenRouter, ZenMux 프리셋도 쓸 수 있습니다. Linux에서는 OpenRouter, ZenMux 또는 호환 URL을 선택하세요.

## 시스템 요구 사항 및 설치

설치 파일은 모두 [Releases 페이지](https://github.com/wquguru/cicada/releases/latest)나 [웹사이트](https://thoth.0xnullpath.work/ko/)에 있으며, Releases의 `checksums.txt`로 SHA-256을 대조할 수 있습니다. 문의 사항은 X에서 개발자 [@wquguru](https://x.com/wquguru)에게 연락해 주세요.

### Mac

macOS 14.4 이상(Apple silicon 및 Intel 지원)이 필요합니다. Apple silicon의 경우 macOS 14.4–15에서는 먼저 시스템 설정 › 키보드에서 "받아쓰기"를 켜고 들을 언어를 추가해야 하며, macOS 26에서는 새 기기 내 모델을 바로 쓰므로 받아쓰기를 켤 필요가 없습니다. Intel Mac에서는 설정한 인식 서비스를 사용합니다.

`Thoth-<버전>-macOS-AppleSilicon.dmg` 또는 `Thoth-<버전>-macOS-Intel.dmg`를 내려받아 응용 프로그램 폴더로 끌어다 놓으세요(`shasum -a 256 Thoth-*.dmg`로 검증 가능). Apple 서명과 공증을 받아 더블클릭하면 바로 열립니다. 초기 안내에 따라 권한을 켜고 샘플 회의를 들어보면 됩니다.

<p align="center">
  <img src="docs/onboarding.png" width="640" alt="2인 샘플 회의를 재생하며 실시간 이중 언어 자막을 보여주는 초기 안내 2단계">
</p>


### Linux

Ubuntu 22.04 또는 24.04 데스크톱 버전(x86_64 또는 arm64)이 필요합니다. `Thoth-<버전>-Linux.tar.gz`를 내려받아 터미널에서 `tar xzf Thoth-<버전>-Linux.tar.gz && thoth-linux/install.sh`를 실행하세요. 동시통역은 드라이버 설치 없이 "Thoth 마이크"를 자동으로 만듭니다. Linux 창은 화면 공유를 피할 수 없어 회의록 창에 "화면 공유 시 이 창이 보입니다"라고 표시됩니다. "설정 › 일반 › 회의 녹음 저장"을 켜려면 AAC 인코더를 제공하는 시스템 서드파티 미디어 형식(예: `ubuntu-restricted-extras`)을 먼저 설치해야 합니다. "설정 › 단어 목록 › 회의 중 잘못 들은 단어 고치기"를 켜면 문장마다 텍스트 요청을 한 번 더 보냅니다.


### iPhone 및 iPad

iOS / iPadOS 26 이상이 필요합니다. 지금은 공개 베타입니다. App Store에서 TestFlight를 설치한 뒤 iPhone이나 iPad에서 [초대 링크](https://testflight.apple.com/join/6qzpqJQf)를 여세요. 음성은 기기에서 인식하며 "자동 감지"가 언어를 알아냅니다. 키 없이도 자막, 번역, 회의 기록을 쓸 수 있고, 실시간 회의록에는 설정한 AI 서비스가 필요합니다.

마이크로 회의실 소리를 듣고, "대면 통역"은 번역을 스피커로 읽어 줍니다(핸즈프리도 지원). X Spaces나 동영상 등 다른 앱 소리를 들으려면 "소리 입력"에서 "휴대폰 소리"를 고르고 화면 방송을 시작하세요. 반향 제거를 쓰는 통화 앱은 무음으로 들어오며, Space에서 내가 한 말은 포함되지 않습니다. 다른 앱으로 말을 보낼 수는 없습니다. 녹음과 동영상은 "파일", 사진, 공유 메뉴에서 가져올 수 있습니다. 회의 기록은 Mac과 같은 형식이며 Markdown, Word, SRT로 내보내거나 공유 링크를 만들 수 있고, 사람의 목소리를 기억할 수도 있습니다. 듣는 동안 실시간 현황과 Dynamic Island에 표시되며, 동작 버튼, 제어 센터, Siri로 시작할 수 있습니다.

## 로드맵

우선순위 순이며, 원하는 항목이 있다면 Issue로 남겨 주세요. 자세한 내용은 [docs/ROADMAP.md](docs/ROADMAP.md)를 참고하세요.

- **다른 플랫폼의 성문 인식**: Mac은 이미 자주 회의하는 동료의 목소리를 기억해 다음 회의에서 자동으로 인식합니다. Linux도 이어서 지원.
- **키 없이 쓰는 회의록**: 지원되는 Mac에서 Apple 기기 내 모델로 회의록 정리.
- **iPhone 및 iPad App Store 출시**: 지금은 TestFlight 공개 베타이며, 다음은 App Store 출시.

## 제거

Thoth를 종료하고 응용 프로그램 폴더에서 휴지통으로 끌어다 놓으면 됩니다. 회의 기록과 녹음은 `~/Library/Application Support/Thoth`에 있으며 필요 없으면 수동으로 지우세요. 설정을 지우려면 다음을 실행하세요.

```bash
defaults delete work.0xnullpath.thoth
```

## 개발

Mac 버전은 Xcode Command Line Tools(`xcode-select --install`)만 설치하면 되며 서드파티 의존성이 없습니다. macOS 27에서 `SwiftUIMacros` 누락 오류가 나면 전체 Xcode를 설치하고 `sudo xcode-select -s /Applications/Xcode.app`을 실행하세요. 다른 플랫폼 빌드는 [linux/README.md](linux/README.md)와 [ios/AGENTS.md](ios/AGENTS.md)를 참고하세요.

```bash
scripts/build.sh            # 개발 버전 빌드 → build/Thoth.app (이름은 Thoth Dev, 정식 버전과 동시 실행 가능)
open build/Thoth.app
scripts/package.sh          # 정식 버전 DMG, zip 및 SHA-256 체크섬 패키징
```

코드 아키텍처는 [AGENTS.md](AGENTS.md)에 있으며, 웹사이트 소스는 `site/`(`scripts/site.py`로 생성)에 있고, 업데이트 내역은 [CHANGELOG.md](CHANGELOG.md) 또는 [웹사이트 변경 로그](https://thoth.0xnullpath.work/ko/changelog/)에서 볼 수 있습니다.

## 라이선스

이 프로젝트는 [Apache-2.0](LICENSE) 라이선스로 공개되어 있으며, [Cicada](https://github.com/wquguru/cicada)(Apache-2.0)에서 파생되었습니다. 가상 마이크 드라이버 BlackHole 2ch는 GPL 라이선스를 따르며 설치 패키지에 포함되지 않고 설치를 누를 때 공식 주소에서 내려받습니다. 내장 음성 인식 엔진은 [SGLang-Omni](https://github.com/sgl-project/sglang-omni)(Apache-2.0)의 네이티브 Qwen3-ASR 서버이며 [MLX](https://github.com/ml-explore/mlx)(MIT) 위에서 실행됩니다. 각 부분의 라이선스는 앱의 `Resources/engine/LICENSES`에 들어 있고, 모델은 다운로드를 클릭할 때만 Hugging Face에서 받습니다. 포함된 성문 모델은 [WeSpeaker](https://github.com/wenet-e2e/wespeaker)가 VoxCeleb으로 학습한 ResNet34-LM(CC BY 4.0 라이선스)이며 `scripts/convert-voiceprint.py`로 Core ML로 변환했습니다.
