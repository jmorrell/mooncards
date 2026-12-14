import SwiftUI

struct CardsLibraryView: View {
    private enum Mode: String, CaseIterable { case cards = "Cards", byTag = "By Tag", list = "List" }
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var mode = Mode.cards
    @State private var editMode = EditMode.inactive
    @State private var selection: Set<String> = []
    @State private var deleting: Set<String> = []
    @State private var editing: CardRecord?
    @State private var creating = false
    @State private var chatting: CardRecord?
    private var selecting: Bool { editMode.isEditing }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { time in
                let cards = MoonCore.searchFilterCards(store.cards, query: query, at: time.date)
                VStack(spacing: 12) {
                    Picker("Library view", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).padding(.horizontal, 18).padding(.top, 6)
                    filters
                    if cards.isEmpty {
                        if store.cards.isEmpty {
                            ContentUnavailableView {
                                Label("No cards yet", systemImage: "rectangle.stack")
                            } description: { Text("Your cards will appear here.") } actions: {
                                Button("Create a Card") { creating = true }
                            }
                        } else {
                            ContentUnavailableView.search(text: query)
                        }
                    } else {
                        cardList(cards)
                    }
                    if selecting { bulkBar(cards) }
                }.background(Color.canvas)
            }
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search cards, #tags, is:due")
            .autocorrectionDisabled().textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(selecting ? "Done" : "Select") {
                        withAnimation { editMode = selecting ? .inactive : .active; selection.removeAll() }
                    }.disabled(store.cards.isEmpty && !selecting)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Create card", systemImage: "plus") { creating = true }.disabled(selecting)
                }
            }
            .sheet(isPresented: $creating) { CardEditor() }
            .sheet(item: $editing) { CardEditor(card: $0) }
            .sheet(item: $chatting) { CardChatSheet(card: $0).presentationDetents([.medium, .large]) }
            .confirmationDialog("Delete \(deleting.count) \(deleting.count == 1 ? "card" : "cards")?",
                                isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    store.delete(deleting)
                    selection = []
                    deleting = []
                    editMode = .inactive
                }
            } message: { Text("This also removes the selected cards from your other devices after sync.") }
        }
    }

    private var filters: some View {
        let tags = Set(store.cards.flatMap(\.tags)).sorted()
        return ScrollView(.horizontal) {
            HStack(spacing: 7) {
                filter("Due", token: "is:due", icon: "clock")
                filter("New", token: "is:new", icon: "sparkle")
                filter("Flagged", token: "is:flagged", icon: "flag.fill")
                ForEach(tags, id: \.self) { name in filter("#\(name)", token: "#\(name)") }
            }.padding(.horizontal, 18)
        }.scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
    }

    private func filter(_ title: String, token: String, icon: String? = nil) -> some View {
        let tokens = query.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        let enabled = tokens.contains { $0.lowercased() == token }
        return Button {
            var next = tokens.filter { $0.lowercased() != token }
            if !enabled {
                if token == "is:due" || token == "is:new" {
                    next.removeAll { ["is:due", "is:new"].contains($0.lowercased()) }
                }
                next.append(token)
            }
            query = next.joined(separator: " ")
        } label: {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }.font(.caption.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 35)
                .foregroundStyle(enabled ? Color.paper : Color.ink)
                .background(enabled ? Color.pine : Color.paper, in: Capsule())
                .overlay { Capsule().strokeBorder(enabled ? .clear : Color.rule) }
        }.buttonStyle(.plain).accessibilityAddTraits(enabled ? .isSelected : [])
    }

    private func cardList(_ cards: [CardRecord]) -> some View {
        List(selection: selecting ? $selection : nil) {
            if mode == .byTag {
                let sections = groups(cards)
                ForEach(sections, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.cards) { card in row(card) }
                    }
                }
            } else {
                ForEach(cards) { card in row(card) }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        .refreshable { await store.sync() }
        .onChange(of: cards.map(\.id)) { selection.formIntersection(cards.map(\.id)) }
    }

    private struct Grouping { let title: String; let cards: [CardRecord] }

    private func groups(_ cards: [CardRecord]) -> [Grouping] {
        var groups = [String: [CardRecord]]()
        for card in cards {
            for name in card.tags.isEmpty ? ["Untagged"] : card.tags.map({ "#\($0)" }) {
                groups[name, default: []].append(card)
            }
        }
        return groups.keys.sorted().map { Grouping(title: $0, cards: groups[$0] ?? []) }
    }

    private func row(_ card: CardRecord) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            if selecting {
                content(card)
            } else {
                Button { editing = card } label: { content(card) }.buttonStyle(.plain)
            }
            if mode == .cards {
                TagStrip(tags: card.tags)
                Divider()
                HStack(spacing: 9) {
                    let bucket = card.bucket()
                    Text(bucket.rawValue.capitalized).font(.caption.bold())
                        .foregroundStyle(bucket == .due ? Color.honey : Color.pine)
                    Spacer()
                    if !selecting {
                        Button("Ask AI", systemImage: "sparkles") { chatting = card }
                        CopyButton(value: card.clipboardText)
                        Button("Flag", systemImage: card.flagged ? "flag.fill" : "flag") { store.toggleFlag(card.id) }
                            .foregroundStyle(card.flagged ? Color.orange : Color.muted)
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = [card.id] }
                    }
                }.labelStyle(.iconOnly).font(.subheadline.weight(.medium)).buttonStyle(.borderless)
                    .tint(Color.muted).frame(minHeight: 35)
            }
        }
        .padding(.horizontal, mode == .cards ? 16 : 4)
        .padding(.top, mode == .cards ? 16 : 8).padding(.bottom, 8)
        .background {
            if mode == .cards {
                RoundedRectangle(cornerRadius: 21).fill(Color.paper)
                    .strokeBorder(selection.contains(card.id) ? Color.pine : Color.rule)
            }
        }
        .tag(card.id)
        .listRowBackground(Color.clear)
        .listRowSeparator(mode == .cards ? .hidden : .visible)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !selecting {
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = [card.id] }
                Button("Edit", systemImage: "pencil") { editing = card }.tint(.blue)
            }
        }
        .swipeActions(edge: .leading) {
            if !selecting {
                Button("Flag", systemImage: "flag") { store.toggleFlag(card.id) }.tint(.orange)
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = card.clipboardText }.tint(.green)
            }
        }
    }

    private func content(_ card: CardRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                MarkdownText(card.front, style: store.cardStyle, size: .headline, weight: .semibold)
                    .foregroundStyle(Color.ink).lineLimit(mode == .cards ? 4 : 1)
                MarkdownText(card.back, style: store.cardStyle, size: .subheadline)
                    .foregroundStyle(Color.muted).lineLimit(mode == .cards ? 5 : 1)
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if mode != .cards && card.flagged { Image(systemName: "flag.fill").foregroundStyle(.orange) }
            if !selecting { Image(systemName: "pencil").font(.callout).foregroundStyle(Color.muted) }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    private func bulkBar(_ cards: [CardRecord]) -> some View {
        HStack {
            Button(selection.count == cards.count ? "Deselect All" : "Select All") {
                selection = selection.count == cards.count ? [] : Set(cards.map(\.id))
            }
            Spacer()
            Button("Delete \(selection.count)", systemImage: "trash", role: .destructive) { deleting = selection }
                .disabled(selection.isEmpty)
        }.font(.subheadline.weight(.semibold)).padding(.horizontal, 20).padding(.bottom, 12)
    }
}
