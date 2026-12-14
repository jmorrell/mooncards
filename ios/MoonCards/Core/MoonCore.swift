import Foundation
import OSLog
import CMoonCardsCore

enum MoonCoreError: LocalizedError, Equatable {
    case invalidJSON
    case encodingFailed(String)
    case decodingFailed(String)
    case emptyResponse
    case bridge(String)

    var errorDescription: String? {
        switch self {
        case .invalidJSON:
            "The Moon Cards core returned invalid JSON."
        case .encodingFailed(let detail):
            "Failed to encode Moon Cards core request: \(detail)"
        case .decodingFailed(let detail):
            "Failed to decode Moon Cards core response: \(detail)"
        case .emptyResponse:
            "The Moon Cards core returned no response."
        case .bridge(let message):
            message
        }
    }
}

/// Thin Swift wrapper around the compiled MoonBit C static library.
/// All domain logic (FSRS, choice generation, practice queue, search, tags,
/// sync replay/reconciliation, URL validation, MCP config, clipboard formatting)
/// executes inside `libmooncards_core.a` via `mooncards_call`.
enum MoonCore {
    private static let lock = NSLock()
    private static let logger = Logger(subsystem: "com.jmorrell.mooncards", category: "MoonCore")

    private struct ResponseEnvelope<T: Decodable>: Decodable {
        let ok: Bool
        let data: T?
        let error: String?
    }

    private struct ReconcileResult: Decodable {
        let cards: [CardRecord]
        let remainingMutations: [PendingMutation]
        let remainingReviews: [PendingReview]
    }

    private struct NormalizeTagsRequest: Encodable {
        let op: String
        let tags: [String]
    }

    private struct CardOpRequest: Encodable {
        let op: String
        let card: CardRecord
        let nowMs: String
    }

    private struct FsrsRateRequest: Encodable {
        let op: String
        let card: CardRecord
        let rating: String
        let nowMs: String
    }

    private struct FsrsFormatDaysRequest: Encodable {
        let op: String
        let days: Int
    }

    private struct ChoiceIsShortRequest: Encodable {
        let op: String
        let text: String
    }

    private struct ChoiceOptionsRequest: Encodable {
        let op: String
        let card: CardRecord
        let pool: [CardRecord]
        let reversed: Bool
        let seed: String
    }

    private struct PracticeReadyRequest: Encodable {
        let op: String
        let cards: [CardRecord]
        let config: PracticeConfig
        let nowMs: String
    }

    private struct PracticeSessionRequest: Encodable {
        let op: String
        let cards: [CardRecord]
        let config: PracticeConfig
        let nowMs: String
        let ahead: Bool
        let seed: String
    }

    private struct PracticeAdvanceRequest: Encodable {
        let op: String
        let session: StudySession
        let rating: String
    }

    private struct SearchFilterRequest: Encodable {
        let op: String
        let cards: [CardRecord]
        let query: String
        let nowMs: String
    }

    private struct TagSummariesRequest: Encodable {
        let op: String
        let cards: [CardRecord]
        let nowMs: String
        let sortByReady: Bool
    }

    private struct SyncApplyMutationRequest: Encodable {
        let op: String
        let cards: [CardRecord]
        let mutation: PendingMutation
    }

    private struct SyncReplayPendingRequest: Encodable {
        let op: String
        let cards: [CardRecord]
        let mutations: [PendingMutation]
        let reviews: [PendingReview]
        let fallbackNowMs: String
    }

    private struct SyncReconcileRequest: Encodable {
        let op: String
        let serverCards: [CardRecord]
        let sentMutationIds: [String]
        let sentReviewIds: [String]
        let allPendingMutations: [PendingMutation]
        let allPendingReviews: [PendingReview]
        let fallbackNowMs: String
    }

    private struct ValidateServerURLRequest: Encodable {
        let op: String
        let input: String
    }

    private struct BuildMcpConfigRequest: Encodable {
        let op: String
        let baseUrl: String
        let token: String
    }

