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

    func testMarkdownParsingDelegatesToCore() {
        let input = """
        # Title

        Hello **world** and *italic* and ~~gone~~ `code` [link](https://example.com) ![pic](https://example.com/a.png)

        - one
        - two

        3. third
        4. fourth

        > quoted *text*

        ```js
        let x = 1
        ```

        | Name | Value |
        | --- | :---: |
        | **A** | `x` |
        | B | 2 |

        ---
        """
        let blocks = MoonCore.parseMarkdown(input).blocks
        XCTAssertEqual(blocks.count, 8)
        XCTAssertEqual(blocks[0], .heading(level: 1, children: [.text("Title")]))
        XCTAssertEqual(blocks[1], .paragraph([
            .text("Hello "),
            .strong([.text("world")]),
            .text(" and "),
            .em([.text("italic")]),
            .text(" and "),
            .strike([.text("gone")]),
            .text(" "),
            .code("code"),
            .text(" "),
            .link(url: "https://example.com", children: [.text("link")]),
            .text(" "),
            .image(alt: "pic", url: "https://example.com/a.png")
        ]))
        XCTAssertEqual(blocks[2], .bulletList([[.text("one")], [.text("two")]]))
        XCTAssertEqual(blocks[3], .orderedList(start: 3, items: [[.text("third")], [.text("fourth")]]))
        XCTAssertEqual(blocks[4], .blockquote([.paragraph([.text("quoted "), .em([.text("text")])])]))
        XCTAssertEqual(blocks[5], .codeBlock(lang: "js", code: "let x = 1"))
        XCTAssertEqual(blocks[6], .table(
            headers: [[.text("Name")], [.text("Value")]],
            rows: [
                [[.strong([.text("A")])], [.code("x")]],
                [[.text("B")], [.text("2")]]
            ]
        ))
        XCTAssertEqual(blocks[7], .horizontalRule)
    }

    func testMarkdownSafetyAndURLSanitization() {
        XCTAssertEqual(
            MoonCore.parseMarkdown("<script>alert(1)</script>").blocks,
            [.paragraph([.text("<script>alert(1)</script>")])]
        )
        XCTAssertEqual(
            MoonCore.parseMarkdown("[bad](javascript:alert(1))").blocks,
            [.paragraph([.text("bad")])]
        )
        XCTAssertEqual(
            MoonCore.parseMarkdown("![bad](javascript:alert(1))").blocks,
            [.paragraph([.text("bad")])]
        )
        XCTAssertEqual(MoonCore.sanitizeURL("https://example.com/a"), "https://example.com/a")
        XCTAssertEqual(MoonCore.sanitizeURL("http://example.com"), "http://example.com")
        XCTAssertEqual(MoonCore.sanitizeURL("HTTP://example.com"), "HTTP://example.com")
        XCTAssertNil(MoonCore.sanitizeURL("javascript:alert(1)"))
        XCTAssertNil(MoonCore.sanitizeURL("java\tscript:alert(1)"))
        XCTAssertNil(MoonCore.sanitizeURL("  JaVaScRiPt:foo"))
        XCTAssertNil(MoonCore.sanitizeURL("data:text/html,<script>"))
        XCTAssertNil(MoonCore.sanitizeURL("data:text/html,hi"))
        XCTAssertNil(MoonCore.sanitizeURL("vbscript:msgbox(1)"))
        XCTAssertNil(MoonCore.sanitizeURL("mailto:test@example.com"))
        XCTAssertNil(MoonCore.sanitizeURL("/relative/path"))
        XCTAssertNil(MoonCore.sanitizeURL("  /relative/path \t"))
        XCTAssertNil(MoonCore.sanitizeURL("/\\evil.com"))
        XCTAssertNil(MoonCore.sanitizeURL("//evil.com"))
        XCTAssertNil(MoonCore.sanitizeURL("//evil.example/x"))
        XCTAssertNil(MoonCore.sanitizeURL("https:///bad"))
        XCTAssertNil(MoonCore.sanitizeURL("https://\\evil"))
        XCTAssertNil(MoonCore.sanitizeURL("https://?x"))
        XCTAssertNil(MoonCore.sanitizeURL("https://#x"))
        XCTAssertNil(MoonCore.sanitizeURL("https://example.com/a b"))
        XCTAssertNil(MoonCore.sanitizeURL("ftp://example.com"))
        XCTAssertNil(MoonCore.sanitizeURL("file:///etc/passwd"))
        XCTAssertNil(MoonCore.sanitizeURL("blob:https://example.com/x"))
        XCTAssertNil(MoonCore.sanitizeURL("   "))
        XCTAssertNil(MoonCore.sanitizeURL(""))
        XCTAssertNil(MoonCore.sanitizeURL("https://"))
    }

    func testClientStoreBuildOperationsDelegateToCore() throws {
        let stamp = "2026-12-09T00:00:00.000Z"
        let previous = CardRecord(
            uuid: "card-1",
            front: "Ahorita",
            back: "Right now",
            tags: ["slang", "time"],
            context: "Mexican dialect",
            createdAt: "2026-12-01T00:00:00.000Z"
        )

        let createDraft = CardDraft(
            uuid: "card-2",
            front: "  ¿Qué onda?  ",
            back: "  What's up?  ",
            tags: ["#Spanish", "slang", "spanish"],
            context: "  Casual greeting  ",
            flagged: true
        )
        let created = try MoonCore.storeBuildCreateCard(
            draft: createDraft,
            mutationId: "m-create",
            nowIso: stamp
        )
        XCTAssertEqual(created.card.front, "¿Qué onda?")
        XCTAssertEqual(created.card.back, "What's up?")
        XCTAssertEqual(created.card.tags, ["slang", "spanish"])
        XCTAssertEqual(created.card.context, "Casual greeting")
        XCTAssertTrue(created.card.flagged)
        XCTAssertEqual(created.mutation.id, "m-create")
        XCTAssertEqual(created.mutation.type, .create)
        XCTAssertEqual(created.mutation.context, "Casual greeting")

        let unchangedDraft = CardDraft(
            uuid: "card-1",
            front: "  Ahorita  ",
            back: " Right now ",
            tags: ["time", "#SLANG"],
            context: "  Mexican dialect  ",
            flagged: false
        )
        XCTAssertNil(try MoonCore.storeBuildUpdateCard(
            previous: previous,
            draft: unchangedDraft,
            mutationId: "m-noop",
            nowIso: stamp
        ))

        let updateDraft = CardDraft(
            uuid: "card-1",
            front: "Ahorita",
            back: "In a moment",
            tags: ["time", "slang"],
            context: "Mexican dialect",
            flagged: true
        )
        let updated = try XCTUnwrap(try MoonCore.storeBuildUpdateCard(
            previous: previous,
            draft: updateDraft,
            mutationId: "m-update",
            nowIso: stamp
        ))
        XCTAssertEqual(updated.card.back, "In a moment")
        XCTAssertEqual(updated.card.updatedAt, stamp)
        XCTAssertTrue(updated.card.flagged)
        XCTAssertEqual(updated.mutation.type, .update)
        XCTAssertEqual(updated.mutation.back, "In a moment")
        XCTAssertNil(updated.mutation.front)
        XCTAssertNil(updated.mutation.tags)
        XCTAssertNil(updated.mutation.context)
        XCTAssertEqual(updated.mutation.flagged, true)
        XCTAssertEqual(updated.mutation.timestamp, stamp)

        let deleted = MoonCore.storeBuildDeleteCards(
            cards: [previous, created.card],
            uuids: ["card-1"],
            mutationIds: ["m-delete"],
            nowIso: stamp
        )
        XCTAssertEqual(deleted.cards.map(\.uuid), ["card-2"])
        XCTAssertEqual(deleted.mutations.count, 1)
        XCTAssertEqual(deleted.mutations.first?.id, "m-delete")
        XCTAssertEqual(deleted.mutations.first?.type, .delete)
        XCTAssertNil(deleted.mutations.first?.context)

        let rateTime = try XCTUnwrap(Wire.date("2026-12-08T12:34:56.789Z"))
        let rated = MoonCore.storeBuildRateCard(
            card: previous,
            rating: .good,
            mode: .choice,
            reviewId: "review-1",
            at: rateTime
        )
        XCTAssertEqual(rated.card.timesReviewed, 1)
        XCTAssertEqual(rated.card.lastRating, .good)
        XCTAssertEqual(rated.review.clientReviewId, "review-1")
        XCTAssertEqual(rated.review.cardUuid, "card-1")
        XCTAssertEqual(rated.review.rating, .good)
        XCTAssertEqual(rated.review.mode, .choice)
        XCTAssertEqual(rated.review.reviewedAt, "2026-12-08T12:34:56.789Z")
    }

    func testClientStoreSyncCoordinatorAndGuardsDelegateToCore() throws {
        let idle = SyncCoordinatorState()
        let started = MoonCore.storeSyncRequest(state: idle, fresh: false)
        XCTAssertEqual(started, .startNow(SyncCoordinatorState(
            inFlight: true,
            syncAgain: false,
            freshRequested: false
        )))
        let inFlight = started.state
        let waiting = MoonCore.storeSyncRequest(state: inFlight, fresh: true)
        XCTAssertEqual(waiting, .waitInFlight(SyncCoordinatorState(
            inFlight: true,
            syncAgain: true,
            freshRequested: true
        )))
        XCTAssertEqual(
            MoonCore.storeSyncFinish(state: inFlight, online: true, pendingCount: 0),
            .done(idle)
        )
        XCTAssertEqual(
            MoonCore.storeSyncFinish(state: waiting.state, online: true, pendingCount: 0),
            .runAgain(SyncCoordinatorState(inFlight: true, syncAgain: false, freshRequested: false))
        )
        XCTAssertEqual(
            MoonCore.storeSyncFinish(state: waiting.state, online: false, pendingCount: 5),
            .done(idle)
        )

        XCTAssertEqual(
            try MoonCore.storeCheckServerSwitch(
                currentServer: "https://old.example",
                targetServerRaw: "https://new.example/",
                pendingCount: 0
            ),
            "https://new.example"
        )
        XCTAssertEqual(
            try MoonCore.storeCheckServerSwitch(
                currentServer: "https://old.example",
                targetServerRaw: "https://old.example",
                pendingCount: 5
            ),
            "https://old.example"
        )
        XCTAssertThrowsError(try MoonCore.storeCheckServerSwitch(
            currentServer: "https://old.example",
            targetServerRaw: "https://new.example",
            pendingCount: 2
        )) { error in
            guard case MoonCoreError.bridge(let message) = error else {
                return XCTFail("Expected bridge error, got \(error)")
            }
            XCTAssertTrue(message.contains("queued changes"))
        }
        XCTAssertThrowsError(try MoonCore.storeCheckServerSwitch(
            currentServer: "https://old.example",
            targetServerRaw: "http://evil.example",
            pendingCount: 0
        )) { error in
            guard case MoonCoreError.bridge(let message) = error else {
                return XCTFail("Expected bridge error, got \(error)")
            }
            XCTAssertTrue(message.contains("HTTPS"))
        }

        XCTAssertFalse(try MoonCore.storeCheckAccountSwitch(
            currentUsername: nil,
            incomingUsername: "alice",
            pendingCount: 10
        ))
        XCTAssertFalse(try MoonCore.storeCheckAccountSwitch(
            currentUsername: "alice",
            incomingUsername: "alice",
            pendingCount: 10
        ))
        XCTAssertTrue(try MoonCore.storeCheckAccountSwitch(
            currentUsername: "alice",
            incomingUsername: "bob",
            pendingCount: 0
        ))
        XCTAssertThrowsError(try MoonCore.storeCheckAccountSwitch(
            currentUsername: "alice",
            incomingUsername: "bob",
            pendingCount: 1
        )) { error in
            guard case MoonCoreError.bridge(let message) = error else {
                return XCTFail("Expected bridge error, got \(error)")
            }
            XCTAssertTrue(message.contains("alice"))
        }

        XCTAssertEqual(
            MoonCore.storeCheckChatPrecondition(online: false, signedIn: true, pendingCount: 0, lastSyncError: nil),
            .blockedOffline
        )
        XCTAssertEqual(
            MoonCore.storeCheckChatPrecondition(online: true, signedIn: false, pendingCount: 0, lastSyncError: nil),
            .blockedError("Your session expired. Sign in to sync your changes.")
        )
        XCTAssertEqual(
            MoonCore.storeCheckChatPrecondition(online: true, signedIn: true, pendingCount: 2, lastSyncError: nil),
            .needsSync
        )
        XCTAssertEqual(
            MoonCore.storeCheckChatPrecondition(online: true, signedIn: true, pendingCount: 2, lastSyncError: "offline"),
            .blockedError("offline")
        )
        XCTAssertEqual(
            MoonCore.storeCheckChatPrecondition(online: true, signedIn: true, pendingCount: 0, lastSyncError: nil),
            .proceed
        )
    }

    func testClientStoreHTTPContractDelegatesToCore() throws {
        let chat = try XCTUnwrap(MoonCore.storeApiEndpoint(name: "chat"))
        XCTAssertEqual(chat, HttpEndpointSpec(httpMethod: "POST", path: "chat", timeoutSec: 120, expectAuth: true))
        let revoke = try XCTUnwrap(MoonCore.storeApiEndpoint(name: "keys_revoke", param: "42"))
        XCTAssertEqual(revoke, HttpEndpointSpec(httpMethod: "DELETE", path: "keys/42", timeoutSec: 30, expectAuth: true))
        let status = try XCTUnwrap(MoonCore.storeApiEndpoint(name: "auth_status"))
        XCTAssertEqual(status, HttpEndpointSpec(httpMethod: "GET", path: "auth/status", timeoutSec: 30, expectAuth: false))
        XCTAssertNil(MoonCore.storeApiEndpoint(name: "missing"))

        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "sync", status: 401, errorField: "Unauthorized"),
            .unauthorized("Your session expired. Sign in to sync your changes.")
        )
        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "auth/login", status: 401, errorField: "Invalid username or password."),
            .serverError(401, "Invalid username or password.")
        )
        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "auth/login", status: 401, errorField: nil),
            .serverError(401, "HTTP 401")
        )
        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "chat", status: 404, errorField: nil),
            .serverError(404, "This server doesn’t offer card chat yet.")
        )
        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "chat", status: 404, errorField: ""),
            .serverError(404, "This server doesn’t offer card chat yet.")
        )
        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "sync", status: 500, errorField: nil),
            .serverError(500, "HTTP 500")
        )
        XCTAssertEqual(
            MoonCore.storeMapHttpError(path: "sync", status: 400, errorField: "Bad payload"),
            .serverError(400, "Bad payload")
        )
    }
}
