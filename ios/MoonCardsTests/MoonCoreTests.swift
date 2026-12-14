import XCTest
@testable import MoonCards

final class MoonCoreTests: XCTestCase {
    let start = Wire.date("2026-08-01T23:58:00.000Z")!
    let blank = CardRecord(front: "Ahorita", back: "Right now", tags: ["slang"])

    func testLongTermParityWithTSFSRS471() throws {
        // Generated with scheduler.repeat and scheduler.next using the worker's parameters.
        let steps: [(Int, Rating, [Int], Double, Double)] = [
            (0, .good, [1, 2, 3, 16], 3.173, 5.28243442),
            (3, .again, [1, 5, 11, 26], 1.05556109, 6.79693258),
            (3, .hard, [1, 2, 3, 4], 1.05556109, 7.29785961),
            (6, .easy, [1, 2, 6, 15], 15.12159898, 6.8426718),
            (26, .good, [3, 22, 44, 103], 44.45302796, 6.82602822)
        ]
        var card = blank
        for (i, step) in steps.enumerated() {
            let (offset, rating, expected, stability, difficulty) = step
            let now = start.addingTimeInterval(Double(offset) * 86_400)
            let results = MoonCore.fsrsOutcomes(for: card, at: now)
            XCTAssertEqual(results.map(\.scheduledDays), expected)
            card = MoonCore.fsrsRate(card, rating, at: now)
            XCTAssertEqual(card.stability, stability, accuracy: 1e-8)
            XCTAssertEqual(card.difficulty, difficulty, accuracy: 1e-8)
            XCTAssertEqual(card.timesReviewed, i + 1)
            XCTAssertEqual(card.reps, i + 1)
            XCTAssertEqual(card.fsrsState, 2)
            XCTAssertEqual(card.learningSteps, 0)
            XCTAssertEqual(card.lapses, i > 0 ? 1 : 0)
            XCTAssertEqual(card.lastRating, rating)
            XCTAssertEqual(card.bucket(at: now), .scheduled)
            XCTAssertEqual(try XCTUnwrap(Wire.date(card.nextDue)).timeIntervalSince(now), Double(card.scheduledDays) * 86_400)
        }
        XCTAssertEqual(card.nextDue, "2026-10-10T23:58:00.000Z")
    }

    func testUTCBoundaryAndPreviews() {
        XCTAssertEqual(MoonCore.fsrsPreviewIntervals(blank, at: start), [.again: "1d", .hard: "2d", .good: "3d", .easy: "16d"])
        let first = MoonCore.fsrsRate(blank, .again, at: start)
        XCTAssertEqual(first.lapses, 0)
        let second = MoonCore.fsrsRate(first, .again, at: start.addingTimeInterval(180))
        XCTAssertEqual(second.elapsedDays, 1)
        XCTAssertEqual(second.lapses, 1)
        XCTAssertEqual(MoonCore.fsrsFormatDays(45), "2mo")
        XCTAssertEqual(MoonCore.fsrsFormatDays(365), "1y")
        XCTAssertEqual(MoonCore.fsrsFormatDays(548), "1.5y")
    }

    func testTagNormalizationAndBuckets() {
        XCTAssertEqual(normalizeTags(["##Food", " #SLANG ", "food", "#", ""]), ["food", "slang"])
        var card = blank
        XCTAssertEqual(card.bucket(), .new)
        card.nextDue = "not a date"
        XCTAssertEqual(card.bucket(), .new)
        card.nextDue = "2026-08-01T23:58:00Z"
        XCTAssertEqual(card.bucket(at: start), .due)
        XCTAssertEqual(card.bucket(at: start.addingTimeInterval(-1)), .scheduled)
    }

    func testChoiceEligibilityAndNormalization() throws {
        XCTAssertFalse(MoonCore.choiceIsShort("  "))
        XCTAssertFalse(MoonCore.choiceIsShort("first\nsecond"))
        XCTAssertFalse(MoonCore.choiceIsShort(String(repeating: "😀", count: 41)))
        XCTAssertTrue(MoonCore.choiceIsShort("![image](https://example.com/" + String(repeating: "x", count: 100) + ")"))
        var pool = [" RIGHT   now", "Today", "Today  ", "Later", "Too\nlong"].map { CardRecord(front: $0, back: $0) }
        XCTAssertNil(MoonCore.choiceBuildOptions(for: blank, pool: pool, reversed: false, seed: 42))
        pool.append(CardRecord(front: "Mañana", back: "Tomorrow"))
        let choices = try XCTUnwrap(MoonCore.choiceBuildOptions(for: blank, pool: pool, reversed: false, seed: 42))
        XCTAssertEqual(Set(choices.map(\.content)), ["Today", "Later", "Tomorrow", "Right now"])
        XCTAssertEqual(choices.filter(\.correct).map(\.content), ["Right now"])
        XCTAssertEqual(choices.filter(\.correct).first?.rating, .hard)
        XCTAssertTrue(choices.filter { !$0.correct }.allSatisfy { $0.rating == .again })
        let reverse = try XCTUnwrap(MoonCore.choiceBuildOptions(for: blank, pool: pool, reversed: true, seed: 42))
        XCTAssertEqual(reverse.first(where: \.correct)?.content, blank.front)
    }

