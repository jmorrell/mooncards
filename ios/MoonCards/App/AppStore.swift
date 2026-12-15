import Foundation
import Observation

@Observable @MainActor
final class AppStore {
    private(set) var snapshot: OfflineSnapshot
    private(set) var api: APIClient
    private(set) var online = true
    private(set) var syncing = false
    private(set) var seeding = false
    private(set) var initialized: Bool?
    private(set) var checking = false
    private(set) var signingIn = false
    private(set) var signingOut = false
    private(set) var syncError: String?
    private(set) var storageError: String?
    var authError: String?
    var notice: String?
    var seedMessage: String?

    @ObservationIgnored private var connectivity: Connectivity?
    @ObservationIgnored private var scheduledSync: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var syncCoordinator = SyncCoordinatorState()
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private let disk: OfflineStore
    @ObservationIgnored private let writer = DispatchQueue(label: "com.jmorrell.mooncards.persistence", qos: .userInitiated)
    @ObservationIgnored private var started = false

    var signedIn: Bool { snapshot.authenticated && snapshot.user != nil }
    var cards: [CardRecord] { snapshot.cards }
    var pendingCount: Int { snapshot.pendingCount }
    var cardStyle: CardStyle { snapshot.user?.cardStyle ?? .sans }
    var practice: PracticeConfig {
        get { snapshot.practice }
        set { snapshot.practice = newValue; persist() }
    }

    init(disk: OfflineStore = OfflineStore(), session: URLSession = APIClient.sharedSession) {
        self.disk = disk
        var saved: OfflineSnapshot
        var loadError: String?
        do { saved = try disk.load() }
        catch {
            saved = OfflineSnapshot()
            loadError = "The local deck couldn’t be read. Reopen Moon Cards to retry. \(error.localizedDescription)"
        }
        let token = saved.usesBearer ? SignInKey.load(saved.server) : nil
        if saved.usesBearer && token == nil { saved.authenticated = false }
        snapshot = saved
        storageError = loadError
        api = APIClient(baseURL: saved.server, bearer: token, session: session)
    }

    func start() async {
        guard !started, storageError == nil else { return }
        started = true
        connectivity = Connectivity { [weak self] connected in
            guard let self else { return }
            let reconnect = !self.online && connected
            self.online = connected
            if reconnect { Task { await self.foreground() } }
        }
        await foreground()
    }

    func foreground() async {
        guard started, online, !signingOut else { return }
        if signedIn { await sync() }
        else if initialized == nil { await checkServer(snapshot.server.absoluteString) }
    }

    private func persist() {
        let value = snapshot
        writer.async { [weak self, disk] in
            do { try disk.save(value) }
            catch {
                let description = error.localizedDescription
                Task { @MainActor in self?.notice = "Couldn’t save changes on this device. \(description)" }
            }
        }
    }

    func flush() { writer.sync {} }

    func checkServer(_ text: String) async {
        guard !checking, !signingIn, !signedIn else { return }
        checking = true
        authError = nil
        initialized = nil
        defer { checking = false }
        do {
            let cleaned = try MoonCore.storeCheckServerSwitch(
                currentServer: snapshot.server.absoluteString,
                targetServerRaw: text,
                pendingCount: pendingCount
            )
            guard let server = URL(string: cleaned) else { throw APIError.invalidURL }
            let client = APIClient(baseURL: server, session: api.session)
            let status = try await client.status()
            if server != snapshot.server { snapshot = OfflineSnapshot(server: server) }
            api = client
            initialized = status.initialized
            if status.authenticated, let user = status.user {
                try accept(user, client: client)
                await sync()
            } else { persist() }
        } catch { authError = error.localizedDescription }
    }

    private func accept(_ user: UserProfile, client: APIClient) throws {
        do {
            let clearCache = try MoonCore.storeCheckAccountSwitch(
                currentUsername: snapshot.user?.username,
                incomingUsername: user.username,
                pendingCount: pendingCount
            )
            if clearCache { snapshot = OfflineSnapshot(server: client.baseURL) }
        } catch {
            throw APIError.server(409, error.localizedDescription)
        }
        if client.bearer != nil || snapshot.usesBearer {
            try SignInKey.store(client.bearer, for: client.baseURL)
        }
        if client.bearer != nil { client.clearCookie() }
        generation = UUID()
        api = client
        snapshot.usesBearer = client.bearer != nil
        snapshot.authenticated = true
        snapshot.user = user
        if let style = snapshot.pendingStyle { snapshot.user?.cardStyle = style }
        initialized = true
        authError = nil
        persist()
    }

