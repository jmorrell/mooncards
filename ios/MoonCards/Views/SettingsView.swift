import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var keys: [ApiKeyInfo] = []
    @State private var keyError: String?
    @State private var minting = false
    @State private var revoking: ApiKeyInfo?
    @State private var confirmingSignOut = false

    var body: some View {
        NavigationStack {
            form
        }
    }

    private var form: some View {
        Form {
            offline
            reviewActivitySection
            appearanceSection
            apiKeys
            starterSection
            accountSection
        }
        .navigationTitle("Settings")
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .task(id: store.online) { await loadKeys() }
        .sheet(isPresented: $minting) { mintingSheet }
        .confirmationDialog(
            "Revoke this API key?",
            isPresented: revokeDialogBinding,
            titleVisibility: .visible,
            presenting: revoking
        ) { key in
            revokeButton(for: key)
        } message: { _ in
            Text("Clients using this key will lose access.")
        }
        .confirmationDialog(
            "Sign out of Moon Cards?",
            isPresented: $confirmingSignOut,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                Task { await store.signOut() }
            }
        } message: {
            Text(signOutMessage)
        }
    }

    private var reviewActivitySection: some View {
        Section("Review Activity") {
            TimelineView(.periodic(from: .now, by: 900)) { time in
                ActivityGrid(activity: store.snapshot.activity, now: time.date)
            }
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases, id: \.self) { appearanceCase in
                    Text(appearanceCase.rawValue.capitalized).tag(appearanceCase)
                }
            }
            Picker("Card Font", selection: cardStyleBinding) {
                ForEach(CardStyle.allCases, id: \.self) { style in
                    Text(style.rawValue.capitalized)
                        .font(.system(.body, design: style.design))
                        .tag(style)
                }
            }
        }
    }

    private var cardStyleBinding: Binding<CardStyle> {
        Binding(get: { store.cardStyle }, set: { store.setStyle($0) })
    }

    private var starterSection: some View {
        Section {
            Button {
                Task { await store.loadStarter() }
            } label: {
                Label(
                    store.seeding ? "Loading…" : "Load Mexican Spanish Starter Pack",
                    systemImage: "sparkles"
                )
            }
            .disabled(!store.online || store.seeding)
            if let result = store.seedMessage {
                Text(result)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Existing cards are skipped.")
        }
    }

    private var accountSection: some View {
        Section {
            LabeledContent("Signed in as", value: store.snapshot.user?.username ?? "")
            Text(store.api.baseURL.absoluteString)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            signOutButton
        } header: {
            Text("Account")
        } footer: {
            accountFooter
        }
    }

    private var signOutButton: some View {
        Button(role: .destructive) {
            confirmingSignOut = true
        } label: {
            Label(
                store.signingOut ? "Signing Out…" : "Sign Out",
                systemImage: "rectangle.portrait.and.arrow.right"
            )
        }
        .disabled(store.signingOut)
    }

    private var accountFooter: some View {
        Label("Powered by MoonBit Native Core", systemImage: "sparkles")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .center)
            .textCase(nil)
            .padding(.top, 8)
    }

    private var mintingSheet: some View {
        MintKeySheet { new in
            keys.removeAll { $0.id == new.id }
            keys.insert(new, at: 0)
        }
    }

    private var revokeDialogBinding: Binding<Bool> {
        Binding(
            get: { revoking != nil },
            set: { if !$0 { revoking = nil } }
        )
    }

    private func revokeButton(for key: ApiKeyInfo) -> some View {
        Button("Revoke \(key.name)", role: .destructive) {
            Task { await revoke(key) }
        }
    }

    private func revoke(_ key: ApiKeyInfo) async {
        do {
            try await store.api.revokeKey(id: key.id)
            keys.removeAll { $0.id == key.id }
            keyError = nil
        } catch {
            keyError = error.localizedDescription
        }
    }

    private var signOutMessage: String {
        store.pendingCount > 0
            ? "Queued changes will stay on this device until you sign back in to this account."
            : "The downloaded deck will be removed from this device."
    }

    private var offline: some View {
        Section {
            Label(store.online ? "Online" : "Offline", systemImage: store.online ? "wifi" : "airplane")
                .foregroundStyle(Color.pine)
            LabeledContent("Cached cards", value: "\(store.cards.count)")
            LabeledContent("Queued changes", value: "\(store.pendingCount)")
            LabeledContent("Last sync") { LastSyncLabel(timestamp: store.snapshot.lastSyncedAt) }
            if let error = store.syncError { Text(error).font(.footnote).foregroundStyle(Color.ember) }
            Button { Task { await store.sync() } } label: {
                if store.syncing { HStack { ProgressView(); Text("Syncing…") } }
                else { Label("Download & Sync All Cards", systemImage: "icloud.and.arrow.down") }
            }.disabled(!store.online || store.syncing)
        } header: { Text("Offline & Airplane Mode") } footer: {
            Text("Sync before a flight. You can study, add, and edit cards offline. Changes sync when you reconnect.")
        }
    }

    private var apiKeys: some View {
        Section {
            HStack {
                Text(store.api.mcpURL).font(.footnote.monospaced()).textSelection(.enabled)
                Spacer()
                CopyButton(value: store.api.mcpURL, label: "Copy MCP URL")
            }
            CopyButton(value: store.api.mcpConfig(), label: "Copy Claude/MCP JSON Config", showLabel: true)
            Button("Mint Key", systemImage: "key.fill") { minting = true }.disabled(!store.online)
            ForEach(keys) { key in
                VStack(alignment: .leading, spacing: 5) {
                    Text(key.name).fontWeight(.medium)
                    HStack {
                        Text(key.lookup + "…").monospaced()
                        Spacer()
                        if let used = Wire.date(key.lastUsedAt) {
                            Text("Used \(used.formatted(date: .abbreviated, time: .omitted))")
                        } else { Text("Never used") }
                    }.font(.caption).foregroundStyle(.secondary)
                }.swipeActions(allowsFullSwipe: false) {
                    Button("Revoke", systemImage: "trash", role: .destructive) { revoking = key }
                        .disabled(!store.online)
                }
            }
            if let keyError {
                Text(keyError).font(.footnote).foregroundStyle(Color.ember)
                Button("Try Again") { Task { await loadKeys() } }
            }
        } header: { Text("MCP & API Keys") } footer: {
            Text("The copied config includes a key placeholder. Mint a key to copy a complete config. Swipe left on a key to revoke it.")
        }
    }

    private func loadKeys() async {
        guard store.online else { return }
        do {
            keys = try await store.api.listKeys()
            keyError = nil
        } catch { if !Task.isCancelled { keyError = error.localizedDescription } }
    }
}