    private struct FormatClipboardCardRequest: Encodable {
        let op: String
        let card: CardRecord
    }

    private static func nowMs(_ date: Date) -> String {
        String(Int64((date.timeIntervalSince1970 * 1000).rounded()))
    }

    private static func logFailure(_ operation: String, _ error: Error) {
        let message = String(describing: error)
        logger.error("MoonCore \(operation, privacy: .public) failed: \(message, privacy: .public)")
    }

    // MARK: - Low-level bridge

    static func dispatchRaw(_ requestData: Data) throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        return try requestData.withUnsafeBytes { raw in
            let base = raw.bindMemory(to: CChar.self).baseAddress
            var outLength = 0
            guard let pointer = mooncards_call(base, requestData.count, &outLength) else {
                throw MoonCoreError.emptyResponse
            }
            defer { mooncards_free(pointer) }
            return Data(bytes: pointer, count: outLength)
        }
    }

    private static func decodeEnvelope<T: Decodable>(
        _ responseData: Data,
        as type: T.Type
    ) throws -> ResponseEnvelope<T> {
        let envelope: ResponseEnvelope<T>
        do {
            envelope = try Wire.decoder.decode(ResponseEnvelope<T>.self, from: responseData)
        } catch {
            throw MoonCoreError.decodingFailed(String(describing: error))
        }
        guard envelope.ok else {
            throw MoonCoreError.bridge(envelope.error ?? "Moon Cards core error.")
        }
        return envelope
    }

    static func decodeResponse<T: Decodable>(_ responseData: Data, as type: T.Type = T.self) throws -> T {
        let envelope = try decodeEnvelope(responseData, as: type)
        guard let data = envelope.data else {
            throw MoonCoreError.emptyResponse
        }
        return data
    }

    static func decodeOptionalResponse<T: Decodable>(_ responseData: Data, as type: T.Type = T.self) throws -> T? {
        let envelope = try decodeEnvelope(responseData, as: type)
        return envelope.data
    }

    private static func encodeRequest<Req: Encodable>(_ request: Req) throws -> Data {
        do {
            return try Wire.encoder.encode(request)
        } catch {
            throw MoonCoreError.encodingFailed(String(describing: error))
        }
    }

    static func call<Req: Encodable, Res: Decodable>(_ request: Req, as type: Res.Type = Res.self) throws -> Res {
        let requestData = try encodeRequest(request)
        let responseData = try dispatchRaw(requestData)
        return try decodeResponse(responseData, as: Res.self)
    }

    static func callOptional<Req: Encodable, Res: Decodable>(_ request: Req, as type: Res.Type = Res.self) throws -> Res? {
        let requestData = try encodeRequest(request)
        let responseData = try dispatchRaw(requestData)
        return try decodeOptionalResponse(responseData, as: Res.self)
    }

    private static func perform<T>(
        _ operation: String,
        fallback: @autoclosure () -> T,
        _ body: () throws -> T
    ) -> T {
        do {
            return try body()
        } catch {
            logFailure(operation, error)
            return fallback()
        }
    }

    private static func performOptional<T>(_ operation: String, _ body: () throws -> T?) -> T? {
        do {
            return try body()
        } catch {
            logFailure(operation, error)
            return nil
        }
    }

    // MARK: - Domain helpers

    static func normalizeTags(_ tags: [String]) -> [String] {
        perform("normalize_tags", fallback: tags) {
            try call(NormalizeTagsRequest(op: "normalize_tags", tags: tags), as: [String].self)
        }
    }

    static func cardBucket(_ card: CardRecord, at now: Date = .now) -> Bucket {
        perform("card_bucket", fallback: .new) {
            try call(
                CardOpRequest(op: "card_bucket", card: card, nowMs: nowMs(now)),
                as: Bucket.self
            )
        }
    }

    static func fsrsOutcomes(for card: CardRecord, at now: Date = .now) -> [CardRecord] {
        perform("fsrs_outcomes", fallback: []) {
            try call(
                CardOpRequest(op: "fsrs_outcomes", card: card, nowMs: nowMs(now)),
                as: [CardRecord].self
            )
        }
    }

    static func fsrsRate(_ card: CardRecord, _ rating: Rating, at now: Date = .now) -> CardRecord {
        perform("fsrs_rate", fallback: card) {
            try call(
                FsrsRateRequest(op: "fsrs_rate", card: card, rating: rating.rawValue, nowMs: nowMs(now)),
                as: CardRecord.self
            )
        }
    }

    static func fsrsPreviewIntervals(_ card: CardRecord, at now: Date = .now) -> [Rating: String] {
        perform("fsrs_preview_intervals", fallback: [:]) {
            let raw = try call(
                CardOpRequest(op: "fsrs_preview_intervals", card: card, nowMs: nowMs(now)),
                as: [String: String].self
            )
            var result: [Rating: String] = [:]
            for (key, value) in raw {
                if let rating = Rating(rawValue: key) { result[rating] = value }
            }
            return result
        }
    }

    static func fsrsFormatDays(_ days: Int) -> String {
        perform("fsrs_format_days", fallback: "\(days)d") {
            try call(FsrsFormatDaysRequest(op: "fsrs_format_days", days: days), as: String.self)
        }
    }

    static func choiceIsShort(_ text: String) -> Bool {
        perform("choice_is_short", fallback: false) {
            try call(ChoiceIsShortRequest(op: "choice_is_short", text: text), as: Bool.self)
        }
    }

    static func choiceBuildOptions(
        for card: CardRecord,
        pool: [CardRecord],
        reversed: Bool,
        seed: Int64 = Int64.random(in: 1...Int64.max)
    ) -> [ChoiceOption]? {
        performOptional("choice_build_options") {
            try callOptional(
                ChoiceOptionsRequest(
                    op: "choice_build_options",
                    card: card,
                    pool: pool,
                    reversed: reversed,
                    seed: String(seed)
                ),
                as: [ChoiceOption].self
            )
        }
    }

    static func practiceReadyCount(
        cards: [CardRecord],
        config: PracticeConfig,
        at now: Date = .now
    ) -> Int {
        perform("practice_ready_count", fallback: 0) {
            try call(
                PracticeReadyRequest(op: "practice_ready_count", cards: cards, config: config, nowMs: nowMs(now)),
                as: Int.self
            )
        }
    }

    static func practiceSelect(
        cards: [CardRecord],
        config: PracticeConfig,
        at now: Date = .now,
        ahead: Bool = false,
        seed: Int64 = Int64.random(in: 1...Int64.max)
    ) -> [CardRecord] {
        perform("practice_select", fallback: []) {
            try call(
                PracticeSessionRequest(
                    op: "practice_select",
                    cards: cards,
                    config: config,
                    nowMs: nowMs(now),
                    ahead: ahead,
                    seed: String(seed)
                ),
                as: [CardRecord].self
            )
        }
    }

    static func practiceBuildSession(
        cards: [CardRecord],
        config: PracticeConfig,
        at now: Date = .now,
        ahead: Bool = false,
        seed: Int64 = Int64.random(in: 1...Int64.max)
    ) -> StudySession {
        perform("practice_build_session", fallback: StudySession(items: [])) {
            try call(
                PracticeSessionRequest(
                    op: "practice_build_session",
                    cards: cards,
                    config: config,
                    nowMs: nowMs(now),
                    ahead: ahead,
                    seed: String(seed)
                ),
                as: StudySession.self
            )
        }
    }

    static func practiceAdvanceSession(_ session: StudySession, rating: Rating) -> StudySession {
        perform("practice_advance_session", fallback: session) {
            let returned = try call(
                PracticeAdvanceRequest(
                    op: "practice_advance_session",
                    session: session,
                    rating: rating.rawValue
                ),
                as: StudySession.self
            )
            var updated = session
            updated.items = returned.items
            updated.tags = returned.tags
            updated.againCount = returned.againCount
            updated.hardCount = returned.hardCount
            updated.goodCount = returned.goodCount
            updated.easyCount = returned.easyCount
            updated.finished = returned.finished
            if returned.finished && !session.finished {
                updated.finishedAt = .now
            }
            return updated
        }
    }

    static func searchFilterCards(_ cards: [CardRecord], query: String, at now: Date = .now) -> [CardRecord] {
        perform("search_filter_cards", fallback: []) {
            try call(
                SearchFilterRequest(op: "search_filter_cards", cards: cards, query: query, nowMs: nowMs(now)),
                as: [CardRecord].self
            )
        }
    }

    static func computeTagSummaries(
        _ cards: [CardRecord],
        at now: Date = .now,
        sortByReady: Bool = true
    ) -> [TagSummary] {
        perform("compute_tag_summaries", fallback: []) {
            try call(
                TagSummariesRequest(
                    op: "compute_tag_summaries",
                    cards: cards,
                    nowMs: nowMs(now),
                    sortByReady: sortByReady
                ),
                as: [TagSummary].self
            )
        }
    }

    static func syncApplyMutation(_ cards: [CardRecord], mutation: PendingMutation) -> [CardRecord] {
        perform("sync_apply_mutation", fallback: cards) {
            try call(
                SyncApplyMutationRequest(op: "sync_apply_mutation", cards: cards, mutation: mutation),
                as: [CardRecord].self
            )
        }
    }

    static func syncReplayPending(
        _ cards: [CardRecord],
        mutations: [PendingMutation],
        reviews: [PendingReview],
        fallbackNow: Date = .now
    ) -> [CardRecord] {
        perform("sync_replay_pending", fallback: cards) {
            try call(
                SyncReplayPendingRequest(
                    op: "sync_replay_pending",
                    cards: cards,
                    mutations: mutations,
                    reviews: reviews,
                    fallbackNowMs: nowMs(fallbackNow)
                ),
                as: [CardRecord].self
            )
        }
    }

    static func syncReconcile(
        serverCards: [CardRecord],
        sentMutationIds: [String],
        sentReviewIds: [String],
        allPendingMutations: [PendingMutation],
        allPendingReviews: [PendingReview],
        fallbackNow: Date = .now
    ) -> (cards: [CardRecord], remainingMutations: [PendingMutation], remainingReviews: [PendingReview]) {
        perform(
            "sync_reconcile",
            fallback: (
                cards: serverCards,
                remainingMutations: allPendingMutations,
                remainingReviews: allPendingReviews
            )
        ) {
            let result = try call(
                SyncReconcileRequest(
                    op: "sync_reconcile",
                    serverCards: serverCards,
                    sentMutationIds: sentMutationIds,
                    sentReviewIds: sentReviewIds,
                    allPendingMutations: allPendingMutations,
                    allPendingReviews: allPendingReviews,
                    fallbackNowMs: nowMs(fallbackNow)
                ),
                as: ReconcileResult.self
            )
            return (result.cards, result.remainingMutations, result.remainingReviews)
        }
    }

    static func validateServerURL(_ input: String) -> String? {
        performOptional("validate_server_url") {
            try callOptional(
                ValidateServerURLRequest(op: "validate_server_url", input: input),
                as: String.self
            )
        }
    }

    static func buildMcpConfig(baseURL: String, token: String) -> String {
        perform("build_mcp_config", fallback: "") {
            try call(
                BuildMcpConfigRequest(op: "build_mcp_config", baseUrl: baseURL, token: token),
                as: String.self
            )
        }
    }

    static func formatClipboardCard(_ card: CardRecord) -> String {
        perform(
            "format_clipboard_card",
            fallback: "Front: \(card.front)\nBack: \(card.back)\nCard ID: \(card.uuid)"
        ) {
            try call(
                FormatClipboardCardRequest(op: "format_clipboard_card", card: card),
                as: String.self
            )
        }
    }
}