    func signIn(username: String, password: String, key: String? = nil) async {
        guard !signingIn, !checking, let initialized else { return }
        signingIn = true
        authError = nil
        defer { signingIn = false }
        do {
            let client = APIClient(baseURL: snapshot.server, bearer: key?.trimmed, session: api.session)
            let user: UserProfile
            if key != nil {
                let status = try await client.status()
                guard status.authenticated, let profile = status.user else {
                    throw APIError.server(401, "This API key wasn’t accepted.")
                }
                user = profile
            } else {
                user = try await client.authenticate(username: username, password: password, setup: !initialized)
            }
            try accept(user, client: client)
            await sync()
        } catch { authError = error.localizedDescription }
    }

    func signOut() async {
        guard !signingOut else { return }
        signingOut = true
        defer { signingOut = false }
        scheduledSync?.cancel()
        generation = UUID()
        syncTask?.cancel()
        await syncTask?.value
        if online && !snapshot.usesBearer { try? await api.logout() }
        api.clearCookie()
        if snapshot.usesBearer { try? SignInKey.store(nil, for: snapshot.server) }
        api = APIClient(baseURL: snapshot.server, session: api.session)
        if pendingCount == 0 { snapshot = OfflineSnapshot(server: api.baseURL) }
        snapshot.authenticated = false
        snapshot.usesBearer = false
        initialized = true
        authError = nil
        syncError = nil
        seedMessage = nil
        persist()
        flush()
    }

    func card(_ id: String) -> CardRecord? { cards.first { $0.id == id } }

    func save(_ draft: CardRecord, creating: Bool) {
        let cardDraft = CardDraft(
            uuid: draft.uuid,
            front: draft.front,
            back: draft.back,
            tags: draft.tags,
            context: draft.context,
            flagged: draft.flagged
        )
        let mutationId = Wire.id()
        let nowIso = Wire.timestamp()
        if creating {
            do {
                let result = try MoonCore.storeBuildCreateCard(
                    draft: cardDraft,
                    mutationId: mutationId,
                    nowIso: nowIso
                )
                snapshot.mutations.append(result.mutation)
                if let index = snapshot.cards.firstIndex(where: { $0.uuid == result.card.uuid }) {
                    snapshot.cards[index] = result.card
                } else {
                    snapshot.cards.append(result.card)
                }
                changed()
            } catch { return }
        } else if let previous = card(draft.id) {
            do {
                guard let result = try MoonCore.storeBuildUpdateCard(
                    previous: previous,
                    draft: cardDraft,
                    mutationId: mutationId,
                    nowIso: nowIso
                ) else { return }
                snapshot.mutations.append(result.mutation)
                if let index = snapshot.cards.firstIndex(where: { $0.uuid == result.card.uuid }) {
                    snapshot.cards[index] = result.card
                }
                changed()
            } catch { return }
        }
    }

    func toggleFlag(_ id: String) {
        guard let existing = card(id) else { return }
        let draft = CardDraft(
            uuid: existing.uuid,
            front: existing.front,
            back: existing.back,
            tags: existing.tags,
            context: existing.context,
            flagged: !existing.flagged
        )
        do {
            guard let result = try MoonCore.storeBuildUpdateCard(
                previous: existing,
                draft: draft,
                mutationId: Wire.id(),
                nowIso: Wire.timestamp()
            ) else { return }
            snapshot.mutations.append(result.mutation)
            if let index = snapshot.cards.firstIndex(where: { $0.uuid == result.card.uuid }) {
                snapshot.cards[index] = result.card
            }
            changed()
        } catch { return }
    }

    func delete(_ ids: Set<String>) {
        let uuids = snapshot.cards.filter { ids.contains($0.uuid) }.map(\.uuid)
        guard !uuids.isEmpty else { return }
        let result = MoonCore.storeBuildDeleteCards(
            cards: snapshot.cards,
            uuids: uuids,
            mutationIds: uuids.map { _ in Wire.id() },
            nowIso: Wire.timestamp()
        )
        snapshot.cards = result.cards
        snapshot.mutations += result.mutations
        changed()
    }

