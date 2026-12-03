import Foundation
import Darwin
import CryptoKit

// MARK: - API key (local file)

enum AIKey {
    private static var cached: [String: String?] = [:]

    static var folderOverride: URL? { didSet { cached = [:] } }

    private static var folder: URL {
        folderOverride ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(DevBuild.supportFolder)
    }
    private static func file(_ service: String) -> URL {
        folder.appendingPathComponent("ai-key-\(service)")
    }

    static func read(_ service: String) -> String? {
        if let hit = cached[service] { return hit }
        var value = (try? String(contentsOf: file(service), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        if value?.isEmpty ?? true { value = nil }
        cached[service] = .some(value)
        return value
    }

    @discardableResult
    static func save(_ key: String, _ service: String) -> Bool {
        let ok = write(key, service)
        if ok { cached[service] = .some(key) }
        return ok
    }

    static func remove(_ service: String) {
        try? FileManager.default.removeItem(at: file(service))
        cached[service] = .some(nil)
    }

    @discardableResult
    private static func write(_ key: String, _ service: String) -> Bool {
        let file = file(service)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            let temporary = folder.appendingPathComponent(UUID().uuidString)
            guard fm.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return false }
            defer { try? fm.removeItem(at: temporary) }
            #if os(iOS)
            try Data(key.utf8).write(to: temporary, options: .completeFileProtectionUntilFirstUserAuthentication)
            #else
            try Data(key.utf8).write(to: temporary)
            #endif
            guard rename(temporary.path, file.path) == 0 else { return false }
            var url = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return true
        } catch {
            debugLog("ai key: save failed \(error.localizedDescription)")
            return false
        }
    }

    static func origin(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
        return "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443 : 80))"
    }

    static func bound(_ slot: String, to origin: String) -> String {
        let digest = SHA256.hash(data: Data(origin.utf8)).map { String(format: "%02x", $0) }.joined()
        return "\(slot)-\(digest)"
    }

    static func migrateSettings(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: "endpointKeysMigrated") else { return }
        let snapshot = "endpointKeyMigrationOrigins"
        var targets = defaults.dictionary(forKey: snapshot) as? [String: String]
        if targets == nil {
            let base = AIProvider.customBase(defaults.string(forKey: "aiCustomBase") ?? "")
            let notes = defaults.string(forKey: "aiCustomNotesBase") ?? ""
            var addresses = ["custom": origin(base), "custom-notes": origin(notes.isEmpty ? base : AIProvider.customBase(notes))]
            for (slot, setting) in [("sentence-custom", "sentenceBase"), ("asr-custom", "speechBase"), ("audio-custom", "audioBase")] {
                addresses[slot] = origin(AIProvider.customBase(defaults.string(forKey: setting) ?? ""))
            }
            targets = addresses.compactMapValues { $0 }
            defaults.set(targets, forKey: snapshot)
            if defaults.string(forKey: "audioFormat") == "ming" { defaults.set(false, forKey: "audioUnderstanding") }
            defaults.removeObject(forKey: "audioFormat")
            defaults.set(AIProvider.named(defaults.string(forKey: "aiProvider") ?? "").id.rawValue, forKey: "aiProvider")
        }
        for (slot, address) in targets ?? [:] {
            guard FileManager.default.fileExists(atPath: file(slot).path) else { continue }
            guard let old = (try? String(contentsOf: file(slot), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            guard !old.isEmpty else { continue }
            let target = bound(slot, to: address)
            guard read(target) != nil || save(old, target) else { return }
            remove(slot)
        }
        defaults.set(true, forKey: "endpointKeysMigrated")
        defaults.removeObject(forKey: snapshot)
    }

    static func masked(_ key: String) -> String {
        guard key.count > 8 else { return "sk-…" }
        return String(key.prefix(3)) + String(repeating: "•", count: 12) + String(key.suffix(4))
    }
}

// MARK: - AI client

@MainActor
final class AIClient: ObservableObject {
    enum Priority: Int, Comparable {
        case speak = 0, translate = 1, notes = 2
        static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    }

    enum KeyState: Equatable {
        case none
        case unchecked
        case checking
        case ok(seconds: Double)
        case invalid
        case unreachable(String)
    }

    enum Failure: Error, Equatable {
        case noKey, invalidKey, rateLimited, timeout, http(Int), network, parse
    }


    static func answersJSON(_ root: [String: Any]?) -> Bool {
        let message = ((root?["choices"] as? [[String: Any]])?.first?["message"]) as? [String: Any]
        guard let text = message?["content"] as? String,
              let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b,
              let data = String(text[a...b]).data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) is [String: Any]
    }

    @Published private(set) var keyState: KeyState
    @Published private(set) var rateLimitedAt: Date?
    @Published private(set) var aiCheck = AICheck()
    @Published private(set) var lastVoice: (ok: Bool, at: Date)?
    @Published private(set) var catalog: [String] = []
    var proxyHint: (() async -> AICheck.ProxyHint)?
    var localNetworkProbe: ((URL) async -> Bool)?

