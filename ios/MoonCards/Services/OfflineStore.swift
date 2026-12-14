import Foundation
import Network

struct OfflineSnapshot: Codable {
    var server = APIClient.defaultURL
    var authenticated = false
    var usesBearer = false
    var user: UserProfile?
    var cards: [CardRecord] = []
    var reviews: [PendingReview] = []
    var mutations: [PendingMutation] = []
    var activity: [DailyActivity] = []
    var lastSyncedAt: String?
    var pendingStyle: CardStyle?
    var practice = PracticeConfig()

    var batch: SyncRequest { SyncRequest(reviews: reviews, mutations: mutations) }
    var pendingCount: Int { reviews.count + mutations.count + (pendingStyle == nil ? 0 : 1) }

    mutating func apply(_ mutation: PendingMutation) {
        cards = MoonCore.syncApplyMutation(cards, mutation: mutation)
    }

    mutating func apply(_ review: PendingReview) {
        guard let index = cards.firstIndex(where: { $0.uuid == review.cardUuid }),
              let time = Wire.date(review.reviewedAt) else { return }
        cards[index] = MoonCore.fsrsRate(cards[index], review.rating, at: time)
        recordActivity(for: review.reviewedAt)
    }

    private mutating func recordActivity(for reviewedAt: String) {
        let date = String(reviewedAt.prefix(10))
        if let index = activity.firstIndex(where: { $0.date == date }) {
            activity[index].count += 1
        } else {
            activity.append(DailyActivity(date: date, count: 1))
        }
    }

    // An acknowledged snapshot covers only the captured batch. Replay any newer local changes.
    mutating func reconcile(_ response: SyncResponse, sent: SyncRequest) {
        let localContexts = Dictionary(cards.compactMap { card in
            card.context.map { (card.uuid, $0) }
        }, uniquingKeysWith: { _, last in last })
        let merged = MoonCore.syncReconcile(
            serverCards: response.cards,
            sentMutationIds: sent.mutations.map(\.id),
            sentReviewIds: sent.reviews.map(\.clientReviewId),
            allPendingMutations: mutations,
            allPendingReviews: reviews,
            fallbackNow: .now
        )
        cards = merged.cards
        mutations = merged.remainingMutations
        reviews = merged.remainingReviews
        for index in cards.indices where response.missingContext.contains(cards[index].uuid) {
            cards[index].context = localContexts[cards[index].uuid]
        }
        activity = response.activity
        for review in reviews { recordActivity(for: review.reviewedAt) }
        lastSyncedAt = response.serverTime
        user = response.user
        if let pendingStyle { user?.cardStyle = pendingStyle }
    }
}

struct OfflineStore {
    let file: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "MoonCards", directoryHint: .isDirectory)) {
        file = directory.appending(path: "store.json")
    }

    func load() throws -> OfflineSnapshot {
        guard FileManager.default.fileExists(atPath: file.path) else { return OfflineSnapshot() }
        return try Wire.decoder.decode(OfflineSnapshot.self, from: Data(contentsOf: file))
    }

    func save(_ snapshot: OfflineSnapshot) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Wire.encoder.encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

final class Connectivity {
    private let monitor = NWPathMonitor()

    init(onChange: @escaping @MainActor @Sendable (Bool) -> Void) {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in onChange(online) }
        }
        monitor.start(queue: DispatchQueue(label: "com.jmorrell.mooncards.network"))
    }

    deinit { monitor.cancel() }
}