    func rate(_ id: String, grade: Rating, mode: ReviewMode) {
        guard let existing = card(id) else { return }
        let result = MoonCore.storeBuildRateCard(
            card: existing,
            rating: grade,
            mode: mode,
            reviewId: Wire.id()
        )
        snapshot.reviews.append(result.review)
        snapshot.apply(result.review)
        changed()
    }

    func setStyle(_ style: CardStyle) {
        snapshot.user?.cardStyle = style
        snapshot.pendingStyle = style
        changed()
    }

    private func changed() {
        persist()
        scheduledSync?.cancel()
        guard online else { return }
        scheduledSync = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            guard let self, self.pendingCount > 0 else { return }
            await self.sync()
        }
    }

    /// Serialize full snapshots, including refreshes requested while a chat mutation is in flight.
    func sync() async {
        guard signedIn, online, !signingOut else { return }
        let decision = MoonCore.storeSyncRequest(state: syncCoordinator, fresh: false)
        syncCoordinator = decision.state
        switch decision {
        case .waitInFlight:
            if let syncTask {
                await syncTask.value
            } else {
                syncCoordinator = SyncCoordinatorState()
            }
            return
        case .startNow:
            break
        }
        if let syncTask {
            await syncTask.value
            return
        }
        let identity = generation
        let task = Task { [self] in
            syncing = true
            defer {
                syncing = false
                syncTask = nil
                syncCoordinator = SyncCoordinatorState()
            }
            while true {
                let batch = snapshot.batch
                do {
                    if let style = snapshot.pendingStyle {
                        _ = try await api.updateStyle(style)
                        guard generation == identity else { return }
                        if snapshot.pendingStyle == style { snapshot.pendingStyle = nil }
                    }
                    let response = try await api.sync(batch)
                    guard generation == identity else { return }
                    guard response.user.username == snapshot.user?.username else { throw APIError.unauthorized }
                    snapshot.reconcile(response, sent: batch)
                    syncError = nil
                    persist()
                } catch {
                    guard generation == identity else { return }
                    if case APIError.unauthorized = error {
                        snapshot.authenticated = false
                        initialized = true
                        authError = error.localizedDescription
                        api.clearCookie()
                        persist()
                    } else { syncError = error.localizedDescription }
                    return
                }
                let finish = MoonCore.storeSyncFinish(
                    state: syncCoordinator,
                    online: online,
                    pendingCount: pendingCount
                )
                syncCoordinator = finish.state
                switch finish {
                case .done:
                    return
                case .runAgain:
                    continue
                }
            }
        }
        syncTask = task
        await task.value
    }

    func loadStarter() async {
        guard online, !seeding else { return }
        let identity = generation
        seeding = true
        defer { seeding = false }
        do {
            let result = try await api.seedStarterDeck()
            guard identity == generation else { return }
            await sync()
            seedMessage = "\(result.createdCount) added · \(result.skippedCount) already in your deck"
        } catch { notice = error.localizedDescription }
    }

    func ask(about card: CardRecord, messages: [ChatMessage]) async throws -> ChatResponse {
        let identity = generation
        // The worker looks up a stored card before falling back to the supplied snapshot.
        if pendingCount > 0 { await sync() }
        guard identity == generation else { throw APIError.unauthorized }
        let precondition = MoonCore.storeCheckChatPrecondition(
            online: online,
            signedIn: signedIn,
            pendingCount: pendingCount,
            lastSyncError: syncError
        )
        switch precondition {
        case .proceed:
            break
        case .needsSync:
            throw APIError.server(503, "Sync your pending changes before asking about this card.")
        case .blockedOffline:
            throw APIError.offline
        case .blockedError(let message):
            if !signedIn { throw APIError.unauthorized }
            throw APIError.server(503, message)
        }
        let latest = self.card(card.uuid) ?? card
        let body = ChatRequest(cardUuid: latest.uuid, cardSnapshot: .init(front: latest.front, back: latest.back,
                               tags: latest.tags, context: latest.context), messages: messages)
        let response = try await api.chat(body)
        if response.mutated && identity == generation { await sync() }
        return response
    }
}