    var simulateCheck: AICheck.Reason?
    var simulateLocalNetwork = false
    var config: () -> AIConfig = { AIConfig(provider: .custom, base: nil, textModel: "") }
    var provider: AIProvider { config().provider }
    private let keyNamespace: String?
    private let checksJSON: Bool
    private let checksAudio: Bool
    private let checksTranscription: Bool
    private func service(for c: AIConfig, at base: URL?, namespace: String? = nil) -> String? {
        guard let origin = AIKey.origin(base) else { return nil }
        let name = [namespace ?? keyNamespace, c.provider.id.rawValue].compactMap { $0 }.joined(separator: "-")
        if c.provider.id != .custom, origin == AIKey.origin(c.provider.base) { return name }
        return AIKey.bound(name, to: origin)
    }

    func storedKey(for configuration: AIConfig) -> String? {
        guard !hideKey, let slot = service(for: configuration, at: configuration.base) else { return nil }
        return AIKey.read(slot)
    }

    func hasStoredKey(for configuration: AIConfig) -> Bool { storedKey(for: configuration) != nil }

    func credential(for c: AIConfig, at base: URL?) -> String? {
        guard !hideKey, let base, let slot = service(for: c, at: base) else { return nil }
        return AIKey.read(slot) ?? (AIProvider.isNearby(base.absoluteString) ? "" : nil)
    }

    var simulate: Failure?

    var hideKey = false

    var session: URLSession = .shared

    var hasKey: Bool { key != nil }
    var key: String? {
        if hideKey { return nil }
        let c = config()
        if c.builtIn { return "" }
        return credential(for: c, at: c.base)
    }

    private var notesSlot: String? {
        let c = config()
        guard c.notesOwnService, !c.notesBadAddress, let origin = AIKey.origin(c.forNotes.base) else { return nil }
        return AIKey.bound("custom-notes", to: origin)
    }
    var notesKey: String? {
        let c = config()
        guard !hideKey, !c.notesBadAddress else { return nil }
        return notesSlot.flatMap(AIKey.read) ?? credential(for: c, at: c.forNotes.base)
    }
    var notesHasOwnKey: Bool { notesSlot.flatMap(AIKey.read) != nil }

    var usable: Bool { hasKey && keyState != .invalid }
    var speaks: Bool { let c = config(); return c.hasVoices && credential(for: c, at: c.voiceBase) != nil && (AIKey.origin(c.base) != AIKey.origin(c.voiceBase) || keyState != .invalid) }
    var hearsAudio: Bool { usable && config().acceptsAudio }
    var audioModel: String { config().audioChatModel ?? "" }
    var transcribes: Bool { usable && config().transcribes }
    @Published private(set) var notesCatalog: [String] = []
    private var noVerboseJSON = false
    var startEngine: (() async throws -> Void)?

    func warmEngine() {
        guard config().builtIn, let startEngine else { return }
        Task { try? await startEngine() }
    }

    init(keyNamespace: String? = nil, checksJSON: Bool = true, checksAudio: Bool = false, checksTranscription: Bool = false) {
        self.keyNamespace = keyNamespace
        self.checksJSON = checksJSON
        self.checksAudio = checksAudio
        self.checksTranscription = checksTranscription
        keyState = .none
    }

    func reconfigure(check: Bool = true) {
        settingsGeneration += 1
        noVerboseJSON = false
        recheck?.cancel()
        catalog = []
        notesCatalog = []
        aiCheck = AICheck()
        lastVoice = nil
        keyState = hasKey ? .unchecked : .none
        if check, hasKey {
            let wait = config().provider.id == .custom ? 0.8 : 0
            recheck = Task { [weak self] in
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                await self?.check()
            }
        }
    }
    private var recheck: Task<Void, Never>?
    private var settingsGeneration = 0

    // MARK: Key

