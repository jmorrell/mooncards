import SwiftUI

struct CardChatSheet: View {
    let card: CardRecord
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var history: [Bubble] = []
    @State private var text = ""
    @State private var waiting = false
    @State private var failure: String?
    @State private var expanded = false
    @State private var deleted = false
    @FocusState private var writing: Bool
    private var current: CardRecord { store.card(card.id) ?? card }
    private let prompts = ["Explain nuance", "2 example sentences", "Check regional slang", "Improve this card"]

    struct Bubble: Identifiable {
        let id = UUID()
        let message: ChatMessage
        var sources: [ChatSource] = []
        var actions: [ChatAction] = []
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            banner
                            ForEach(history) { bubble in row(bubble) }
                            if waiting {
                                HStack { ProgressView(); Text("Thinking…").font(.footnote); Spacer() }
                            }
                            if let failure {
                                Text(failure).foregroundStyle(Color.ember).font(.footnote)
                            }
                            if !store.online {
                                Label("Reconnect to ask a question.", systemImage: "wifi.slash").font(.footnote)
                            }
                            Color.clear.frame(height: 1).id("end")
                        }.padding(.horizontal, 16).padding(.top, 8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: waiting) { withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
                    .onChange(of: writing) { if writing && !history.isEmpty { proxy.scrollTo("end", anchor: .bottom) } }
                }
                if deleted || store.card(card.id) == nil {
                    Label("This card has been deleted.", systemImage: "trash")
                        .font(.footnote.weight(.medium)).foregroundStyle(Color.muted).padding()
                } else { composer }
            }
            .background(Color.canvas)
            .navigationTitle("Ask AI").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !history.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") {
                            history = []
                            text = ""
                            failure = nil
                        }.disabled(waiting)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }.presentationDragIndicator(.visible)
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: "rectangle.stack.fill").foregroundStyle(Color.pine)
                Text("This card").overline()
                Spacer()
                Button(expanded ? "Less" : "More") { withAnimation { expanded.toggle() } }
                    .font(.caption.bold()).foregroundStyle(Color.pine)
            }
            MarkdownText(current.front, style: store.cardStyle, size: .headline, weight: .semibold)
                .lineLimit(expanded ? nil : 2)
            MarkdownText(current.back, style: store.cardStyle, size: .subheadline)
                .lineLimit(expanded ? nil : 2).foregroundStyle(Color.muted)
            TagStrip(tags: current.tags)
            if let context = current.context, !context.isEmpty {
                Text(context).font(.caption).lineLimit(expanded ? nil : 2).foregroundStyle(Color.muted)
            }
        }.padding(14).panel(18)
    }

    private func row(_ bubble: Bubble) -> some View {
        let mine = bubble.message.role == .user
        return VStack(alignment: mine ? .trailing : .leading, spacing: 7) {
            MarkdownText(bubble.message.content)
                .textSelection(.enabled).padding(.horizontal, 15).padding(.vertical, 11)
                .foregroundStyle(mine ? Color.white : Color.ink)
                .background(mine ? Color(red: 0.04, green: 0.5, blue: 0.27) : Color.paper,
                            in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: mine ? 20 : 5,
                                                       bottomTrailingRadius: mine ? 5 : 20, topTrailingRadius: 20))
            ForEach(Array(bubble.sources.enumerated()), id: \.offset) { _, source in
                if let url = URL(string: source.url), ["https", "http"].contains(url.scheme?.lowercased()) {
                    Link(destination: url) {
                        Label(source.title, systemImage: "arrow.up.right.square")
                            .lineLimit(1).font(.caption.weight(.medium)).padding(9)
                            .foregroundStyle(Color.sea).background(Color.sea.opacity(0.09), in: Capsule())
                    }
                }
            }
            ForEach(Array(bubble.actions.enumerated()), id: \.offset) { _, action in
                let color: Color = switch action.type {
                case .createCard: .pine
                case .updateCard: .sea
                case .deleteCard: .ember
                }
                let icon = switch action.type {
                case .createCard: "plus.circle.fill"
                case .updateCard: "pencil.circle.fill"
                case .deleteCard: "trash.fill"
                }
                Label(action.summary, systemImage: icon)
                    .font(.caption.weight(.semibold)).lineLimit(3).padding(10)
                    .foregroundStyle(color).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(mine ? .leading : .trailing, 32)
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    private var composer: some View {
        VStack(spacing: 9) {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(prompts, id: \.self) { prompt in
                        Button(prompt) { send(prompt) }
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.pine)
                            .padding(.horizontal, 13).padding(.vertical, 9).panel(20)
                    }
                }.padding(.horizontal, 16)
            }.scrollIndicators(.hidden).disabled(waiting || !store.online)
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ask about this card", text: $text, axis: .vertical)
                    .lineLimit(1...5).focused($writing).padding(.leading, 12).padding(.vertical, 9)
                Button { send(text) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 35)).padding(3)
                }
                .disabled(waiting || !store.online || text.trimmed.isEmpty || text.utf16.count > 8000)
                .accessibilityLabel("Send")
            }.padding(4).panel(24).padding(.horizontal, 16)
            Text(text.utf16.count > 8000 ? "Keep the message under 8,000 characters." :
                    "Chat clears when you close this sheet. Card changes stay.")
                .font(.caption2).foregroundStyle(Color.muted)
        }.padding(.vertical, 9)
    }

    private func send(_ prompt: String) {
        guard !waiting, store.online, !prompt.trimmed.isEmpty else { return }
        waiting = true
        failure = nil
        text = ""
        let message = ChatMessage(role: .user, content: prompt.trimmed)
        history.append(Bubble(message: message))
        let messages = history.suffix(23).map(\.message)
        Task {
            defer { waiting = false }
            do {
                let response = try await store.ask(about: current, messages: messages)
                deleted = response.actions.contains { $0.type == .deleteCard && $0.cardUuid == card.id }
                history.append(Bubble(message: ChatMessage(role: .assistant, content: response.reply),
                                      sources: response.sources, actions: response.actions))
                if response.mutated, let error = store.syncError { failure = "Card changes need another sync. \(error)" }
            } catch {
                history.removeLast()
                if text.isEmpty { text = prompt }
                failure = error.localizedDescription
            }
        }
    }
}