private struct MintKeySheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let onMint: (ApiKeyInfo) -> Void
    @State private var name = "Claude / MCP Agent"
    @State private var result: MintedKey?
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    Section {
                        Text(result.apiKey).textSelection(.enabled).font(.callout.monospaced()).privacySensitive()
                        CopyButton(value: result.apiKey, label: "Copy API Key", showLabel: true)
                        CopyButton(value: store.api.mcpConfig(token: result.apiKey),
                                   label: "Copy Claude/MCP JSON Config", showLabel: true)
                    } header: { Text(result.key.name) } footer: {
                        Text("Save this key now. You won’t be able to see it again after closing this sheet.")
                    }
                } else {
                    Section("Key name") {
                        TextField("Name", text: $name)
                        Button(working ? "Minting…" : "Mint Key") {
                            working = true
                            Task {
                                defer { working = false }
                                do {
                                    let minted = try await store.api.mintKey(name: name.trimmed)
                                    result = minted
                                    onMint(minted.key)
                                } catch { problem = error.localizedDescription }
                            }
                        }.disabled(name.trimmed.isEmpty || working || !store.online)
                        if let problem { Text(problem).font(.footnote).foregroundStyle(Color.ember) }
                    }
                }
            }
            .navigationTitle(result == nil ? "Mint API Key" : "Your API Key").navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(working || result != nil)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(result == nil ? "Cancel" : "Done") { dismiss() }.disabled(working)
                }
            }
        }.presentationDetents([.medium, .large])
    }
}

struct ActivityGrid: View {
    let activity: [DailyActivity]
    let now: Date

    static func days(_ activity: [DailyActivity], now: Date) -> [DailyActivity] {
        let counts = Dictionary(activity.map { ($0.date, $0.count) }, uniquingKeysWith: max)
        return (0..<42).reversed().map { offset in
            let date = String(Wire.timestamp(now.addingTimeInterval(Double(-offset) * 86_400)).prefix(10))
            return DailyActivity(date: date, count: counts[date] ?? 0)
        }
    }

    var body: some View {
        let days = Self.days(activity, now: now)
        let peak = max(days.map(\.count).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(days.map(\.count).reduce(0, +))").font(.system(.title, design: .rounded, weight: .bold))
                Text("reviews in 42 days").font(.subheadline).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 14), spacing: 5) {
                ForEach(days) { day in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(day.count == 0 ? Color.rule.opacity(0.7) :
                                Color.accentColor.opacity(0.25 + 0.75 * sqrt(Double(day.count) / Double(peak))))
                        .aspectRatio(1, contentMode: .fit)
                        .accessibilityLabel("\(day.date), \(day.count) reviews")
                }
            }
            HStack {
                Text("6 weeks ago")
                Spacer()
                Text("Today")
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 7)
    }
}