    func testQueueModesShuffleOffAndAheadFallback() throws {
        var cards = (0..<8).map { i in
            CardRecord(front: "Card \(i)", back: "Answer \(i)", tags: ["shared"], createdAt: "2026-01-0\(i + 1)")
        }
        for i in 0...3 { cards[i].nextDue = "2026-01-0\(i + 1)T00:00:00Z" }
        cards[7].nextDue = "2029-01-01T00:00:00Z"
        var config = PracticeConfig(selectedTags: ["shared"], cardCount: 5, reverseCards: true, multipleChoice: true, shuffle: false)
        func select(ahead: Bool = false) -> [CardRecord] {
            MoonCore.practiceSelect(cards: cards.reversed(), config: config, at: start, ahead: ahead, seed: 1)
        }
        func session() -> StudySession {
            MoonCore.practiceBuildSession(cards: cards.reversed(), config: config, at: start, seed: 1)
        }
        XCTAssertEqual(select().map(\.id), [0, 1, 2, 4, 5].map { cards[$0].id })
        XCTAssertEqual(session().items.map(\.reversed), [false, true, false, true, false])
        XCTAssertEqual(session().items.map(\.choice), [true, true, false, false, true])
        config.queueMode = .dueFirst
        XCTAssertEqual(select().map(\.id), cards.prefix(5).map(\.id))
        config.queueMode = .newOnly
        XCTAssertEqual(MoonCore.practiceReadyCount(cards: cards, config: config, at: start), 3)
        XCTAssertEqual(select().map(\.id), cards[4...6].map(\.id))
        let stats = try XCTUnwrap(MoonCore.computeTagSummaries(cards, at: start, sortByReady: true).first)
        XCTAssertEqual(stats.ready, 7)
        XCTAssertEqual(stats.total, 8)
        cards = [cards[7]]
        XCTAssertTrue(select().isEmpty)
        XCTAssertEqual(select(ahead: true), cards)
    }

    func testAgainMovesToEndAsPlainCard() {
        var session = StudySession(items: [.init(id: "a", reversed: true, choice: true),
                                           .init(id: "b", reversed: false, choice: false)], tags: [])
        session.advance(.again)
        XCTAssertEqual(session.items.map(\.id), ["b", "a"])
        XCTAssertEqual(session.items.last?.choice, false)
        XCTAssertEqual(session.items.last?.reversed, true)
        XCTAssertEqual(session.completed, 0)
        session.advance(.good)
        session.advance(.easy)
        XCTAssertTrue(session.finished)
        XCTAssertNotNil(session.finishedAt)
        XCTAssertEqual(session.completed, 2)
        XCTAssertEqual(session.ratings[.again], 1)
    }

    func testCombinedLibraryFiltersAndActivity() {
        var due = blank
        due.tags.append("travel")
        due.flagged = true
        due.nextDue = Wire.timestamp(start)
        let other = CardRecord(front: "Ahorita", back: "Later", tags: ["slang"])
        let cards = [due, other]
        XCTAssertEqual(MoonCore.searchFilterCards(cards, query: "Right #Slang #travel IS:flagged is:due", at: start), [due])
        XCTAssertEqual(MoonCore.searchFilterCards(cards, query: "is:new ahorita", at: start), [other])
        XCTAssertEqual(MoonCore.searchFilterCards(cards, query: "#slang #other", at: start), [])
    }

    func testSyncReplayPendingDelegatesToCore() {
        let create = PendingMutation(type: .create, cardUuid: "b", front: "Dos", back: "Two", tags: ["Numbers"], context: "counting")
        let review = PendingReview(cardUuid: "b", rating: .good, mode: .flashcard, reviewedAt: "2026-08-01T23:58:00.000Z")
        let replayed = MoonCore.syncReplayPending([], mutations: [create], reviews: [review], fallbackNow: start)
        XCTAssertEqual(replayed.count, 1)
        XCTAssertEqual(replayed.first?.uuid, "b")
        XCTAssertEqual(replayed.first?.tags, ["numbers"])
        XCTAssertEqual(replayed.first?.context, "counting")
        XCTAssertEqual(replayed.first?.scheduledDays, 3)
        XCTAssertEqual(replayed.first?.nextDue, "2026-08-04T23:58:00.000Z")

        let patch = PendingMutation(type: .update, cardUuid: "b", front: "Tres", context: "")
        let cleared = MoonCore.syncApplyMutation(replayed, mutation: patch)
        XCTAssertEqual(cleared.first?.front, "Tres")
        XCTAssertNil(cleared.first?.context)
    }

