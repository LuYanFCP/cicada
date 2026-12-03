import Foundation
import Testing
@testable import Cicada

final class AIStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply: (Int, String) = (200, "")
    nonisolated(unsafe) static var seen: [(at: Date, body: [String: Any], url: URL?, authorization: String?, method: String?)] = []
    nonisolated(unsafe) static var raw: [Data] = []
    nonisolated(unsafe) static var sent: [(host: String, auth: String?)] = []
    nonisolated(unsafe) static var respond: (([String: Any]) -> (Int, String))?
    private static let lock = NSLock()

    static func reset(_ status: Int = 200, _ body: String) {
        lock.withLock { reply = (status, body); seen = []; raw = []; sent = []; respond = nil }
    }

    static func chatReply(_ text: String, finish: String? = "stop") -> String {
        var choice: [String: Any] = ["message": ["content": text]]
        if let finish { choice["finish_reason"] = finish }
        return String(data: try! JSONSerialization.data(withJSONObject: ["choices": [choice]]), encoding: .utf8)!
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var data = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
            stream.close()
        }
        let body = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let (status, text) = Self.lock.withLock {
            Self.seen.append((Date(), body, request.url, request.value(forHTTPHeaderField: "Authorization"), request.httpMethod))
            Self.raw.append(data)
            Self.sent.append((request.url?.host ?? "", request.value(forHTTPHeaderField: "Authorization")))
            return Self.respond?(body) ?? Self.reply
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor @Suite(.serialized) struct AIClientTests {
    let folder: URL

    init() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("cicada-key-\(UUID().uuidString)")
        AIKey.folderOverride = folder
    }

    private func client() -> AIClient {
        let ai = AIClient()
        ai.config = { AIConfig(provider: .openrouter, base: AIProvider.openrouter.base, textModel: "text-fixture",
                               voiceModel: "voice-fixture", voiceBase: AIProvider.openrouter.base, audioChatModel: "audio-fixture") }
        ai.saveKey("sk-test-0000000000", for: ai.config())
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AIStub.self]
        ai.session = URLSession(configuration: config)
        return ai
    }

    @Test func changingCustomOriginNeverReusesTheSavedToken() async throws {
        let ai = customClient()
        let original = ai.config()
        #expect(ai.saveKey("fixture-token", for: original))
        let other = AIConfig.sentence(base: "https://another.example/v1", model: "manual")
        AIStub.reset(404, "{}")
        await #expect(throws: AIClient.Failure.noKey) { try await ai.availableTextModels(for: other, key: "") }
        #expect(AIStub.seen.isEmpty)
        ai.config = { other }
        #expect(ai.key == nil)
        ai.config = { original }
        #expect(ai.key == "fixture-token")
    }

    @Test func migrationRetriesOnlyAgainstTheOriginalSavedEndpoint() throws {
        let name = "thoth-fixture-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("ling", forKey: "aiProvider")
        defaults.set("https://original.example/v1", forKey: "aiCustomBase")
        AIKey.save("existing-custom", "custom")
        let old = folder.appendingPathComponent("ling-api-key")
        try Data("legacy-only".utf8).write(to: old)
        let target = AIKey.bound("custom", to: "https://original.example:443")
        let blocked = folder.appendingPathComponent("ai-key-" + target)
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        AIKey.migrateSettings(defaults)
        #expect(!defaults.bool(forKey: "endpointKeysMigrated"))
        defaults.set("https://replacement.example/v1", forKey: "aiCustomBase")
        try FileManager.default.removeItem(at: blocked)
        AIKey.migrateSettings(defaults)
        #expect(defaults.bool(forKey: "endpointKeysMigrated") && defaults.string(forKey: "aiProvider") == "custom")
        #expect(AIKey.read(target) == "existing-custom")
        #expect(AIKey.read(AIKey.bound("custom", to: "https://replacement.example:443")) == nil)
        #expect(try Data(contentsOf: old) == Data("legacy-only".utf8))
    }

    @Test func separateSpeechEndpointGetsOnlyItsOwnCredential() async throws {
        let ai = customClient()
        var c = ai.config()
        c.voiceModel = "fixture-tts"
        c.voiceBase = URL(string: "https://voice.example/v1")
        ai.config = { c }
        ai.saveKey("main-token", for: c)
        AIStub.reset(200, "abcd")
        await #expect(throws: AIClient.Failure.noKey) {
            for try await _ in ai.speech("Translation") {}
        }
        #expect(AIStub.sent.isEmpty)
        var voice = c
        voice.base = c.voiceBase
        ai.saveKey("voice-token", for: voice)
        for try await _ in ai.speech("Translation", voice: "alloy") {}
        #expect(AIStub.sent.map(\.auth) == ["Bearer voice-token"])
        #expect(AIStub.seen.first?.url?.absoluteString == "https://voice.example/v1/audio/speech")
    }

    @Test func legacyTokenLimitIsRetriedOnlyOnAnExplicitRejection() async throws {
        let ai = customClient()
        AIStub.reset(200, "")
        AIStub.respond = { body in
            body["max_completion_tokens"] == nil ? (200, AIStub.chatReply("ok")) :
                (400, #"{"error":{"param":"max_completion_tokens","code":"unsupported_parameter"}}"#)
        }
        for _ in 0..<2 { _ = try await ai.chat(content: "x", instruction: "y", priority: .translate) }
        #expect(AIStub.seen.map { $0.body["max_tokens"] != nil } == [false, true, true])
        AIStub.reset(400, #"{"error":{"message":"invalid model"}}"#)
        await #expect(throws: AIClient.Failure.http(400)) { try await ai.chat(content: "x", instruction: "y", priority: .translate) }
        #expect(AIStub.seen.count == 1)
    }

    // MARK: Custom service

    private func customClient() -> AIClient {
        let ai = client()
        ai.config = { AIConfig(provider: .custom, base: URL(string: "http://localhost:9/v1/"), textModel: "m") }
        return ai
    }

    private func sentenceClient(checksJSON: Bool = false) -> AIClient {
        let sentence = AIClient(keyNamespace: "sentence", checksJSON: checksJSON)
        sentence.config = {
            AIConfig(provider: .custom, base: URL(string: "https://translation.example.com/v1/"), textModel: "sentence-model")
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AIStub.self]
        sentence.session = URLSession(configuration: config)
        return sentence
    }

    private func audioClient() -> AIClient {
        let audio = AIClient(keyNamespace: "audio", checksJSON: false, checksAudio: true)
        audio.config = { AIConfig.audio(base: "https://audio.example.com/v1", model: "omni-model") }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AIStub.self]
        audio.session = URLSession(configuration: config)
        return audio
    }

    @Test func audioUnderstandingKeepsItsKeySeparateFromTextAndMainService() async throws {
        let mainClient = client()
        AIKey.save("sk-text-service", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        AIKey.save("sk-other-custom", "custom")
        let audio = audioClient()
        #expect(audio.key == nil)
        AIStub.reset(200, AIStub.chatReply("OK"))
        #expect(audio.saveKey("  sk-audio-only\n", for: audio.config()))
        #expect(audio.key == "sk-audio-only")
        #expect(mainClient.key == "sk-test-0000000000")
        #expect(AIKey.read(AIKey.bound("sentence-custom", to: "https://translation.example.com:443")) == "sk-text-service" && AIKey.read("custom") == "sk-other-custom")
        let file = folder.appendingPathComponent("ai-key-" + AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        audio.config = { AIConfig.audio(base: "https://api.openai.com/v1", model: "gpt-audio") }
        #expect(audio.key == nil)
        #expect(audio.saveKey("sk-openai-audio", for: audio.config()))
        #expect(AIKey.read("audio-openai") == "sk-openai-audio" && AIKey.read(AIKey.bound("audio-custom", to: "https://audio.example.com:443")) == "sk-audio-only")
        audio.removeKey()
        #expect(audio.key == nil && AIKey.read(AIKey.bound("audio-custom", to: "https://audio.example.com:443")) == "sk-audio-only")
        #expect(mainClient.key == "sk-test-0000000000" && AIKey.read(AIKey.bound("sentence-custom", to: "https://translation.example.com:443")) == "sk-text-service")
    }

    @Test func audioMessagesUseOpenAIInputAudio() async throws {
        let audio = audioClient()
        AIKey.save("sk-audio-only", AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        let wav = CloudHearing.wav(Array(repeating: 0, count: 16000))
        AIStub.reset(200, AIStub.chatReply("Heard."))
        _ = try await audio.chat(content: "Interpret the audio.", instruction: "Reply.", priority: .speak, audio: wav)
        let request = try #require(AIStub.seen.first)
        #expect(request.body["model"] as? String == "omni-model")
        #expect(request.url?.absoluteString == "https://audio.example.com/v1/chat/completions")
        #expect(request.authorization == "Bearer sk-audio-only")
        let messages = try #require(request.body["messages"] as? [[String: Any]])
        #expect(messages.first?["role"] as? String == "system")
        #expect(messages.first?["content"] as? String == "Interpret the audio.")
        let content = try #require(messages.last?["content"] as? [[String: Any]])
        #expect(content.contains { $0["type"] as? String == "text" && $0["text"] as? String == "Reply." })
        let part = try #require(content.first { $0["type"] as? String == "input_audio" })
        let input = try #require(part["input_audio"] as? [String: String])
        #expect(input["data"] == wav.base64EncodedString() && input["format"] == "wav")
        #expect(!content.contains { $0["type"] as? String == "audio_url" })
    }

    @Test func checkingAnAudioModelActuallySendsOneSecondOfAudio() async throws {
        let audio = audioClient()
        AIKey.save("sk-audio-only", AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        AIStub.reset(200, AIStub.chatReply("OK"))
        await audio.check()
        #expect(audio.aiCheck.passed && !audio.aiCheck.running)
        let request = try #require(AIStub.seen.first { $0.body["model"] as? String == "omni-model" })
        let messages = try #require(request.body["messages"] as? [[String: Any]])
        let content = try #require(messages.last?["content"] as? [[String: Any]])
        let part = try #require(content.first { $0["type"] as? String == "input_audio" })
        let input = try #require(part["input_audio"] as? [String: String])
        let wav = try #require(input["data"].flatMap { Data(base64Encoded: $0) })
        #expect(input["format"] == "wav" && wav.count == 32044)
        #expect(wav.prefix(4) == Data("RIFF".utf8))
        #expect(request.url?.host == "audio.example.com" && request.authorization == "Bearer sk-audio-only")
        #expect(request.body["response_format"] == nil)
    }

    @Test func aRejectedAudioReplyEndsTheCheckAndCanBeRetried() async {
        let audio = audioClient()
        AIKey.save("sk-audio-only", AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        AIStub.reset(200, AIStub.chatReply(""))
        await audio.check()
        #expect(!audio.aiCheck.running && audio.aiCheck.failure?.reason == .noJSON)
        #expect(audio.aiCheck.hear?.ok == false && audio.keyState != .checking)

        AIStub.reset(200, AIStub.chatReply("OK"))
        await audio.check()
        #expect(!audio.aiCheck.running && audio.aiCheck.passed && audio.aiCheck.hear?.ok == true)
    }

    @Test func browsingAnUnsavedAudioEndpointKeepsTheActiveRouteAndCredentials() async throws {
        let audio = audioClient()
        AIKey.save("sk-active-audio", AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        AIStub.reset(200, AIStub.chatReply("OK"))
        await audio.check()
        AIStub.reset(200, #"{"data":[{"id":"active-omni","input_modalities":["audio"],"output_modalities":["text"]}]}"#)
        await audio.fetchCatalog()
        let active = audio.config()
        let state = audio.keyState
        let check = audio.aiCheck
        let catalog = audio.catalog
        #expect(check.passed && catalog == ["active-omni"])
        let keyFile = folder.appendingPathComponent("ai-key-" + AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        let persistedKey = try Data(contentsOf: keyFile)
        let draft = AIConfig.audio(base: "https://draft.example.com/v1", model: "")

        AIStub.reset(200, #"{"data":[{"id":"draft-omni","input_modalities":["audio"],"output_modalities":["text"]},{"id":"draft-tts"}]}"#)
        #expect(try await audio.availableAudioModels(for: draft, key: "  sk-unsaved-draft\n") == ["draft-omni"])
        let request = try #require(AIStub.seen.first)
        #expect(request.method == "GET" && request.url?.absoluteString == "https://draft.example.com/v1/models")
        #expect(request.authorization == "Bearer sk-unsaved-draft" && request.body.isEmpty)
        #expect(audio.config() == active && audio.catalog == catalog && audio.keyState == state && audio.aiCheck == check)
        #expect(try Data(contentsOf: keyFile) == persistedKey)

        AIStub.reset(401, "{}")
        await #expect(throws: AIClient.Failure.invalidKey) {
            try await audio.availableAudioModels(for: draft, key: "sk-active-audio")
        }
        #expect(AIStub.seen.last?.url?.host == "draft.example.com")
        #expect(audio.config() == active && audio.catalog == catalog && audio.keyState == state && audio.aiCheck == check)
        #expect(audio.key == "sk-active-audio")
        #expect(try Data(contentsOf: keyFile) == persistedKey)
    }

    @Test func browsingAnUnsavedTextEndpointFindsChatModelsWithoutSavingTheDraft() async throws {
        let text = sentenceClient(checksJSON: true)
        AIKey.save("sk-active-text", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        let active = text.config()
        let state = text.keyState
        let keyFile = folder.appendingPathComponent("ai-key-" + AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        let persistedKey = try Data(contentsOf: keyFile)
        let draft = AIConfig.sentence(base: "https://draft-text.example.com/v1", model: "")
        AIStub.reset(200, #"{"data":[{"id":"chat-model","output_modalities":["text"]},{"id":"voice-tts","output_modalities":["audio"]},{"id":"text-embedding-3-small"}]}"#)
        #expect(try await text.availableTextModels(for: draft, key: "  sk-unsaved-text\n") == ["chat-model"])
        let request = try #require(AIStub.seen.first)
        #expect(request.method == "GET" && request.url?.absoluteString == "https://draft-text.example.com/v1/models")
        #expect(request.authorization == "Bearer sk-unsaved-text" && request.body.isEmpty)
        #expect(text.config() == active && text.key == "sk-active-text" && text.keyState == state)
        #expect(text.catalog.isEmpty)
        #expect(try Data(contentsOf: keyFile) == persistedKey)
    }

    @Test func configuredAudioHearsAndInterpretsWhileMainServiceStillGeneratesTheVoice() async throws {
        let mainClient = client()
        let audio = audioClient()
        AIKey.save("sk-audio-only", AIKey.bound("audio-custom", to: "https://audio.example.com:443"))
        let transcript = "LANG: zh-CN\nORIGINAL: 我们周五发布。\nTRANSLATION: We ship on Friday."
        AIStub.reset(200, "")
        AIStub.respond = { body in
            body["model"] as? String == "voice-fixture" ? (200, "0123456789") : (200, AIStub.chatReply(transcript))
        }
        let translator = TranslationService(ai: mainClient)
        translator.audioClient = { audio }
        let wav = CloudHearing.wav(Array(repeating: 0, count: 16000))
        let interpretation = await translator.interpret(wav: wav, source: "zh-CN", target: "en", trace: TranslateTrace())
        #expect(interpretation?.original == "我们周五发布。" && interpretation?.translation == "We ship on Friday.")
        let heard = try await translator.hear(wav: wav, seconds: 1, target: "en", hint: "zh-CN")
        #expect(heard?.lang == "zh-CN" && heard?.translation == "We ship on Friday.")
        var chunks = 0
        for try await _ in mainClient.speech("We ship on Friday.") { chunks += 1 }
        #expect(chunks == 1)
        translator.audioClient = { nil }
        _ = await translator.interpret(wav: wav, source: "zh-CN", target: "en", trace: TranslateTrace())
        #expect(AIStub.seen.compactMap { $0.body["model"] as? String } == ["omni-model", "omni-model", "voice-fixture", "audio-fixture"])
        #expect(AIStub.seen.compactMap { $0.url?.host } == ["audio.example.com", "audio.example.com", "openrouter.ai", "openrouter.ai"])
        #expect(AIStub.seen.compactMap(\.authorization) == ["Bearer sk-audio-only", "Bearer sk-audio-only", "Bearer sk-test-0000000000", "Bearer sk-test-0000000000"])
    }

    @Test func sentenceKeysStaySeparateFromMainAndOtherCustomServices() async throws {
        AIKey.save("sk-original-main", "openrouter")
        AIKey.save("sk-original-custom", "custom")
        AIStub.reset(200, AIStub.chatReply("我们周五发布。"))
        let sentence = sentenceClient()
        #expect(sentence.key == nil)
        #expect(sentence.saveKey("  sk-sentence-only\n", for: sentence.config()))
        #expect(sentence.key == "sk-sentence-only")
        #expect(AIKey.read("openrouter") == "sk-original-main")
        #expect(AIKey.read("custom") == "sk-original-custom")
        let file = folder.appendingPathComponent("ai-key-" + AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try String(contentsOf: file, encoding: .utf8) == "sk-sentence-only")
        sentence.config = { AIConfig.sentence(base: "https://api.openai.com/v1", model: "gpt-5.4-nano") }
        #expect(sentence.key == nil)
        #expect(sentence.saveKey("sk-openai-sentence", for: sentence.config()))
        #expect(AIKey.read("sentence-openai") == "sk-openai-sentence")
        #expect(AIKey.read(AIKey.bound("sentence-custom", to: "https://translation.example.com:443")) == "sk-sentence-only")
        sentence.config = {
            AIConfig(provider: .custom, base: URL(string: "https://translation.example.com/v1/"), textModel: "sentence-model")
        }
        sentence.removeKey()
        #expect(sentence.key == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(AIKey.read("sentence-openai") == "sk-openai-sentence")
        #expect(AIKey.read("openrouter") == "sk-original-main" && AIKey.read("custom") == "sk-original-custom")
    }

    @Test func audioCanTakeTheTextKeyForTheSameAddressOnlyWhenAsked() async throws {
        let sentence = sentenceClient()
        AIKey.save("sk-shared-gateway", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        let audio = audioClient()
        let same = AIConfig.audio(base: "https://translation.example.com/v1", model: "omni-model")
        #expect(audio.storedKey(for: same) == nil && !audio.hasStoredKey(for: same))
        let text = AIConfig.sentence(base: "https://translation.example.com/v1", model: "sentence-model")
        let copied = try #require(sentence.storedKey(for: text))
        #expect(audio.saveKey(copied, for: same))
        #expect(audio.storedKey(for: same) == "sk-shared-gateway" && audio.storedKey(for: same) == "sk-shared-gateway")
        audio.config = { same }
        audio.removeKey()
        #expect(audio.storedKey(for: same) == nil && sentence.key == "sk-shared-gateway")
        sentence.hideKey = true
        #expect(sentence.storedKey(for: text) == nil)
    }

    private func speechClient(base: String = "http://localhost:8000/v1") -> AIClient {
        let speech = AIClient(keyNamespace: "asr", checksJSON: false, checksTranscription: true)
        speech.config = { AIConfig.speech(base: base, model: "mlx-community/Qwen3-ASR-1.7B-8bit") }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AIStub.self]
        speech.session = URLSession(configuration: config)
        return speech
    }

    @Test func speechServerIsCheckedWithOneTranscriptionAskingForJSON() async throws {
        AIStub.reset(200, #"{"text":""}"#)
        let speech = speechClient()
        #expect(speech.key == "" && !speech.hearsAudio)
        await speech.check()
        let first = try #require(AIStub.seen.first)
        #expect(first.url?.absoluteString == "http://localhost:8000/v1/audio/transcriptions" && first.authorization == nil)
        let body = String(decoding: try #require(AIStub.raw.first), as: UTF8.self)
        #expect(body.contains("name=\"response_format\"\r\n\r\nverbose_json\r\n"))
        #expect(body.contains("mlx-community/Qwen3-ASR-1.7B-8bit"))
        #expect(speech.aiCheck.passed && speech.aiCheck.hear?.ok == true && speech.transcribes)
        AIStub.reset(200, #"{"text":" 大家好 "}"#)
        let heard = try await speech.transcribe(CloudHearing.wav(Array(repeating: 0, count: 1600)), language: nil)
        #expect(heard.text == "大家好" && heard.language == nil)
    }

    @Test func speechServerNamesTheLanguageAndFallsBackToPlainJSON() async throws {
        let speech = speechClient()
        let wav = CloudHearing.wav(Array(repeating: 0, count: 1600))
        AIStub.reset(200, #"{"text":"Bonjour à tous.","language":["French"],"segments":[]}"#)
        #expect(try await speech.transcribe(wav, language: nil).language == "French")
        AIStub.reset(200, #"{"text":"Hello.","language":"english"}"#)
        #expect(try await speech.transcribe(wav, language: nil).language == "english")
        let line = CloudHearing.transcript("Bonjour à tous.", reported: "French", hint: "en", target: "zh-CN", seconds: 2)
        #expect(line?.lang == "fr")

        AIStub.reset(200, "")
        AIStub.respond = { _ in
            let asked = String(decoding: AIStub.raw.last ?? Data(), as: UTF8.self)
            return asked.contains("\r\n\r\nverbose_json\r\n") ? (400, "{}") : (200, #"{"text":"Hello."}"#)
        }
        #expect(try await speech.transcribe(wav, language: nil).text == "Hello.")
        #expect(try await speech.transcribe(wav, language: nil).text == "Hello.")
        let formats = AIStub.raw.map { String(decoding: $0, as: UTF8.self).contains("verbose_json") }
        #expect(formats == [true, false, false])
        speech.reconfigure(check: false)
        AIStub.reset(400, "{}")
        await #expect(throws: AIClient.Failure.http(400)) { _ = try await speech.transcribe(wav, language: nil) }
        AIStub.reset(200, #"{"text":"Hello."}"#)
        _ = try await speech.transcribe(wav, language: nil)
        #expect(String(decoding: AIStub.raw.last ?? Data(), as: UTF8.self).contains("verbose_json"))
    }

    @Test func theBuiltInEngineIsStartedFirstAndNamesTheLanguage() async throws {
        let speech = speechClient()
        #expect(speech.saveKey("sk-for-my-server", for: speech.config()))
        let base = URL(string: "http://127.0.0.1:50123/v1/")
        speech.config = { AIConfig(provider: .custom, base: base, textModel: "", hearModel: "Qwen3-ASR-1.7B-8bit", hearBase: base, builtIn: true) }
        var starts = 0
        speech.startEngine = { starts += 1 }
        #expect(speech.key == "" && speech.transcribes)
        let done = #"{"type":"transcript.text.done","text":" Bonjour à tous. ","generation_metadata":{"generated_token_count":7,"language":"French","finish_reason":"stop"}}"#
        AIStub.reset(200, ":\n\ndata: \(done)\n\ndata: [DONE]\n\n")
        let heard = try await speech.transcribe(CloudHearing.wav(Array(repeating: 0, count: 1600)), language: nil)
        #expect(heard.text == "Bonjour à tous." && heard.language == "French" && starts == 1)
        let first = try #require(AIStub.seen.first)
        #expect(first.url?.absoluteString == "http://127.0.0.1:50123/v1/audio/transcriptions" && first.authorization == nil)
        let body = String(decoding: try #require(AIStub.raw.first), as: UTF8.self)
        #expect(body.contains("name=\"stream\"\r\n\r\ntrue\r\n") && body.contains("name=\"include_generation_metadata\"\r\n\r\ntrue\r\n"))
        #expect(!body.contains("response_format"))

        AIStub.reset(200, #"data: {"type":"error","error":{"code":"transcription_failed"}}"# + "\n\n")
        await #expect(throws: AIClient.Failure.parse) { _ = try await speech.transcribe(Data(), language: nil) }
        AIStub.reset(200, "")
        speech.startEngine = { throw SpeechEngine.Failure.noModel }
        await #expect(throws: AIClient.Failure.network) { _ = try await speech.transcribe(Data(), language: nil) }
        #expect(AIStub.seen.isEmpty)
        speech.removeKey()
    }

    @Test func aSpeechServerWithoutTheModelOrAnsweringNDJSONSaysWhy() async throws {
        AIStub.reset(404, #"{"detail":"Model not found"}"#)
        let speech = speechClient()
        await speech.check()
        #expect(speech.aiCheck.failure?.reason == .noModel && speech.aiCheck.hear == .fail(code: 404))
        AIStub.reset(200, "{\"text\":\"a\"}\n{\"text\":\"b\"}\n")
        await speech.check()
        #expect(speech.aiCheck.failure?.reason == .noJSON)
    }

    @Test func sentenceInterfaceDoesNotNeedTheNotesJSONMode() async throws {
        AIStub.reset(200, "")
        AIStub.respond = { body in
            body["response_format"] != nil ? (400, #"{"error":{"param":"response_format","code":"unsupported_parameter"}}"#) : (200, AIStub.chatReply("我们周五发布。"))
        }
        let sentence = sentenceClient()
        AIKey.save("sk-sentence-only", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        await sentence.check()
        #expect(sentence.aiCheck.passed && sentence.aiCheck.failure == nil)
        #expect(AIStub.seen.allSatisfy { $0.body["response_format"] == nil })
        #expect(try await sentence.chat(content: "We ship on Friday.", instruction: "Translate.", priority: .translate) == "我们周五发布。")

        let original = customClient()
        await original.check()
        #expect(original.aiCheck.failure?.reason == .noJSON)
    }

    @Test func anInvalidSentenceReplyEndsTheCheckAndCanBeRetried() async {
        let sentence = sentenceClient()
        AIKey.save("sk-sentence-only", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        AIStub.reset(200, "{}")
        await sentence.check()
        #expect(!sentence.aiCheck.running)
        #expect(sentence.aiCheck.failure?.reason == .noJSON)

        AIStub.reset(200, AIStub.chatReply("我们周五发布。"))
        await sentence.check()
        #expect(!sentence.aiCheck.running && sentence.aiCheck.passed)
        #expect(sentence.aiCheck.failure == nil)
    }

    @Test func removingASentenceKeyInvalidatesAnInFlightCheck() async {
        let sentence = sentenceClient()
        AIKey.save("sk-sentence-only", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        let started = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        defer { started.continuation.finish(); release.signal() }
        AIStub.reset(200, "")
        AIStub.respond = { body in
            if body["model"] != nil {
                started.continuation.yield(())
                release.wait()
            }
            return (200, AIStub.chatReply("我们周五发布。"))
        }
        let check = Task { await sentence.check() }
        var events = started.stream.makeAsyncIterator()
        _ = await events.next()
        sentence.removeKey()
        #expect(sentence.key == nil)
        release.signal()
        await check.value
        #expect(!sentence.aiCheck.running && !sentence.aiCheck.passed)
        #expect(sentence.keyState == .none)
    }

    @Test func sentencesAndImportedLinesUseTheirOwnInterfaceWhileSpeakingKeepsMainService() async {
        let ai = client()
        let sentence = sentenceClient()
        AIKey.save("sk-sentence-only", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        AIStub.reset(200, "")
        AIStub.respond = { body in
            (200, AIStub.chatReply(body["model"] as? String == "sentence-model" ? "整句译文。" : "同传译文。"))
        }
        let translator = TranslationService(ai: ai)
        translator.sentenceClient = { sentence }
        #expect(await translator.translate("A complete sentence.", source: "en", target: "zh-CN", kind: .sentence) == "整句译文。")
        #expect(await translator.translate("An imported line.", source: "en", target: "zh-CN", kind: .file) == "整句译文。")
        #expect(await translator.translate("What I said.", source: "en", target: "zh-CN", kind: .speak) == "同传译文。")
        #expect(AIStub.seen.compactMap { $0.body["model"] as? String } == ["sentence-model", "sentence-model", "text-fixture"])
        #expect(AIStub.seen.map { $0.url?.host } == ["translation.example.com", "translation.example.com", "openrouter.ai"])
        #expect(AIStub.seen.map(\.authorization) == ["Bearer sk-sentence-only", "Bearer sk-sentence-only", "Bearer sk-test-0000000000"])

        translator.sentenceClient = { nil }
        #expect(await translator.translate("Follow the original service.", source: "en", target: "zh-CN", kind: .sentence) == "同传译文。")
        #expect(AIStub.seen.last?.url?.host == "openrouter.ai")
    }

    private func meeting(_ store: SessionStore) -> String {
        let id = store.begin().id
        store.append(TranscriptLine(id: "l1", t: 0, speaker: "them", src: "We ship on Friday.", dst: nil,
                                    srcLang: "en", dstLang: "zh-CN"))
        return id
    }

    @Test func configuredTextServiceWritesNotesWithoutAMainKeyAndTranslatesTheTranscript() async {
        let original = client()
        AIKey.remove("openrouter")
        let text = sentenceClient(checksJSON: true)
        AIKey.save("sk-text-service", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        AIStub.reset(200, "")
        AIStub.respond = { body in
            let reply = body["response_format"] != nil
                ? #"{"title":"发布计划","summary":"我们确认周五发布。","topics":[],"conclusions":[],"todos":[],"terms":[]}"#
                : "我们周五发布。"
            return (200, AIStub.chatReply(reply))
        }
        let store = SessionStore(root: folder.appendingPathComponent("records"))
        let id = meeting(store)
        let notes = NotesEngine(ai: original, store: store)
        notes.client = { text }
        await notes.replay(id, step: 1)
        #expect(!original.hasKey)
        #expect(notes.state == .idle && notes.notes.final && notes.notes.covered == 1)
        #expect(store.session(id)?.notes?.summary == "我们确认周五发布。")
        #expect(AIStub.seen.count == 2)
        #expect(AIStub.seen.allSatisfy { ($0.body["response_format"] as? [String: String])?["type"] == "json_object" })

        let translator = TranslationService(ai: original)
        translator.sentenceClient = { text }
        #expect(await translator.translate("We ship on Friday.", source: "en", target: "zh-CN", kind: .sentence) == "我们周五发布。")
        #expect(await translator.translate("We ship on Friday.", source: "en", target: "zh-CN", kind: .file) == "我们周五发布。")
        #expect(AIStub.seen.allSatisfy { $0.body["model"] as? String == "sentence-model" && $0.url?.host == "translation.example.com" })
        #expect(AIStub.seen.allSatisfy { $0.authorization == "Bearer sk-text-service" })
    }

    @Test func laterNotesFollowTheNewlySelectedTextService() async {
        let original = client()
        AIKey.remove("openrouter")
        let first = sentenceClient(checksJSON: true)
        let second = sentenceClient(checksJSON: true)
        second.config = {
            AIConfig(provider: .custom, base: URL(string: "https://second.example.com/v1/"), textModel: "second-model")
        }
        second.saveKey("sk-second-service", for: second.config())
        AIKey.save("sk-text-service", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        AIStub.reset(200, "")
        AIStub.respond = { body in
            let summary = body["model"] as? String == "second-model" ? "第二个服务整理的纪要。" : "第一个服务整理的纪要。"
            return (200, AIStub.chatReply("{\"summary\":\"\(summary)\",\"topics\":[]}"))
        }
        let store = SessionStore(root: folder.appendingPathComponent("records"))
        let id = meeting(store)
        let notes = NotesEngine(ai: original, store: store)
        var selected = first
        notes.client = { selected }
        await notes.replay(id, step: 1)
        #expect(notes.notes.summary == "第一个服务整理的纪要。")
        selected = second
        await notes.replay(id, step: 1)
        #expect(notes.notes.summary == "第二个服务整理的纪要。")
        #expect(store.session(id)?.notes?.summary == "第二个服务整理的纪要。")
        #expect(AIStub.seen.compactMap { $0.body["model"] as? String } == ["sentence-model", "sentence-model", "second-model", "second-model"])
        #expect(AIStub.seen.compactMap { $0.url?.host } == ["translation.example.com", "translation.example.com", "second.example.com", "second.example.com"])
        notes.client = nil
        await notes.replay(id, step: 1)
        #expect(notes.state == .noKey && AIStub.seen.count == 4)
    }

    @Test func aTextServiceWithoutJSONCanTranslateButCannotWriteNotes() async {
        let original = client()
        AIKey.remove("openrouter")
        let text = sentenceClient(checksJSON: true)
        AIKey.save("sk-text-service", AIKey.bound("sentence-custom", to: "https://translation.example.com:443"))
        AIStub.reset(200, "")
        AIStub.respond = { body in
            body["response_format"] != nil ? (400, #"{"error":{"param":"response_format","code":"unsupported_parameter"}}"#) : (200, AIStub.chatReply("我们周五发布。"))
        }
        await text.check()
        #expect(text.aiCheck.failure?.reason == .noJSON && !text.aiCheck.running)
        let store = SessionStore(root: folder.appendingPathComponent("records"))
        let id = meeting(store)
        let notes = NotesEngine(ai: original, store: store)
        notes.client = { text }
        await notes.replay(id, step: 1)
        #expect(notes.notes.isEmpty && store.session(id)?.notes == nil)
        #expect(notes.state == .failed)
        let translator = TranslationService(ai: original)
        translator.sentenceClient = { text }
        #expect(await translator.translate("We ship on Friday.", source: "en", target: "zh-CN", kind: .sentence) == "我们周五发布。")
        #expect(AIStub.seen.last?.body["response_format"] == nil)
        #expect(AIStub.seen.last?.url?.host == "translation.example.com")
    }

    @Test func anAddressChangedAfterQueuingCannotReceiveThePreviousServersKey() async throws {
        let sentence = sentenceClient()
        var base = URL(string: "https://old.example.com/v1/")!
        sentence.config = { AIConfig(provider: .custom, base: base, textModel: "sentence-model") }
        AIStub.reset(200, AIStub.chatReply("我们周五发布。"))
        sentence.saveKey("sk-old-server", for: sentence.config())
        _ = try await sentence.chat(content: "First.", instruction: "Translate.", priority: .translate)
        _ = try await sentence.chat(content: "Queued.", instruction: "Translate.", priority: .translate, onQueued: { _ in
            base = URL(string: "https://new.example.com/v1/")!
            sentence.saveKey("sk-new-server", for: sentence.config())
        })
        let queued = try #require(AIStub.seen.last)
        #expect(queued.url?.host == "old.example.com")
        #expect(queued.authorization == "Bearer sk-old-server")
    }

    @Test func aServerThatRefusesTemplateKwargsIsAskedWithoutThem() async throws {
        AIStub.reset(200, "")
        AIStub.respond = { body in body["chat_template_kwargs"] != nil ? (400, "{}") : (200, AIStub.chatReply("好")) }
        let ai = customClient()
        #expect(try await ai.chat(content: "x", instruction: "Translate.", priority: .translate) == "好")
        _ = try await ai.chat(content: "y", instruction: "Translate.", priority: .translate)
        let bodies = AIStub.seen.map(\.body)
        #expect(bodies.count == 2 && bodies.allSatisfy { $0["chat_template_kwargs"] == nil })
    }

    @Test func aRefusalForSomethingElseKeepsThinkingOff() async throws {
        AIStub.reset(200, "")
        AIStub.respond = { body in body["response_format"] != nil ? (400, #"{"error":{"param":"response_format","code":"unsupported_parameter"}}"#) : (200, AIStub.chatReply("好")) }
        let ai = customClient()
        #expect(try await ai.chat(content: "x", instruction: "Notes.", priority: .translate, json: true) == "好")
        #expect(AIStub.seen.last?.body["response_format"] == nil && AIStub.seen.last?.body["chat_template_kwargs"] == nil)
        _ = try await ai.chat(content: "y", instruction: "Translate.", priority: .translate)
        #expect(AIStub.seen.last?.body["chat_template_kwargs"] == nil)
    }

    // MARK: Notes apart

    private func notesClient(own: Bool) -> AIClient {
        let ai = client()
        AIKey.save("sk-main-1111111111", AIKey.bound("custom", to: "https://main.example:443"))
        ai.config = { AIConfig(provider: .custom, base: URL(string: "https://main.example/v1/"), textModel: "mt",
                                 notesModel: "big", notesBase: own ? URL(string: "https://notes.example/v1/") : nil,
                                 notesOwnService: own) }
        return ai
    }

    @Test func notesGoToTheirModelAndServerTranslationStays() async throws {
        AIStub.reset(200, AIStub.chatReply("{}"))
        let ai = notesClient(own: true)
        AIKey.save("sk-notes-222222222", AIKey.bound("custom-notes", to: "https://notes.example:443"))
        _ = try await ai.chat(content: "x", instruction: "Notes.", priority: .notes, json: true)
        _ = try await ai.chat(content: "y", instruction: "Translate.", priority: .translate)
        #expect(AIStub.seen.map { $0.body["model"] as? String } == ["big", "mt"])
        #expect(AIStub.sent.map(\.host) == ["notes.example", "main.example"])
        #expect(AIStub.sent.map(\.auth) == ["Bearer sk-notes-222222222", "Bearer sk-main-1111111111"])
    }

    @Test func notesWithoutTheirOwnKeyUseTheTranslationKey() async throws {
        AIStub.reset(200, AIStub.chatReply("{}"))
        let ai = notesClient(own: true)
        await #expect(throws: AIClient.Failure.noKey) { try await ai.chat(content: "x", instruction: "Notes.", priority: .notes) }
        #expect(AIStub.sent.isEmpty)
        let same = notesClient(own: false)
        AIKey.save("sk-notes-222222222", AIKey.bound("custom-notes", to: "https://notes.example:443"))
        _ = try await same.chat(content: "x", instruction: "Notes.", priority: .notes)
        #expect(AIStub.sent.last?.host == "main.example" && AIStub.sent.last?.auth == "Bearer sk-main-1111111111")
        #expect(AIStub.seen.last?.body["model"] as? String == "big")
    }

    @Test func aRefusedNotesKeyLeavesTranslationWorking() async throws {
        AIStub.reset(200, "")
        AIStub.respond = { body in body["model"] as? String == "big" ? (401, "{}") : (200, AIStub.chatReply("好")) }
        let ai = notesClient(own: true)
        AIKey.save("fixture-invalid", AIKey.bound("custom-notes", to: "https://notes.example:443"))
        await #expect(throws: AIClient.Failure.invalidKey) {
            try await ai.chat(content: "x", instruction: "Notes.", priority: .notes)
        }
        #expect(ai.keyState != .invalid)
        #expect(try await ai.chat(content: "y", instruction: "Translate.", priority: .translate) == "好")
    }

    @Test func notesAtAnUnusableAddressSendNothing() async throws {
        AIStub.reset(200, AIStub.chatReply("{}"))
        let ai = client()
        AIKey.save("sk-main-1111111111", AIKey.bound("custom", to: "https://main.example:443"))
        AIKey.save("sk-notes-222222222", AIKey.bound("custom-notes", to: "https://notes.example:443"))
        ai.config = { AIConfig(provider: .custom, base: URL(string: "https://main.example/v1/"), textModel: "mt",
                                 notesOwnService: true, notesBadAddress: true) }
        await #expect(throws: AIClient.Failure.noKey) {
            try await ai.chat(content: "x", instruction: "Notes.", priority: .notes)
        }
        #expect(AIStub.sent.isEmpty)
    }

    @Test func notesFallBackToTranslationUntilSet() {
        let base = URL(string: "https://main.example/v1/")
        let plain = AIConfig(provider: .custom, base: base, textModel: "mt")
        #expect(!plain.notesApart && plain.forNotes == plain)
        let model = AIConfig(provider: .custom, base: base, textModel: "mt", notesModel: "big")
        #expect(model.notesApart && model.forNotes.textModel == "big" && model.forNotes.base == base)
        let ai = AIConfig(provider: .openrouter, base: AIProvider.openrouter.base, textModel: "x", notesModel: "big")
        #expect(!ai.notesApart && ai.forNotes.textModel == "x")
    }

    // MARK: Retries

    @Test func finalNotesKeepRetryingForAboutAMinute() {
        #expect(AIClient.retryWaits(.translate).isEmpty)
        #expect(AIClient.retryWaits(.speak, patient: true).isEmpty)
        #expect(AIClient.retryWaits(.notes) == [1, 2, 4])
        let patient = AIClient.retryWaits(.notes, patient: true)
        #expect(patient.count == 6)
        #expect((50...70).contains(patient.reduce(0, +)))
    }

    @Test func heardAudioRetriesAndTextFailsFast() {
        #expect(AIClient.retryWaits(.translate, audio: true) == [1, 2, 4, 8])
        #expect(AIClient.retryWaits(.speak, audio: true) == [1])
        #expect(AIClient.retryWaits(.translate, audio: false).isEmpty)
    }

    @Test func retryAfterIsSecondsOrADate() {
        #expect(AIClient.retryAfterSeconds("5") == 5)
        #expect(AIClient.retryAfterSeconds(nil) == nil)
        #expect(AIClient.retryAfterSeconds("soon") == nil)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(AIClient.retryAfterSeconds("Tue, 14 Nov 2023 22:13:30 GMT", now: now) == 10)
    }

    @Test func heardAudioOutlastsA429AndTextFallsBackMeanwhile() async throws {
        AIStub.reset(200, "")
        var first = true
        AIStub.respond = { _ in
            if first { first = false; return (429, "{}") }
            return (200, AIStub.chatReply("ORIGINAL: hi\nTRANSLATION: 你好"))
        }
        let ai = client()
        async let heard = ai.chat(content: "x", instruction: "Hear.", priority: .translate, audio: Data([0, 1]))
        try await Task.sleep(for: .milliseconds(300))
        await #expect(throws: AIClient.Failure.rateLimited) {
            try await ai.chat(content: "y", instruction: "Translate.", priority: .translate)
        }
        let reply = try await heard
        #expect(reply.hasPrefix("ORIGINAL"))
        #expect(AIStub.seen.count == 2)
        let gap = AIStub.seen[1].at.timeIntervalSince(AIStub.seen[0].at)
        #expect(gap >= 1 && gap < 2)
        #expect(ai.rateLimitedAt == nil)
    }

    // MARK: Key file

    @Test func keyFileIsOnlyForThisUser() throws {
        #expect(AIKey.save("sk-abc1234567890", "openrouter"))
        let file = folder.appendingPathComponent("ai-key-openrouter")
        let fm = FileManager.default
        #expect(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try String(contentsOf: file, encoding: .utf8) == "sk-abc1234567890")
    }

    @Test func keyIsNotInUserDefaults() {
        let key = "sk-not-in-defaults-\(UUID().uuidString)"
        AIKey.save(key, "openrouter")
        let values = UserDefaults.standard.dictionaryRepresentation().values.map { "\($0)" }
        #expect(!values.contains(where: { $0.contains(key) }))
    }

    @Test func keyReadsTrimmedAndRemoves() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "  sk-spaced-key \n".write(to: folder.appendingPathComponent("ai-key-openrouter"), atomically: true, encoding: .utf8)
        AIKey.folderOverride = folder
        #expect(AIKey.read("openrouter") == "sk-spaced-key")
        AIKey.remove("openrouter")
        #expect(AIKey.read("openrouter") == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("ai-key-openrouter").path))
    }

    @Test func emptyKeyFileIsNoKey() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try " \n".write(to: folder.appendingPathComponent("ai-key-openrouter"), atomically: true, encoding: .utf8)
        AIKey.folderOverride = folder
        #expect(AIKey.read("openrouter") == nil)
    }

    @Test func eachServiceHasItsOwnKeyFile() throws {
        #expect(AIKey.save("sk-main-111", "openrouter"))
        #expect(AIKey.save("sk-zen-222", "zenmux"))
        let file = folder.appendingPathComponent("ai-key-zenmux")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(AIKey.read("openrouter") == "sk-main-111" && AIKey.read("zenmux") == "sk-zen-222" && AIKey.read("openai") == nil)
        AIKey.remove("zenmux")
        #expect(AIKey.read("zenmux") == nil && AIKey.read("openrouter") == "sk-main-111")
    }

    @Test func maskedShowsOnlyTheEnds() {
        #expect(AIKey.masked("sk-abcdefghij3f9a") == "sk-" + String(repeating: "•", count: 12) + "3f9a")
        #expect(AIKey.masked("short") == "sk-…")
    }

    // MARK: Client

    @Test func contentGoesInTheSystemMessageAndThinkingIsOff() async throws {
        let ai = client()
        AIStub.reset(200, AIStub.chatReply(" Hello. "))
        let out = try await ai.chat(content: "你好。", instruction: "Translate the system message.", priority: .translate)
        #expect(out == "Hello.")
        let body = try #require(AIStub.seen.first?.body)
        #expect(body["thinking"] == nil && body["reasoning"] == nil)
        #expect(body["stream"] as? Bool == false)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        #expect(messages[0]["role"] as? String == "system")
        #expect(messages[0]["content"] as? String == "你好。")
        #expect(messages[1]["role"] as? String == "user")
        #expect(messages[1]["content"] as? String == "Translate the system message.")
    }

    @Test func eachRequestIsReportedWithServiceModelAndUse() async throws {
        let ai = client()
        var calls: [AICall] = []
        ai.onCall = { calls.append($0) }
        AIStub.reset(200, AIStub.chatReply("ok"))
        _ = try await ai.chat(content: "x", instruction: "y", priority: .translate)
        _ = try await ai.chat(content: "x", instruction: "y", priority: .notes)
        _ = try await ai.chat(content: "x", instruction: "y", priority: .notes, model: "small-fixture", role: "speakers")
        #expect(calls.map(\.provider) == ["openrouter", "openrouter", "openrouter"])
        #expect(calls.map(\.role) == ["translate", "notes", "speakers"])
        #expect(calls.map(\.model) == ["text-fixture", "text-fixture", "small-fixture"])
        #expect(calls.allSatisfy { $0.outcome == "ok" })
    }

    @Test func voiceRequestsAreReportedWithFirstAudio() async throws {
        let ai = client()
        var calls: [AICall] = []
        ai.onCall = { calls.append($0) }
        AIStub.reset(200, "0123456789")
        var chunks = 0
        for try await _ in ai.speech("你好世界") { chunks += 1 }
        #expect(chunks == 1)
        let c = try #require(calls.first)
        let body = try #require(AIStub.seen.last?.body)
        #expect(Set(body.keys) == ["model", "voice", "input", "response_format"])
        #expect(body["response_format"] as? String == "pcm")
        #expect(c.role == "voice" && c.provider == "openrouter" && c.model == "voice-fixture")
        #expect(c.outcome == "ok" && c.chars == 4 && c.firstAudio != nil && c.promptTokens == 0)
    }

    @Test func aJSONObjectInPlainTextCountsAsJSON() {
        func reply(_ t: String) -> [String: Any] { ["choices": [["message": ["content": t]]]] }
        #expect(AIClient.answersJSON(reply("{\"ok\": true}")))
        #expect(AIClient.answersJSON(reply("```json\n{\"ok\": true}\n```")))
        #expect(!AIClient.answersJSON(reply("ok")))
        #expect(!AIClient.answersJSON(nil))
    }

    @Test func rejectedKeyIsMarkedInvalid() async {
        let ai = client()
        AIStub.reset(401, "{}")
        await #expect(throws: AIClient.Failure.invalidKey) {
            try await ai.chat(content: "x", instruction: "y", priority: .translate)
        }
        #expect(ai.keyState == .invalid)
        #expect(!ai.usable)
    }

    @Test func acceptsLiteralTranslationsAndOptionalFinishReason() async throws {
        let ai = client()
        for text in ["根据现有检索证据，……", "Hello."] {
            AIStub.reset(200, AIStub.chatReply(text, finish: nil))
            #expect(try await ai.chat(content: "x", instruction: "y", priority: .translate) == text)
        }
    }

    @Test func noKeyMeansNoRequest() async {
        let ai = client()
        AIKey.remove("openrouter")
        AIStub.reset(200, AIStub.chatReply("Hello."))
        await #expect(throws: AIClient.Failure.noKey) {
            try await ai.chat(content: "x", instruction: "y", priority: .translate)
        }
        #expect(AIStub.seen.isEmpty)
    }

    @Test func startsAreSpacedAndGoInPriorityOrder() async throws {
        let ai = client()
        AIStub.reset(200, AIStub.chatReply("ok"))
        _ = try await ai.chat(content: "first", instruction: "i", priority: .notes)
        async let notes = ai.chat(content: "notes", instruction: "i", priority: .notes)
        async let translate = ai.chat(content: "translate", instruction: "i", priority: .translate)
        async let speak = ai.chat(content: "speak", instruction: "i", priority: .speak)
        _ = try await (notes, translate, speak)
        let order = AIStub.seen.map { (($0.body["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? "" }
        #expect(order == ["first", "speak", "translate", "notes"])
        let times = AIStub.seen.map(\.at)
        for (a, b) in zip(times, times.dropFirst()) {
            #expect(b.timeIntervalSince(a) >= 0.09)
        }
    }
}
