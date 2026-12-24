import SwiftUI

struct ChatView: View {
    @ObservedObject var model: AppModel
    var close: () -> Void
    @FocusState private var typing: Bool

    private let teal = Color(red: 0.05, green: 0.52, blue: 0.6)

    var body: some View {
        VStack(spacing: 0) {
            header
            transcript
            ForEach(model.requests.prefix(1)) { card($0) }
            inputBar
        }
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.primary.opacity(0.12)))
        .onReceive(NotificationCenter.default.publisher(for: .focusZakiInput)) { _ in typing = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Zaki").font(.system(.headline, design: .rounded))
            Text(status).font(.caption).foregroundStyle(.secondary)
            Spacer()
            icon(model.voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill",
                 model.voiceOn ? "Mute voice" : "Read replies aloud") { model.voiceOn.toggle() }
            icon("square.and.pencil", "New chat") { model.newChat() }
            icon("xmark", "Close") { close() }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var status: String {
        switch model.mood {
        case .listening: return "listening…"
        case .thinking: return "thinking…"
        case .working: return "working…"
        case .asking: return "needs your OK"
        default: return ""
        }
    }

    private func icon(_ name: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(help).accessibilityLabel(help)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if model.lines.isEmpty { welcome }
                    ForEach(model.lines) { row($0).id($0.id) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 14).padding(.bottom, 8)
            }
            .onChange(of: model.lines.last?.text) { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.lines.count) { proxy.scrollTo("end", anchor: .bottom) }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hold ⇧⌥Space and talk, or type below. I'll ask before I change anything.")
                .foregroundStyle(.secondary)
            ForEach(["What's taking up space in my Downloads?", "What's on my screen right now?",
                     "What did I commit today across my projects?"], id: \.self) { idea in
                Button { model.submit(idea) } label: {
                    Text(idea).padding(.horizontal, 11).padding(.vertical, 7)
                        .background(teal.opacity(0.14), in: Capsule())
                }.buttonStyle(.plain)
            }
        }.font(.callout).padding(.top, 4)
    }

    @ViewBuilder private func row(_ line: ChatLine) -> some View {
        switch line.kind {
        case .user:
            Text(line.text).textSelection(.enabled)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(teal, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
        case .zaki:
            Text(markdown(line.text)).textSelection(.enabled)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 24)
        case .action:
            Label(line.text, systemImage: "wrench.and.screwdriver")
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).padding(.leading, 4)
        case .problem:
            Label(line.text, systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }

    private func card(_ r: PermissionRequest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Can I do this? \(r.summary)").font(.callout.weight(.semibold))
            ScrollView {
                Text(r.detail).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 96).fixedSize(horizontal: false, vertical: true)
            .padding(8).background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("Deny") { model.answer(r, allow: false) }
                Spacer()
                if !r.sessionRules.isEmpty {
                    Button("Allow in this chat") { model.answer(r, allow: true, forSession: true) }
                        .help("Don't ask again for this kind of action until you start a new chat")
                }
                Button("Allow once") { model.answer(r, allow: true) }.buttonStyle(.borderedProminent).tint(teal)
            }.controlSize(.small)
        }
        .padding(12)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField(model.listening ? "Listening…" : "Ask Zaki anything", text: $model.draft, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4).focused($typing)
                .onSubmit { model.submit(model.draft); typing = true }
            Button {
                if model.listening { model.finishListening() }
                else if model.busy { model.stopEverything() }
                else { model.startListening(autoStop: true) }
            } label: {
                Image(systemName: model.busy ? "stop.fill" : model.listening ? "waveform" : "mic.fill")
                    .foregroundStyle(.white).frame(width: 30, height: 30)
                    .background(model.busy || model.listening ? Color.red.opacity(0.85) : teal, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.busy ? "Stop" : model.listening ? "Finish speaking" : "Speak")
        }
        .padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 7)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(12)
    }
}

extension Notification.Name { static let focusZakiInput = Notification.Name("focusZakiInput") }
