import Foundation
import CMoonCardsCore

enum MoonCoreError: LocalizedError {
    case invalidJSON
    case bridge(String)

    var errorDescription: String? {
        switch self {
        case .invalidJSON: "The Moon Cards core returned invalid JSON."
        case .bridge(let message): message
        }
    }
}

/// Thin Swift wrapper around the compiled MoonBit C static library.
/// All domain logic (FSRS, choice generation, practice queue, search, tags,
/// sync replay/reconciliation, URL validation, MCP config, clipboard formatting)
/// executes inside `libmooncards_core.a` via `mooncards_call`.
enum MoonCore {
    private static let lock = NSLock()

    private struct ReconcileResult: Decodable {
        let cards: [CardRecord]
        let remainingMutations: [PendingMutation]
        let remainingReviews: [PendingReview]
    }

    private static func encode<T: Encodable>(_ value: T) throws -> Any {
        let data = try Wire.encoder.encode(value)
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private static func nowMs(_ date: Date) -> String {
        String(Int64((date.timeIntervalSince1970 * 1000).rounded()))
    }

    private static func callRaw(_ payload: [String: Any]) throws -> Any {
        let requestData = try JSONSerialization.data(withJSONObject: payload, options: [])
        lock.lock()
        defer { lock.unlock() }
        let responseData: Data = try requestData.withUnsafeBytes { raw in
            let base = raw.bindMemory(to: CChar.self).baseAddress
            var outLength = 0
            guard let pointer = mooncards_call(base, requestData.count, &outLength) else {
                throw MoonCoreError.bridge("Moon Cards core returned no response.")
            }
            defer { mooncards_free(pointer) }
            return Data(bytes: pointer, count: outLength)
        }
        let parsed = try JSONSerialization.jsonObject(with: responseData, options: [])
        guard let object = parsed as? [String: Any] else {
            throw MoonCoreError.invalidJSON
        }
        guard (object["ok"] as? Bool) == true else {
            throw MoonCoreError.bridge(object["error"] as? String ?? "Moon Cards core error.")
        }
        return object["data"] as Any
    }

    private static func decode<T: Decodable>(_ raw: Any, as type: T.Type) throws -> T {
        guard !(raw is NSNull) else { throw MoonCoreError.invalidJSON }
        let data = try JSONSerialization.data(withJSONObject: raw, options: [.fragmentsAllowed])
        return try Wire.decoder.decode(T.self, from: data)
    }

    private static func call<T: Decodable>(_ payload: [String: Any]) throws -> T {
        try decode(try callRaw(payload), as: T.self)
    }

    private static func callOptional<T: Decodable>(_ payload: [String: Any]) throws -> T? {
        let raw = try callRaw(payload)
        if raw is NSNull { return nil }
        return try decode(raw, as: T.self)
    }

    private static func run<T: Decodable>(_ payload: [String: Any]) -> T {
        do {
            return try call(payload)
        } catch {
            fatalError("MoonCore \(payload["op"] ?? "op") failed: \(error.localizedDescription)")
        }
    }

    private static func runOptional<T: Decodable>(_ payload: [String: Any]) -> T? {
        do {
            return try callOptional(payload)
        } catch {
            return nil
        }
    }

    static func normalizeTags(_ tags: [String]) -> [String] {
        run(["op": "normalize_tags", "tags": tags])
    }

    static func cardBucket(_ card: CardRecord, at now: Date = .now) -> Bucket {
        run(["op": "card_bucket", "card": try! encode(card), "now_ms": nowMs(now)])
    }

    static func fsrsOutcomes(for card: CardRecord, at now: Date = .now) -> [CardRecord] {
        run(["op": "fsrs_outcomes", "card": try! encode(card), "now_ms": nowMs(now)])
    }

    static func fsrsRate(_ card: CardRecord, _ rating: Rating, at now: Date = .now) -> CardRecord {
        run([
            "op": "fsrs_rate",
            "card": try! encode(card),
            "rating": rating.rawValue,
            "now_ms": nowMs(now),
        ])
    }

    static func fsrsPreviewIntervals(_ card: CardRecord, at now: Date = .now) -> [Rating: String] {
        let raw: [String: String] = run([
            "op": "fsrs_preview_intervals",
            "card": try! encode(card),
            "now_ms": nowMs(now),
        ])
        var result: [Rating: String] = [:]
        for (key, value) in raw {
            if let rating = Rating(rawValue: key) { result[rating] = value }
        }
        return result
    }

    static func fsrsFormatDays(_ days: Int) -> String {
        run(["op": "fsrs_format_days", "days": days])
    }

    static func choiceIsShort(_ text: String) -> Bool {
        run(["op": "choice_is_short", "text": text])
    }

    static func choiceBuildOptions(
        for card: CardRecord,
        pool: [CardRecord],
        reversed: Bool,
        seed: Int64 = Int64.random(in: 1...Int64.max)
    ) -> [ChoiceOption]? {
        runOptional([
            "op": "choice_build_options",
            "card": try! encode(card),
            "pool": try! encode(pool),
            "reversed": reversed,
            "seed": String(seed),
        ])
    }

    static func practiceReadyCount(
        cards: [CardRecord],
        config: PracticeConfig,
        at now: Date = .now
    ) -> Int {
        run([
            "op": "practice_ready_count",
            "cards": try! encode(cards),
            "config": try! encode(config),
            "now_ms": nowMs(now),
        ])
    }

    static func practiceSelect(
        cards: [CardRecord],
        config: PracticeConfig,
        at now: Date = .now,
        ahead: Bool = false,
        seed: Int64 = Int64.random(in: 1...Int64.max)
    ) -> [CardRecord] {
        run([
            "op": "practice_select",
            "cards": try! encode(cards),
            "config": try! encode(config),
            "now_ms": nowMs(now),
            "ahead": ahead,
            "seed": String(seed),
        ])
    }

    static func practiceBuildSession(
        cards: [CardRecord],
        config: PracticeConfig,
        at now: Date = .now,
        ahead: Bool = false,
        seed: Int64 = Int64.random(in: 1...Int64.max)
    ) -> StudySession {
        run([
            "op": "practice_build_session",
            "cards": try! encode(cards),
            "config": try! encode(config),
            "now_ms": nowMs(now),
            "ahead": ahead,
            "seed": String(seed),
        ])
    }

    static func practiceAdvanceSession(_ session: StudySession, rating: Rating) -> StudySession {
        let returned: StudySession = run([
            "op": "practice_advance_session",
            "session": try! encode(session),
            "rating": rating.rawValue,
        ])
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

    static func searchFilterCards(_ cards: [CardRecord], query: String, at now: Date = .now) -> [CardRecord] {
        run([
            "op": "search_filter_cards",
            "cards": try! encode(cards),
            "query": query,
            "now_ms": nowMs(now),
        ])
    }

    static func computeTagSummaries(
        _ cards: [CardRecord],
        at now: Date = .now,
        sortByReady: Bool = true
    ) -> [TagSummary] {
        run([
            "op": "compute_tag_summaries",
            "cards": try! encode(cards),
            "now_ms": nowMs(now),
            "sort_by_ready": sortByReady,
        ])
    }

    static func syncApplyMutation(_ cards: [CardRecord], mutation: PendingMutation) -> [CardRecord] {
        run([
            "op": "sync_apply_mutation",
            "cards": try! encode(cards),
            "mutation": try! encode(mutation),
        ])
    }

    static func syncReplayPending(
        _ cards: [CardRecord],
        mutations: [PendingMutation],
        reviews: [PendingReview],
        fallbackNow: Date = .now
    ) -> [CardRecord] {
        run([
            "op": "sync_replay_pending",
            "cards": try! encode(cards),
            "mutations": try! encode(mutations),
            "reviews": try! encode(reviews),
            "fallback_now_ms": nowMs(fallbackNow),
        ])
    }

    static func syncReconcile(
        serverCards: [CardRecord],
        sentMutationIds: [String],
        sentReviewIds: [String],
        allPendingMutations: [PendingMutation],
        allPendingReviews: [PendingReview],
        fallbackNow: Date = .now
    ) -> (cards: [CardRecord], remainingMutations: [PendingMutation], remainingReviews: [PendingReview]) {
        let result: ReconcileResult = run([
            "op": "sync_reconcile",
            "server_cards": try! encode(serverCards),
            "sent_mutation_ids": sentMutationIds,
            "sent_review_ids": sentReviewIds,
            "all_pending_mutations": try! encode(allPendingMutations),
            "all_pending_reviews": try! encode(allPendingReviews),
            "fallback_now_ms": nowMs(fallbackNow),
        ])
        return (result.cards, result.remainingMutations, result.remainingReviews)
    }

    static func validateServerURL(_ input: String) -> String? {
        runOptional(["op": "validate_server_url", "input": input])
    }

    static func buildMcpConfig(baseURL: String, token: String) -> String {
        run(["op": "build_mcp_config", "base_url": baseURL, "token": token])
    }

    static func formatClipboardCard(_ card: CardRecord) -> String {
        run(["op": "format_clipboard_card", "card": try! encode(card)])
    }
}
