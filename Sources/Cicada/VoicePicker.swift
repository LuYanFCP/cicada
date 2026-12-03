import AVFoundation
import SwiftUI

struct VoiceSection: View {
    @ObservedObject var model: AppModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var ai: AIClient

    @State private var tab: String?

    private var roomKey: String { VoiceCatalog.key(for: model.speak.targetCode) }
    private var current: String { tab ?? roomKey }
    private var language: String { current == "zh" ? "zh-CN" : current }
    private var chosen: String? { model.voiceID(for: language) }
    private var roomLanguage: String { roomKey == "zh" ? "zh-CN" : roomKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("声音").font(.system(size: 13)).foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                chip
            }
            .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 46)
            if model.voicePickerOpen { picker.padding(.horizontal, 16).padding(.bottom, 14) }
        }
    }

    // MARK: Chip

    private var roomOption: VoiceOption? {
        let id = model.voiceID(for: roomLanguage)
        return VoiceCatalog.options(for: roomLanguage).first { $0.id == id }
    }

    private var chip: some View {
        let v = roomOption
        return HStack(spacing: 8) {
            playButton(v?.id ?? "", highlighted: true, enabled: v != nil) {
                if let v { model.previewVoice(v.id, language: roomLanguage) }
            }
            Button { withAnimation(.easeOut(duration: 0.15)) { model.voicePickerOpen.toggle(); tab = nil } } label: {
                HStack(spacing: 6) {
                    Text(v?.name ?? L("系统声音")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let v { Text(summary(v)).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1) }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.tertiary)
                        .rotationEffect(.degrees(model.voicePickerOpen ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("选择对方听到的声音"))
        }
        .padding(.leading, 4).padding(.trailing, 10).frame(height: 36)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().stroke(model.voicePickerOpen ? Palette.accent : Palette.line, lineWidth: 1))
        .fixedSize()
    }

    private func summary(_ v: VoiceOption) -> String {
        switch v.kind {
        case .cloud: return v.tags.joined(separator: " · ")
        case .system: return [v.tags.first, L("本机")].compactMap { $0 }.joined(separator: " · ")
        }
    }

    // MARK: Picker

    private var picker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(current == roomKey ? L("每种语言各记一个声音") : L("对方说\(title(current))时用")).font(.system(size: 12))
                    .foregroundStyle(Palette.tertiary)
                Spacer()
                PillMenu(value: title(current) + (current == roomKey ? L("（当前）") : ""),
                         options: VoiceCatalog.languages.map { ($0.key, $0.title + ($0.key == roomKey ? L("（当前）") : "")) }) {
                    tab = $0 == roomKey ? nil : $0
                }
            }
            VStack(spacing: 0) {
                ForEach(VoiceCatalog.options(for: language)) { v in
                    row(v)
                    Divider()
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.line, lineWidth: 1))
            Text(footnote).font(.system(size: 11)).foregroundStyle(Palette.tertiary)
        }
        .padding(.leading, 34)
    }

    private func title(_ key: String) -> String {
        VoiceCatalog.languages.first { $0.key == key }?.title ?? targetName(key)
    }

    private func row(_ v: VoiceOption) -> some View {
        let selected = chosen == v.id
        let usable = !v.needsKey || ai.speaks
        return Button { if usable { model.setVoice(v.id, for: language) } } label: {
            HStack(spacing: 10) {
                playButton(v.id, highlighted: selected, enabled: usable) { model.previewVoice(v.id, language: language) }
                Text(v.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    .frame(width: 88, alignment: .leading)
                Text(usable ? v.tags.prefix(2).joined(separator: " · ") : L("需要 key"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
                Spacer(minLength: 6)
                Text(v.needsKey ? L("慢约 1 秒") : L("最快")).font(.system(size: 11)).foregroundStyle(Palette.tertiary)
                Radio(on: selected)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selected ? Palette.accentWash : Color.clear)
            .opacity(usable ? 1 : 0.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func playButton(_ id: String, highlighted: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        let playing = model.previewing == id
        return Button(action: action) {
            ZStack {
                Circle().fill(highlighted ? Palette.accent : Palette.fill)
                if playing {
                    Spinner(size: 11, track: highlighted ? Color.white.opacity(0.4) : Palette.accentPale)
                } else {
                    Image(systemName: "play.fill").font(.system(size: 9))
                        .foregroundStyle(highlighted ? Color.white : Palette.ink)
                }
            }
            .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || playing)
        .help("试听")
        .accessibilityLabel(L("试听"))
    }

    private var footnote: String {
        ai.speaks ? L("\(ai.provider.name) 用不了时，自动换本机声音") : L("这个服务不出声音，用本机声音")
    }
}

struct Radio: View {
    let on: Bool
    var body: some View {
        ZStack {
            Circle().stroke(on ? Palette.accent : Palette.placeholder, lineWidth: 1.5)
            if on { Circle().fill(Palette.accent).frame(width: 8, height: 8) }
        }
        .frame(width: 16, height: 16)
    }
}