    func testServerURLValidationDelegatesToCore() {
        XCTAssertEqual(MoonCore.validateServerURL("  https://mooncards.jeremymorrell.workers.dev/ "), "https://mooncards.jeremymorrell.workers.dev")
        XCTAssertEqual(MoonCore.validateServerURL("https://example.com/base///"), "https://example.com/base")
        XCTAssertEqual(MoonCore.validateServerURL("http://localhost:8787/"), "http://localhost:8787")
        XCTAssertEqual(MoonCore.validateServerURL("http://127.0.0.1:8787"), "http://127.0.0.1:8787")
        XCTAssertEqual(MoonCore.validateServerURL("http://[::1]:8787"), "http://[::1]:8787")
        XCTAssertEqual(MoonCore.validateServerURL("http://macbook.local:8787"), "http://macbook.local:8787")
        XCTAssertNil(MoonCore.validateServerURL("http://example.com"))
        XCTAssertNil(MoonCore.validateServerURL("ftp://example.com"))
        XCTAssertNil(MoonCore.validateServerURL("https://user@example.com"))
        XCTAssertNil(MoonCore.validateServerURL("https://example.com?x=1"))
        XCTAssertNil(MoonCore.validateServerURL("https://example.com#frag"))
        XCTAssertNil(MoonCore.validateServerURL("https://example.com:abc"))
        XCTAssertNil(MoonCore.validateServerURL(""))
    }

    func testMcpConfigAndClipboardDelegateToCore() {
        let config = MoonCore.buildMcpConfig(baseURL: "https://example.com", token: "secret")
        XCTAssertTrue(config.contains("\"mooncards\""))
        XCTAssertTrue(config.contains("\"url\" : \"https://example.com/mcp\""))
        XCTAssertTrue(config.contains("\"Authorization\" : \"Bearer secret\""))
        XCTAssertEqual(blank.clipboardText,
                       "Front: Ahorita\nBack: Right now\nTags: #slang\nCard ID: \(blank.uuid)")
    }

    private struct RawOpRequest: Encodable {
        let op: String
    }

    func testMalformedRequestReturnsBridgeErrorEnvelope() throws {
        let response = try MoonCore.dispatchRaw(Data("{not valid json".utf8))
        let json = try JSONSerialization.jsonObject(with: response)
        let object = try XCTUnwrap(json as? [String: Any])
        XCTAssertEqual(object["ok"] as? Bool, false)
        XCTAssertNotNil(object["error"] as? String)

        XCTAssertThrowsError(try MoonCore.decodeResponse(response, as: String.self)) { error in
            guard case MoonCoreError.bridge = error else {
                return XCTFail("Expected bridge error, got \(error)")
            }
        }
    }

    func testUnknownOpThrowsBridgeError() {
        XCTAssertThrowsError(try MoonCore.call(RawOpRequest(op: "does_not_exist"), as: String.self)) { error in
            guard case MoonCoreError.bridge(let message) = error else {
                return XCTFail("Expected bridge error, got \(error)")
            }
            XCTAssertTrue(message.contains("does_not_exist"))
        }
    }

    func testInvalidRequiredFieldsThrowBridgeError() throws {
        let response = try MoonCore.dispatchRaw(Data(#"{"op":"fsrs_rate","rating":"Invalid"}"#.utf8))
        XCTAssertThrowsError(try MoonCore.decodeResponse(response, as: CardRecord.self)) { error in
            guard case MoonCoreError.bridge = error else {
                return XCTFail("Expected bridge error, got \(error)")
            }
        }
    }

    func testMalformedResponseThrowsDecodingError() {
        XCTAssertThrowsError(try MoonCore.decodeResponse(Data("not json".utf8), as: String.self)) { error in
            guard case MoonCoreError.decodingFailed = error else {
                return XCTFail("Expected decodingFailed, got \(error)")
            }
        }
    }

    func testNullDataEnvelopeOptionalVsRequired() throws {
        let envelope = Data(#"{"ok":true,"data":null}"#.utf8)
        XCTAssertNil(try MoonCore.decodeOptionalResponse(envelope, as: String.self))
        XCTAssertThrowsError(try MoonCore.decodeResponse(envelope, as: String.self)) { error in
            guard case MoonCoreError.emptyResponse = error else {
                return XCTFail("Expected emptyResponse, got \(error)")
            }
        }
    }
}