    @discardableResult
    func saveKey(_ raw: String, for configuration: AIConfig) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !hideKey else { return false }
        guard let slot = service(for: configuration, at: configuration.base) else { return false }
        return AIKey.save(key, slot)
    }

    func saveAndCheckKey(_ raw: String) {
        if saveKey(raw, for: config()) { Task { await check() } }
    }

    @discardableResult
    func saveNotesKey(_ raw: String) -> Bool {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, !hideKey, let notesSlot else { return false }
        return AIKey.save(k, notesSlot)
    }

    func removeNotesKey() {
        if let notesSlot { AIKey.remove(notesSlot) }
        Task { await check() }
    }

    func removeKey() {
        settingsGeneration += 1
        checkGeneration += 1
        recheck?.cancel()
        recheck = nil
        if let slot = service(for: config(), at: config().base) { AIKey.remove(slot) }
        catalog = []
        aiCheck = AICheck()
        keyState = hasKey ? .unchecked : .none
    }

    var serviceName: String { provider.id == .custom ? L("这个服务") : provider.name }
    var serviceLabel: String { provider.id == .custom && !serviceHost.isEmpty ? serviceHost : serviceName }
    var serviceHost: String { config().base?.host ?? provider.base?.host ?? "" }

    func check() async {
        checkGeneration += 1
        let generation = checkGeneration
        let c = config()
        if c.provider.id == .custom, c.base == nil {
            keyState = .none
            aiCheck = AICheck()
            aiCheck.fail(.reach, .badAddress, reached: false)
            return
        }
        guard let key else { keyState = .none; aiCheck = AICheck(); return }
        keyState = .checking
        var r = AICheck()
        r[.reach] = .running
        aiCheck = r
        let started = Date()
        if let reason = simulateCheck {
            await finishCheck(Self.simulated(reason), c, generation)
            return
        }
        if AICheck.owner(ofKey: key)?.management == true {
            r.fail(.key, .mgmtKey, reached: false)
            await finishCheck(r, c, generation)
            return
        }
        do {
            if checksTranscription {
                guard c.transcribes else { throw Failure.http(404) }
                let nearby = c.base.map { AIProvider.isNearby($0.absoluteString) } ?? false
                _ = try await transcribe(CloudHearing.wav(Array(repeating: 0, count: 16000)), language: nil,
                                         timeout: nearby ? 1200 : 30, role: "speech-check")
                let seconds = Date().timeIntervalSince(started)
                r.pass(upTo: .text, seconds: seconds)
                r.hear = .ok(seconds: seconds)
            } else if checksAudio {
                guard !c.textModel.isEmpty else { throw Failure.http(404) }
                let reply = try await chat(content: "This is an audio connection test. Reply with OK only.", instruction: "Reply OK.",
                                           priority: .speak, maxTokens: 20, timeout: 20,
                                           audio: CloudHearing.wav(Array(repeating: 0, count: 16000)), role: "audio-check")
                guard !reply.isEmpty else { throw Failure.parse }
                r.pass(upTo: .text, seconds: Date().timeIntervalSince(started))
                r.hear = .ok(seconds: Date().timeIntervalSince(started))
            } else if !checksJSON {
                r.translate = try await checkTranslation(c, key: key)
                r.pass(upTo: .text, seconds: Date().timeIntervalSince(started))
            } else {
                r.translate = try await checkTranslation(c, key: key)
                r.pass(upTo: .text, seconds: Date().timeIntervalSince(started))
                if c.notesApart {
                    r.notes = .running
                    if generation == checkGeneration { aiCheck = r }
                    r.notes = await checkNotes(c)
                } else if let code = try await jsonRefused(c, key: key) {
                    r.fail(.text, .noJSON, code: code)
                }
            }
        } catch let failure as Failure {
            if checksAudio || checksTranscription {
                if case .http(let code) = failure { r.hear = .fail(code: code) }
                else { r.hear = failure == .network || failure == .timeout ? .unreachable : .fail(code: nil) }
                r.timedOut = checksTranscription && failure == .timeout
            }
            if failure == .parse {
                r.fail(.text, .noJSON)
            } else if let (step, reason, code) = AICheck.classify(failure, at: .text) {
                if reason == .busy { r.pass(upTo: step, seconds: nil); r[step] = .busy } else { r.fail(step, reason, code: code) }
            }
        } catch {
            if checksAudio || checksTranscription { r.hear = .unreachable }
            r.fail(.reach, .unreachable)
        }
        if r.failure == nil { await fetchCatalog() }
        await finishCheck(r, c, generation)
    }

    private func checkTranslation(_ c: AIConfig, key: String) async throws -> AICheck.Speed {
        var body: [String: Any] = ["model": c.textModel, "messages": [
            ["role": "system", "content": "Translate the text into Simplified Chinese. Reply with the translation only.\n\nWe will ship the new version on Friday after the design review."],
            ["role": "user", "content": "Translate."]]]
        c.shape(&body, maxTokens: 120)
        let asked = Date()
        let root = try await postChat(body, base: c.base, key: key, timeout: 30)
        guard let choice = (root["choices"] as? [[String: Any]])?.first,
              let message = choice["message"] as? [String: Any],
              let text = message["content"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.parse }
        return AICheck.Speed(seconds: Date().timeIntervalSince(asked), thinks: AIConfig.thought(root))
    }

    private func jsonRefused(_ c: AIConfig, key: String) async throws -> Int? {
        var json: [String: Any] = ["model": c.textModel, "response_format": ["type": "json_object"],
                                   "messages": [["role": "system", "content": "Reply with the JSON object {\"ok\": true}."],
                                                ["role": "user", "content": "Reply."]]]
        c.shape(&json, maxTokens: 20)
        do { _ = try await postChat(json, base: c.base, key: key, timeout: 30) } catch let rejection as UnsupportedParameter where rejection.field == "response_format" {
            let code = rejection.status
            json["response_format"] = nil
            let plain = try? await postChat(json, base: c.base, key: key, timeout: 30)
            if !Self.answersJSON(plain) { return code }
        }
        return nil
    }

    private func checkNotes(_ config: AIConfig) async -> AICheck.Notes {
        if config.notesBadAddress { return .fail(.badAddress) }
        let c = config.forNotes
        guard let key = notesKey, let base = c.base else { return .fail(.invalidKey) }
        var json: [String: Any] = ["model": c.textModel, "response_format": ["type": "json_object"],
                                   "messages": [["role": "system", "content": "Reply with the JSON object {\"ok\": true}."],
                                                ["role": "user", "content": "Reply."]]]
        c.shape(&json, maxTokens: 20)
        let asked = Date()
        let result: AICheck.Notes
        do {
            _ = try await postChat(json, base: base, key: key, timeout: 60, notes: true)
            result = .ok(seconds: Date().timeIntervalSince(asked))
        } catch let rejection as UnsupportedParameter where rejection.field == "response_format" {
            let code = rejection.status
            json["response_format"] = nil
            let plain = try? await postChat(json, base: base, key: key, timeout: 60, notes: true)
            result = Self.answersJSON(plain) ? .ok(seconds: Date().timeIntervalSince(asked)) : .fail(.noJSON, code: code)
        } catch let failure as Failure {
            let (_, reason, code) = AICheck.classify(failure, at: .text) ?? (.text, .noJSON, nil)
            result = .fail(reason, code: code)
        } catch {
            result = .fail(.unreachable)
        }
        if c.base != config.base { await fetchNotesCatalog() }
        return result
    }

    private var checkGeneration = 0

    private func finishCheck(_ result: AICheck, _ c: AIConfig, _ generation: Int) async {
        var r = result
        if r.failure?.reason == .unreachable, !r.localNetworkDenied { r.localNetworkDenied = await localNetworkDenied(c.base) }
        if r.failure?.reason == .unreachable, r.proxy == nil, !r.localNetworkDenied { r.proxy = await proxyHint?() }
        guard generation == checkGeneration, c == config() else {
            debugLog("ai \(c.provider.id.rawValue): an older check finished late, dropped")
            return
        }
        guard !Task.isCancelled else {
            debugLog("ai \(c.provider.id.rawValue): a cancelled check dropped")
            return
        }
        r.at = Date()
        aiCheck = r
        syncKeyState()
        debugLog("ai \(c.provider.id.rawValue): check → \(r.summary)")
    }

    private static func simulated(_ reason: AICheck.Reason) -> AICheck {
        var r = AICheck()
        switch reason {
        case .busy:
            r.pass(upTo: .text, seconds: 1.2)
            r[.text] = .busy
        case .unreachable, .badAddress: r.fail(.reach, reason, reached: false)
        case .invalidKey, .noCredit: r.fail(.key, reason, code: reason == .noCredit ? 402 : nil)
        case .mgmtKey: r.fail(.key, reason, reached: false)
        case .noModel, .noJSON: r.fail(.text, reason, code: 404)
        case .serverError: r.fail(.text, reason, code: 503)
        }
        return r
    }

    private func syncKeyState() {
        guard hasKey else { keyState = .none; return }
        let c = aiCheck
        if let f = c.failure, f.reason != .busy {
            keyState = f.reason == .invalidKey || f.reason == .mgmtKey ? .invalid
                : .unreachable(c.message(service: serviceLabel, host: serviceHost, model: config().textModel) ?? "")
        } else if c.passed {
            var seconds = 0.0
            for s in c.steps { if case .ok(let sec?) = s.state { seconds = sec } }
            keyState = .ok(seconds: seconds)
        }
    }

    private func observe(_ failure: Failure?, seconds: Double = 0, audio: Bool = false, notes: Bool = false, generation: Int) {
        guard hasKey, !aiCheck.running, simulateCheck == nil, generation == settingsGeneration else { return }
        if notes {
            let now: AICheck.Notes
            if let failure {
                guard let (_, reason, code) = AICheck.classify(failure, at: .text), reason != .serverError else { return }
                now = .fail(reason, code: code)
            } else {
                now = .ok(seconds: seconds)
            }
            if aiCheck.notes?.ok == true, now.ok { return }
            aiCheck.notes = now
            debugLog("ai: notes from a real request → \(now)")
            return
        }
        var r = aiCheck
        if let failure {
            guard let (step, reason, code) = AICheck.classify(failure, at: .text), reason != .serverError else { return }
            if audio, step == .text { return }
            if reason == .busy { r.pass(upTo: .key, seconds: nil); r[step] = .busy } else { r.fail(step, reason, code: code) }
        } else {
            r.pass(upTo: audio ? .key : .text, seconds: seconds)
        }
        let wasUnreachable = aiCheck.failure?.reason == .unreachable
        r.at = Date()
        r.passive = true
        if r.failure?.reason != .unreachable { r.proxy = nil; r.localNetworkDenied = false }
        if r.steps == aiCheck.steps, aiCheck.passive { aiCheck.at = r.at; return }
        aiCheck = r
        syncKeyState()
        debugLog("ai: from a real request → \(r.summary)")
        if r.failure?.reason == .unreachable, !wasUnreachable {
            let base = config().base
            Task {
                let denied = await localNetworkDenied(base)
                let hint = denied ? nil : await proxyHint?()
                guard aiCheck.failure?.reason == .unreachable else { return }
                aiCheck.localNetworkDenied = denied
                aiCheck.proxy = hint
                syncKeyState()
            }
        }
    }

    private func localNetworkDenied(_ url: URL?) async -> Bool {
        if simulateLocalNetwork { return true }
        guard let url, let host = url.host, AIProvider.isNearby(host), !AIProvider.isLocal(host),
              let localNetworkProbe else { return false }
        return await localNetworkProbe(url)
    }

    func recheckLocalNetwork() {
        guard hasKey, aiCheck.needsLocalNetwork, !aiCheck.running else { return }
        debugLog("ai: back while the local network was denied, checking again")
        Task { await check() }
    }

    func networkChanged() {
        guard hasKey, aiCheck.failure?.reason == .unreachable, !aiCheck.running else { return }
        debugLog("ai: network changed while unreachable, checking again")
        Task { await check() }
    }

    func fetchNotesCatalog() async {
        let c = config()
        let base = c.forNotes.base
        let generation = settingsGeneration
        guard c.notesApart, base != c.base, let key = notesKey,
              let data = try? await getData("models", base: base, key: key, notes: true) else { return }
        guard generation == settingsGeneration, c == config(), key == notesKey else { return }
        notesCatalog = AIConfig.textModels(fromCatalog: data, recommended: [])
        debugLog("ai notes: \(notesCatalog.count) models")
    }

    func fetchCatalog() async {
        let c = config()
        let generation = settingsGeneration
        guard let key, let data = try? await getData("models", base: c.base, key: key, markKeyInvalid: false) else { return }
        guard generation == settingsGeneration, c == config(), key == self.key else { return }
        catalog = checksAudio ? AIConfig.audioModels(fromCatalog: data)
            : checksTranscription ? AIConfig.speechModels(fromCatalog: data)
            : AIConfig.textModels(fromCatalog: data, recommended: c.provider.textModels.map(\.id))
        debugLog("ai \(c.provider.id.rawValue): \(catalog.count) models")
    }

    // MARK: Chat

    func availableTextModels(for configuration: AIConfig, key raw: String) async throws -> [String] {
        let data = try await availableModels(for: configuration, key: raw)
        return AIConfig.textModels(fromCatalog: data, recommended: [])
    }

    func availableSpeechModels(for configuration: AIConfig, key raw: String) async throws -> [String] {
        let data = try await availableModels(for: configuration, key: raw)
        return AIConfig.speechModels(fromCatalog: data)
    }

    func availableAudioModels(for configuration: AIConfig, key raw: String) async throws -> [String] {
        let data = try await availableModels(for: configuration, key: raw)
        return AIConfig.audioModels(fromCatalog: data)
    }

    private func availableModels(for configuration: AIConfig, key raw: String) async throws -> Data {
        guard !hideKey else { throw Failure.noKey }
        guard let base = configuration.base else { throw Failure.noKey }
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let key = typed.isEmpty
            ? storedKey(for: configuration) ?? (AIProvider.isNearby(base.absoluteString) ? "" : nil)
            : typed else { throw Failure.noKey }
        guard !key.contains(where: \.isWhitespace) else { throw Failure.invalidKey }
        return try await getData("models", base: base, key: key, markKeyInvalid: false)
    }

    func chat(content: String, instruction: String, priority: Priority, json: Bool = false,
              maxTokens: Int = 1024, timeout: TimeInterval = 30, model: String? = nil, audio: Data? = nil,
              role: String? = nil, patient: Bool = false, onQueued: ((Double) -> Void)? = nil) async throws -> String {
        let all = config()
        let notesSide = priority == .notes && audio == nil && all.notesApart
        if notesSide && all.notesBadAddress { throw Failure.noKey }
        let c = notesSide ? all.forNotes : all
        guard let key = notesSide ? notesKey : key else { throw Failure.noKey }
        let refused = notesSide ? aiCheck.notes?.reason == .invalidKey || (!notesHasOwnKey && keyState == .invalid)
            : keyState == .invalid
        guard !refused else { throw Failure.invalidKey }
        if let simulate {
            if simulate == .rateLimited { rateLimitedAt = Date() }
            throw simulate
        }
        let gate = gate(c.base)
        let generation = settingsGeneration
        let call = CallLabel(provider: c.provider.id.rawValue, model: model ?? c.textModel,
                             role: role ?? (priority == .notes ? "notes" : "translate"))
        var body: [String: Any] = [
            "model": call.model,
            "messages": [
                ["role": "system", "content": content],
                ["role": "user", "content": audio.map { wav -> Any in
                    let input: [String: Any] = ["type": "input_audio", "input_audio": ["data": wav.base64EncodedString(), "format": "wav"]]
                    return [input, ["type": "text", "text": instruction]]
                } ?? instruction],
            ],
            "stream": false,
        ]
        c.shape(&body, maxTokens: maxTokens)
        if json { body["response_format"] = ["type": "json_object"] }
        let waits = Self.retryWaits(priority, audio: audio != nil, patient: patient)
        var ticket: Int?
        for attempt in 1...(waits.count + 1) {
            if waits.isEmpty && gate.pausedUntil > Date() { throw Failure.rateLimited }
            let asked = Date()
            ticket = await acquire(priority, ticket: ticket, gate: gate)
            guard generation == settingsGeneration else { throw CancellationError() }
            let queued = Date().timeIntervalSince(asked)
            onQueued?(queued)
            let started = Date()
            do {
                let root: [String: Any]
                do {
                    root = try await postChat(body, base: c.base, key: key, timeout: timeout, notes: notesSide)
                } catch let rejection as UnsupportedParameter where rejection.field == "response_format" && body["response_format"] != nil {
                    debugLog("ai: \(priority) JSON mode refused (400), asking again without it")
                    body["response_format"] = nil
                    root = try await postChat(body, base: c.base, key: key, timeout: timeout, notes: notesSide)
                }
                guard let choice = (root["choices"] as? [[String: Any]])?.first,
                      let message = choice["message"] as? [String: Any],
                      let text = message["content"] as? String else { throw Failure.parse }
                let finish = choice["finish_reason"] as? String
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw Failure.parse }
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                let usage = root["usage"] as? [String: Any]
                debugLog("ai: \(priority) ok \(ms) ms tokens=\(usage?["prompt_tokens"] ?? "?")/\(usage?["completion_tokens"] ?? "?")\(finish == "length" ? " cut at max_tokens" : "")")
                report(call, priority, at: started, queued: queued, outcome: "ok",
                       tokens: (usage?["prompt_tokens"] as? Int ?? 0, usage?["completion_tokens"] as? Int ?? 0))
                if rateLimitedAt != nil { rateLimitedAt = nil }
                observe(nil, seconds: Double(ms) / 1000, audio: audio != nil, notes: notesSide, generation: generation)
                return trimmed
            } catch let failure as Failure {
                report(call, priority, at: started, queued: queued, outcome: Self.name(failure))
                observe(failure, audio: audio != nil, notes: notesSide, generation: generation)
                guard failure == .rateLimited else { throw failure }
                let wait = rateLimited(waits.isEmpty ? 1 : waits[min(attempt, waits.count) - 1], retryAfter: lastRetryAfter, gate: gate)
                guard attempt <= waits.count, let wait else {
                    rateLimitedAt = Date()
                    throw failure
                }
                debugLog("ai: \(priority) 429, retry in \(String(format: "%.1f", wait)) s")
            }
        }
        throw Failure.rateLimited
    }

    nonisolated static func retryWaits(_ priority: Priority, audio: Bool = false, patient: Bool = false) -> [Double] {
        switch priority {
        case .notes: return patient ? [1, 2, 4, 8, 16, 30] : [1, 2, 4]
        case .translate: return audio ? [1, 2, 4, 8] : []
        case .speak: return audio ? [1] : []
        }
    }

    nonisolated static let maxPause: Double = 30

    nonisolated static func retryAfterSeconds(_ value: String?, now: Date = Date()) -> Double? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let seconds = Double(value) { return max(0, seconds) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: value).map { max(0, $0.timeIntervalSince(now)) }
    }

    private func rateLimited(_ backoff: Double, retryAfter: Double?, gate: StartGate) -> Double? {
        let wait = max(backoff, retryAfter ?? 0) + Double.random(in: 0...0.5)
        gate.pausedUntil = max(gate.pausedUntil, Date().addingTimeInterval(min(wait, Self.maxPause)))
        return wait <= Self.maxPause ? wait : nil
    }

    var onCall: ((AICall) -> Void)?

    struct CallLabel { let provider, model, role: String }

    private func report(_ call: CallLabel, _ priority: Priority, at started: Date, queued: Double, outcome: String,
                        tokens: (Int, Int) = (0, 0), chars: Int = 0, firstAudio: Double? = nil) {
        onCall?(AICall(at: started, provider: call.provider, model: call.model, role: call.role, priority: "\(priority)",
                       queue: queued, seconds: Date().timeIntervalSince(started), outcome: outcome,
                       promptTokens: tokens.0, completionTokens: tokens.1, chars: chars, firstAudio: firstAudio))
    }

    static func name(_ failure: Failure) -> String {
        switch failure {
        case .http(let code): "http\(code)"
        default: "\(failure)"
        }
    }

    // MARK: Speech

    func speech(_ text: String, voice: String? = nil) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { cont in
            let task = Task { @MainActor [weak self] in
                guard let self else { cont.finish(throwing: CancellationError()); return }
                let c = self.config()
                guard let base = c.voiceBase, let voiceModel = c.voiceModel,
                      let key = self.credential(for: c, at: base) else { cont.finish(throwing: Failure.noKey); return }
                let asked = Date()
                await self.acquire(.speak, gate: self.gate(base))
                let queued = Date().timeIntervalSince(asked)
                let started = Date()
                var firstAudio: Double?
                let call = CallLabel(provider: c.provider.id.rawValue, model: voiceModel, role: "voice")
                func yield(_ pcm: Data) {
                    if firstAudio == nil { firstAudio = Date().timeIntervalSince(started) }
                    cont.yield(pcm)
                }
                var req = URLRequest(url: base.appendingPathComponent("audio/speech"))
                req.httpMethod = "POST"
                req.timeoutInterval = 20
                if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let body = ["model": voiceModel, "input": text, "response_format": "pcm", "voice": voice ?? c.voices.first?.id ?? "alloy"]
                req.httpBody = try? JSONSerialization.data(withJSONObject: body)
                do {
                    let (bytes, response) = try await self.session.bytes(for: req, delegate: AIRedirects.shared)
                    let http = response as? HTTPURLResponse
                    switch http?.statusCode ?? 0 {
                    case 200: break
                    case 401, 403:
                        if c == self.config(), AIKey.origin(base) == AIKey.origin(c.base) { self.keyState = .invalid }
                        throw Failure.invalidKey
                    case 429: throw Failure.rateLimited
                    case let code: throw Failure.http(code)
                    }
                    let type = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
                    guard type.isEmpty || type.hasPrefix("audio/") || type.contains("octet-stream") else { throw Failure.parse }
                    var chunk = Data()
                    for try await byte in bytes {
                        chunk.append(byte)
                        if chunk.count == 4800 { yield(chunk); chunk.removeAll(keepingCapacity: true) }
                    }
                    if !chunk.isEmpty { yield(chunk) }
                    guard firstAudio != nil else { throw Failure.parse }
                    self.report(call, .speak, at: started, queued: queued, outcome: "ok", chars: text.count, firstAudio: firstAudio)
                    self.lastVoice = (true, Date())
                    cont.finish()
                } catch {
                    let outcome = Task.isCancelled ? "cancelled" : (error as? Failure).map(Self.name) ?? "network"
                    self.report(call, .speak, at: started, queued: queued, outcome: outcome, chars: text.count, firstAudio: firstAudio)
                    if !Task.isCancelled { self.lastVoice = (false, Date()) }
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Recognition

    func transcribe(_ wav: Data, language: String?, timeout: TimeInterval = 12,
                    role: String = "heard-them") async throws -> (text: String, language: String?) {
        let c = config()
        guard let base = c.hearBase, let key = credential(for: c, at: base), let model = c.hearModel else { throw Failure.noKey }
        let asked = Date()
        await acquire(.translate)
        let queued = Date().timeIntervalSince(asked)
        let started = Date()
        let call = CallLabel(provider: c.provider.id.rawValue, model: model, role: role)
        var req = URLRequest(url: base.appendingPathComponent("audio/transcriptions"))
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        let boundary = "cicada-" + UUID().uuidString
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        func body(_ format: String) -> Data {
            var fields = [("model", model), ("temperature", "0"), ("response_format", format)]
            if let language { fields.append(("language", String(language.prefix { $0 != "-" }))) }
            return Self.multipart(fields: fields, file: wav, boundary: boundary)
        }
        req.httpBody = body(noVerboseJSON ? "json" : "verbose_json")
        do {
            if c.builtIn {
                do { try await startEngine?() } catch {
                    debugLog("engine: not started: \(error)")
                    throw Failure.network
                }
                var fields = [("model", model), ("stream", "true"), ("include_generation_metadata", "true")]
                if let language { fields.append(("language", String(language.prefix { $0 != "-" }))) }
                req.httpBody = Self.multipart(fields: fields, file: wav, boundary: boundary)
                guard let heard = Self.engineReply(try await send(req, key: key, contentType: nil)) else { throw Failure.parse }
                report(call, .translate, at: started, queued: queued, outcome: "ok", chars: heard.text.count)
                return heard
            }
            var data: Data
            do {
                data = try await send(req, key: key, contentType: nil)
            } catch Failure.http(let code) where (code == 400 || code == 422) && !noVerboseJSON {
                req.httpBody = body("json")
                do { data = try await send(req, key: key, contentType: nil) } catch { throw Failure.http(code) }
                debugLog("speech server: verbose_json refused (HTTP \(code)), plain json from now on")
                if config().hearBase == base { noVerboseJSON = true }
            }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = root["text"] as? String else { throw Failure.parse }
            report(call, .translate, at: started, queued: queued, outcome: "ok", chars: text.count)
            let heard = root["language"] as? String ?? (root["language"] as? [String])?.first
            return (text.trimmingCharacters(in: .whitespacesAndNewlines), heard)
        } catch let failure as Failure {
            report(call, .translate, at: started, queued: queued, outcome: Self.name(failure))
            if failure == .rateLimited { _ = rateLimited(1, retryAfter: lastRetryAfter, gate: gate()) }
            throw failure
        } catch {
            report(call, .translate, at: started, queued: queued, outcome: "parse")
            throw Failure.parse
        }
    }

    nonisolated static func engineReply(_ data: Data) -> (text: String, language: String?)? {
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) where line.hasPrefix("data:") {
            guard let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any],
                  event["type"] as? String == "transcript.text.done", let text = event["text"] as? String else { continue }
            let language = (event["generation_metadata"] as? [String: Any])?["language"] as? String
            return (text.trimmingCharacters(in: .whitespacesAndNewlines), language)
        }
        return nil
    }

    nonisolated static func multipart(fields: [(String, String)], file: Data, boundary: String) -> Data {
        var d = Data()
        for (name, value) in fields {
            d.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        d.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        d.append(file)
        d.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return d
    }

    // MARK: Transport

    private var legacyTokenLimits = Set<String>()

    private struct UnsupportedParameter: Error {
        let field: String
        let status: Int

        init?(_ data: Data, status: Int, fields: Set<String>) {
            guard status == 400 || status == 422,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let error = root["error"] as? [String: Any]
            let message = (error?["message"] as? String ?? "").lowercased()
            let detail = root["detail"] as? [[String: Any]] ?? []
            for field in ["max_completion_tokens", "max_tokens", "response_format"] where fields.contains(field) {
                let named = (error?["param"] as? String).map { $0 == field } ?? (message.contains(field) ||
                    (field == "response_format" && (message.contains("json_object") || message.contains("json mode"))))
                let unsupported = error?["code"] as? String == "unsupported_parameter" ||
                    ["unsupported", "not supported", "does not support", "unknown", "unrecognized", "unexpected", "not permitted", "not allowed"].contains(where: message.contains)
                if (named && unsupported) || detail.contains(where: {
                    ($0["loc"] as? [String])?.last == field && $0["type"] as? String == "extra_forbidden"
                }) {
                    self.field = error?["param"] as? String ?? field
                    self.status = status
                    return
                }
            }
            return nil
        }
    }

    private func postChat(_ body: [String: Any], base: URL? = nil, key: String, timeout: TimeInterval,
                          notes: Bool = false) async throws -> [String: Any] {
        guard let base else { throw Failure.noKey }
        let model = body["model"] as? String ?? ""
        let route = base.absoluteString + "#" + model
        var payload = body
        let modern = "max_completion_tokens", legacy = "max_tokens"
        let field = legacyTokenLimits.contains(route) ? legacy : modern
        if field == legacy { payload[legacy] = payload.removeValue(forKey: modern) }
        do {
            return try await post("chat/completions", body: payload, base: base, key: key, timeout: timeout, notes: notes)
        } catch let rejection as UnsupportedParameter where rejection.field == field {
            let other = field == modern ? legacy : modern
            payload[other] = payload.removeValue(forKey: field)
            do {
                let result = try await post("chat/completions", body: payload, base: base, key: key, timeout: timeout, notes: notes)
                if other == legacy { legacyTokenLimits.insert(route) } else { legacyTokenLimits.remove(route) }
                return result
            } catch let rejection as UnsupportedParameter where rejection.field != "response_format" { throw Failure.http(rejection.status) }
        } catch let rejection as UnsupportedParameter where rejection.field != "response_format" { throw Failure.http(rejection.status) }
    }

    private func post(_ path: String, body: [String: Any], base: URL? = nil, key: String, timeout: TimeInterval,
                      notes: Bool = false) async throws -> [String: Any] {
        guard let base = base ?? config().base else { throw Failure.noKey }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await send(req, key: key, notes: notes, fields: Set(body.keys))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.parse }
        return root
    }

    private func getData(_ path: String, base: URL? = nil, key: String, notes: Bool = false, markKeyInvalid: Bool = true) async throws -> Data {
        guard let base = base ?? config().base else { throw Failure.noKey }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.timeoutInterval = 15
        return try await send(req, key: key, notes: notes, markKeyInvalid: markKeyInvalid)
    }

    private func send(_ request: URLRequest, key: String, contentType: String? = "application/json",
                      notes: Bool = false, markKeyInvalid: Bool = true, fields: Set<String> = []) async throws -> Data {
        let generation = settingsGeneration
        var req = request
        if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req, delegate: AIRedirects.shared)
        } catch let e as URLError where e.code == .timedOut {
            throw Failure.timeout
        } catch {
            debugLog("ai: network error \(error.localizedDescription)")
            throw Failure.network
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: return data
        case 401, 403:
            if !notes, markKeyInvalid, generation == settingsGeneration, key == self.key, keyState != .invalid { keyState = .invalid }
            throw Failure.invalidKey
        case 429:
            lastRetryAfter = Self.retryAfterSeconds((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After"))
            throw Failure.rateLimited
        default:
            debugLog("ai: HTTP \(code)")
            if !fields.isEmpty, let error = UnsupportedParameter(data, status: code, fields: fields) { throw error }
            throw Failure.http(code)
        }
    }

    // MARK: Start gate

    private final class StartGate {
        var lastStart = Date.distantPast
        var waiting: [(priority: Priority, seq: Int, resume: CheckedContinuation<Void, Never>)] = []
        var pumping = false
        var pausedUntil = Date.distantPast
    }
    private var gates: [String: StartGate] = [:]
    private var seq = 0
    private var lastRetryAfter: Double?

    private static func server(_ base: URL?) -> String {
        guard let base, let host = base.host else { return "" }
        return base.port.map { "\(host):\($0)" } ?? host
    }

    private func gate(_ base: URL? = nil) -> StartGate {
        let host = Self.server(base ?? config().base)
        if let g = gates[host] { return g }
        let g = StartGate()
        gates[host] = g
        return g
    }

    @discardableResult
    private func acquire(_ priority: Priority, ticket: Int? = nil, gate g: StartGate? = nil) async -> Int {
        let gate = g ?? self.gate()
        let n: Int
        if let ticket { n = ticket } else { seq += 1; n = seq }
        if gate.waiting.isEmpty && Date().timeIntervalSince(gate.lastStart) >= provider.spacing && gate.pausedUntil <= Date() {
            gate.lastStart = Date()
            return n
        }
        await withCheckedContinuation { cont in
            gate.waiting.append((priority, n, cont))
            pump(gate)
        }
        return n
    }

    private func pump(_ gate: StartGate) {
        guard !gate.pumping, !gate.waiting.isEmpty else { return }
        gate.pumping = true
        let now = Date()
        let wait = max(0, provider.spacing - now.timeIntervalSince(gate.lastStart), gate.pausedUntil.timeIntervalSince(now))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                gate.pumping = false
                if gate.pausedUntil > Date() { self.pump(gate); return }
                guard let i = gate.waiting.indices.min(by: {
                    (gate.waiting[$0].priority, gate.waiting[$0].seq) < (gate.waiting[$1].priority, gate.waiting[$1].seq)
                }) else { return }
                let next = gate.waiting.remove(at: i)
                gate.lastStart = Date()
                next.resume.resume()
                self.pump(gate)
            }
        }
    }
}

private final class AIRedirects: NSObject, URLSessionTaskDelegate {
    static let shared = AIRedirects()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(AIKey.origin(response.url) == AIKey.origin(request.url) ? request : nil)
    }
}
