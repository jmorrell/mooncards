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
    @ObservationIgnored private var refreshAgain = false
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
            let server = try APIClient.validatedURL(text)
            if server != snapshot.server, pendingCount > 0 {
                throw APIError.server(409, "Sign in to \(snapshot.server.host() ?? "your previous server") to sync queued changes before switching servers.")
            }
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
        if let owner = snapshot.user?.username, owner != user.username {
            guard pendingCount == 0 else {
                throw APIError.server(409, "Sign in as \(owner) to sync pending changes first.")
            }
            snapshot = OfflineSnapshot(server: client.baseURL)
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
        let front = draft.front.trimmed, back = draft.back.trimmed
        guard !front.isEmpty, !back.isEmpty else { return }
        let tags = normalizeTags(draft.tags)
        let context = draft.context?.trimmed ?? ""
        if creating {
            enqueue(PendingMutation(type: .create, cardUuid: draft.uuid, front: front, back: back,
                                    tags: tags, context: context.isEmpty ? nil : context, flagged: draft.flagged))
        } else if let previous = card(draft.id) {
            var patch = PendingMutation(type: .update, cardUuid: draft.uuid)
            if previous.front != front { patch.front = front }
            if previous.back != back { patch.back = back }
            if previous.tags != tags { patch.tags = tags }
            if (previous.context ?? "") != context { patch.context = context }
            if previous.flagged != draft.flagged { patch.flagged = draft.flagged }
            guard patch.front != nil || patch.back != nil || patch.tags != nil ||
                    patch.context != nil || patch.flagged != nil else { return }
            enqueue(patch)
        }
    }

    func toggleFlag(_ id: String) {
        guard let card = card(id) else { return }
        enqueue(PendingMutation(type: .update, cardUuid: id, flagged: !card.flagged))
    }

    private func enqueue(_ mutation: PendingMutation) {
        snapshot.mutations.append(mutation)
        snapshot.apply(mutation)
        changed()
    }

    func delete(_ ids: Set<String>) {
        let targets = cards.filter { ids.contains($0.uuid) }
        snapshot.mutations += targets.map { PendingMutation(type: .delete, cardUuid: $0.uuid) }
        snapshot.cards.removeAll { ids.contains($0.uuid) }
        changed()
    }

    func rate(_ id: String, grade: Rating, mode: ReviewMode) {
        guard card(id) != nil else { return }
        let review = PendingReview(cardUuid: id, rating: grade, mode: mode, reviewedAt: Wire.timestamp())
        snapshot.reviews.append(review)
        snapshot.apply(review)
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
        if let syncTask {
            refreshAgain = true
            await syncTask.value
            return
        }
        let identity = generation
        let task = Task { [self] in
            syncing = true
            defer { syncing = false; syncTask = nil }
            repeat {
                refreshAgain = false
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
            } while online && (refreshAgain || pendingCount > 0)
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
        guard online else { throw APIError.offline }
        let identity = generation
        // The worker looks up a stored card before falling back to the supplied snapshot.
        if pendingCount > 0 { await sync() }
        guard identity == generation, signedIn else { throw APIError.unauthorized }
        guard online else { throw APIError.offline }
        if let syncError, pendingCount > 0 { throw APIError.server(503, syncError) }
        let latest = self.card(card.uuid) ?? card
        let body = ChatRequest(cardUuid: latest.uuid, cardSnapshot: .init(front: latest.front, back: latest.back,
                               tags: latest.tags, context: latest.context), messages: messages)
        let response = try await api.chat(body)
        if response.mutated && identity == generation { await sync() }
        return response
    }
}
