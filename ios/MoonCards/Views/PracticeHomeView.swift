import SwiftUI

struct PracticeHomeView: View {
    @Environment(AppStore.self) private var store
    @State private var active: StudySession?
    @State private var creating = false

    var body: some View {
        NavigationStack {
            ZStack {
                StudyBackground()
                TimelineView(.periodic(from: .now, by: 60)) { time in
                    let count = MoonCore.practiceReadyCount(cards: store.cards, config: store.practice, at: time.date)
                    let tags = MoonCore.computeTagSummaries(store.cards, at: time.date)
                    let pool = practicePool
                    let due = pool.filter { $0.bucket(at: time.date) == .due }.count
                    let fresh = pool.filter { $0.bucket(at: time.date) == .new }.count
                    ScrollView {
                        VStack(spacing: 22) {
                            if store.cards.isEmpty {
                                emptyDeck
                            } else {
                                hero(count: count, due: due, fresh: fresh, total: pool.count, poolEmpty: pool.isEmpty)
                                if !tags.isEmpty { tagPicker(tags) }
                                controls
                            }
                            offlinePanel
                        }
                        .frame(maxWidth: 560)
                        .padding(.horizontal, 20).padding(.bottom, 32)
                        .frame(maxWidth: .infinity)
                    }
                    .refreshable { await store.sync() }
                    .onChange(of: tags.map(\.id), initial: true) {
                        let valid = store.practice.selectedTags.intersection(tags.map(\.id))
                        if valid != store.practice.selectedTags { setTags(valid) }
                    }
                }
            }
            .navigationTitle("Practice").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New card", systemImage: "plus") { creating = true }
                }
            }
            .sheet(isPresented: $creating) { CardEditor() }
            .fullScreenCover(item: $active) { session in PracticeSessionView(session: session) }
        }
    }

    private var practicePool: [CardRecord] {
        let selected = store.practice.selectedTags
        return selected.isEmpty ? store.cards : store.cards.filter { !selected.isDisjoint(with: $0.tags) }
    }

    private func hero(count: Int, due: Int, fresh: Int, total: Int, poolEmpty: Bool) -> some View {
        VStack(spacing: 17) {
            VStack(spacing: 7) {
                Text("Cards in this run").overline()
                ZStack {
                    ForEach([-1, 1], id: \.self) { sign in
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(sign == 1 ? Color.accentColor.opacity(0.23) : Color.accentColor.opacity(0.14))
                            .frame(width: 95, height: 86)
                            .rotationEffect(.degrees(14 * Double(sign)))
                            .offset(x: 26 * CGFloat(sign), y: 6)
                    }
                    Text("\(count)")
                        .font(.system(size: 63, weight: .bold, design: .rounded)).tracking(-2)
                        .foregroundStyle(Color.ink).minimumScaleFactor(0.65)
                        .contentTransition(.numericText())
                        .frame(width: 110, height: 97).panel(20)
                        .overlay(alignment: .topTrailing) {
                            Glint().fill(Color.sunny).frame(width: 20, height: 25).offset(x: 16, y: -3)
                        }
                }.frame(height: 114)
                    .animation(.spring(duration: 0.36), value: count)
                HStack(spacing: 12) {
                    metric(due, "due")
                    Text("·")
                    metric(fresh, "new")
                    Text("·")
                    metric(total, "total")
                }.font(.subheadline).foregroundStyle(Color.muted)
            }
            .padding(.top, 10)
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                active = MoonCore.practiceBuildSession(cards: store.cards, config: store.practice,
                                                       at: .now, ahead: count == 0)
            } label: {
                Label(count == 0 ? "Practice Ahead" : "Start Flashcards", systemImage: "play.fill")
            }
            .buttonStyle(PrimaryButton()).disabled(poolEmpty)
            if count == 0 {
                Text(store.practice.queueMode == .newOnly ? "No new cards. Practice ahead includes reviewed cards." :
                    "All caught up. Practice ahead includes scheduled cards.")
                    .font(.footnote).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            }
        }
    }

    private func metric(_ value: Int, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text("\(value)").bold().monospacedDigit().foregroundStyle(Color.ink)
            Text(label)
        }.accessibilityElement(children: .combine)
    }

    private func setTags(_ tags: Set<String>) {
        var config = store.practice
        config.selectedTags = tags
        if tags.count != 1 { config.multipleChoice = false }
        store.practice = config
    }

    private func tagPicker(_ tags: [TagSummary]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Decks").overline()
                Spacer()
                if store.practice.selectedTags.isEmpty {
                    Text("Ready / total").font(.caption).foregroundStyle(Color.muted)
                } else {
                    Button("Clear") { setTags([]) }.font(.caption.bold()).foregroundStyle(Color.pine)
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(tags) { tag in
                        let selected = store.practice.selectedTags.contains(tag.name)
                        Button {
                            var next = store.practice.selectedTags
                            if selected { next.remove(tag.name) } else { next.insert(tag.name) }
                            setTags(next)
                        } label: {
                            HStack(spacing: 7) {
                                Text("#\(tag.name)").font(.subheadline.weight(.semibold))
                                Text("\(tag.ready)/\(tag.total)").font(.caption.monospacedDigit()).opacity(0.78)
                            }
                            .padding(.horizontal, 13).frame(minHeight: 38)
                            .foregroundStyle(selected ? Color.paper : Color.ink)
                            .background(selected ? Color.pine : Color.paper, in: Capsule())
                            .overlay { Capsule().strokeBorder(selected ? .clear : Color.rule) }
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private var controls: some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 0) {
            Text("Card Mix").overline().padding(.bottom, 10)
            Picker("Card Mix", selection: $store.practice.queueMode) {
                ForEach(QueueMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented).padding(.bottom, 10)
            Toggle(isOn: $store.practice.shuffle) { row("Shuffle", "shuffle") }.frame(minHeight: 52)
            Divider()
            Toggle(isOn: $store.practice.reverseCards) {
                row("Reverse", "arrow.left.arrow.right", hint: "Answer first on every other card")
            }.frame(minHeight: 63)
            Divider()
            Toggle(isOn: $store.practice.multipleChoice) {
                row("Multiple Choice", "list.bullet.circle",
                    hint: store.practice.selectedTags.count == 1 ? "Mix in questions with four short answers" : "Select one deck to enable")
            }.disabled(store.practice.selectedTags.count != 1).frame(minHeight: 65)
            Divider()
            Stepper(value: $store.practice.cardCount, in: 1...100) {
                HStack {
                    row("Cards", "rectangle.stack")
                    Spacer()
                    Text("\(store.practice.cardCount)").fontWeight(.semibold).monospacedDigit()
                }
            }.frame(minHeight: 55)
        }.foregroundStyle(Color.ink).padding(.horizontal, 17).padding(.top, 18).padding(.bottom, 6).panel()
    }

    private func row(_ title: String, _ symbol: String, hint: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(Color.pine)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                if let hint { Text(hint).font(.caption).foregroundStyle(Color.muted) }
            }
        }.padding(.vertical, 5)
    }

    private var offlinePanel: some View {
        HStack(spacing: 12) {
            Image(systemName: "airplane").font(.title3).foregroundStyle(Color.pine)
                .frame(width: 40, height: 40).background(Color.mist, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(!store.online ? "Airplane Mode" : store.pendingCount > 0 ? "\(store.pendingCount) queued" :
                     store.snapshot.lastSyncedAt == nil ? "Offline Sync" : "Offline ready").font(.subheadline.bold())
                Text("\(store.cards.count) cards on this device").font(.caption).foregroundStyle(Color.muted)
                if let error = store.syncError { Text(error).font(.caption).foregroundStyle(Color.ember) }
            }
            Spacer()
            Button { Task { await store.sync() } } label: {
                if store.syncing { ProgressView() } else { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
            }
            .font(.subheadline.bold()).buttonStyle(.bordered).buttonBorderShape(.capsule)
            .disabled(!store.online || store.syncing)
        }.padding(15).panel()
    }

    private var emptyDeck: some View {
        VStack(spacing: 17) {
            DeckMark().padding(.top, 48)
            Text("Start your deck").font(.system(.title, design: .rounded, weight: .bold))
            Text("Write your first card or try a set of Mexican Spanish phrases for travel.")
                .foregroundStyle(Color.muted).multilineTextAlignment(.center)
            Button { creating = true } label: { Label("Create First Card", systemImage: "plus") }
                .buttonStyle(PrimaryButton()).padding(.top, 8)
            Button { Task { await store.loadStarter() } } label: {
                Label(store.seeding ? "Loading…" : "Load Mexican Spanish Starter Pack", systemImage: "sparkles")
            }.disabled(!store.online || store.seeding).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pine)
        }.padding(.bottom, 12)
    }
}
