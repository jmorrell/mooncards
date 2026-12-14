import XCTest
@testable import MoonCards

final class StoreTests: XCTestCase {
    let user = UserProfile(username: "test", cardStyle: .sans, speechLang: "es-MX")
    let card = CardRecord(uuid: "a", front: "uno", back: "one", context: "counting")
    let stamp = "2026-08-01T23:58:00.000Z"

    func testQueuedChangesDuringNetworkRoundTrip() throws {
        var local = OfflineSnapshot(user: user, cards: [card])
        let sent = PendingMutation(type: .update, cardUuid: "a", front: "sent")
        local.mutations.append(sent)
        let batch = local.batch
        let update = PendingMutation(type: .update, cardUuid: "a", back: "newer", context: "", flagged: true)
        let create = PendingMutation(type: .create, cardUuid: "b", front: "dos", back: "two", tags: ["numbers"])
        let delete = PendingMutation(type: .delete, cardUuid: "c")
        local.mutations += [update, create, delete]
        local.reviews = [PendingReview(cardUuid: "b", rating: .good, mode: .flashcard, reviewedAt: stamp)]
        var remote = card
        remote.front = "sent"
        let response = SyncResponse(serverTime: stamp, appliedReviews: 0, skippedReviews: 0, appliedMutations: 1,
                                    cards: [remote, CardRecord(uuid: "c", front: "x", back: "y")],
                                    tags: [], activity: [DailyActivity(date: "2026-08-01", count: 4)], user: user)
        local.reconcile(response, sent: batch)
        XCTAssertEqual(local.mutations, [update, create, delete])
        XCTAssertEqual(local.reviews.count, 1)
        XCTAssertEqual(local.cards.map(\.id), ["b", "a"])
        XCTAssertEqual(local.cards.first?.nextDue, "2026-08-04T23:58:00.000Z")
        XCTAssertEqual(local.cards.last?.front, "sent")
        XCTAssertEqual(local.cards.last?.back, "newer")
        XCTAssertEqual(local.cards.last?.flagged, true)
        XCTAssertNil(local.cards.last?.context)
        XCTAssertEqual(local.activity.first?.count, 5)
    }

    func testContextOmissionVersusNullAndSnakeCase() throws {
        let response = SyncResponse(serverTime: stamp, appliedReviews: 0, skippedReviews: 0, appliedMutations: 0,
                                    cards: [card], tags: [], activity: [], user: user)
        let encoded = try Wire.encoder.encode(response)
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var item = try XCTUnwrap((raw["cards"] as? [[String: Any]])?.first)
        XCTAssertEqual(item["fsrs_state"] as? Int, 0)
        XCTAssertEqual(item["learning_steps"] as? Int, 0)
        XCTAssertEqual(item["times_reviewed"] as? Int, 0)
        var snapshot = OfflineSnapshot(user: user, cards: [card])
        for omitted in [true, false] {
            item["context"] = omitted ? nil : NSNull()
            raw["cards"] = [item]
            let data = try JSONSerialization.data(withJSONObject: raw)
            let sync = try Wire.decoder.decode(SyncResponse.self, from: data)
            snapshot.reconcile(sync, sent: snapshot.batch)
            XCTAssertEqual(snapshot.cards.first?.context, omitted ? "counting" : nil)
        }
    }

    @MainActor func testOfflineCRUDAndRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let disk = OfflineStore(directory: directory)
        try disk.save(OfflineSnapshot(authenticated: true, user: user))
        let app = AppStore(disk: disk)
        app.save(card, creating: true)
        app.toggleFlag(card.id)
        app.rate(card.id, grade: .hard, mode: .choice)
        app.setStyle(.serif)
        app.flush()
        let reopened = AppStore(disk: disk)
        XCTAssertTrue(reopened.signedIn)
        XCTAssertEqual(reopened.cardStyle, .serif)
        XCTAssertEqual(reopened.snapshot.reviews.first?.mode, .choice)
        XCTAssertEqual(reopened.cards.first?.scheduledDays, 2)
        XCTAssertEqual(reopened.cards.first?.flagged, true)
        XCTAssertEqual(reopened.pendingCount, 4)
        XCTAssertEqual(reopened.snapshot.activity.first?.count, 1)
        reopened.delete([card.id])
        reopened.flush()
        let saved = try disk.load()
        XCTAssertTrue(saved.cards.isEmpty)
        XCTAssertEqual(saved.mutations.map(\.type), [.create, .update, .delete])
        XCTAssertNil(saved.mutations.last?.front)
        XCTAssertTrue(try String(contentsOf: disk.file, encoding: .utf8).contains("client_review_id"))
    }

    @MainActor func testActivityWindowHasExactly42UTCDays() throws {
        let days = ActivityGrid.days([DailyActivity(date: "2026-08-01", count: 5),
                                     DailyActivity(date: "2026-05-31", count: 6)], now: try XCTUnwrap(Wire.date(stamp)))
        XCTAssertEqual(days.count, 42)
        XCTAssertEqual(days.last?.count, 5)
        XCTAssertEqual(days.first?.date, "2026-06-21")
        XCTAssertEqual(days.map(\.count).reduce(0, +), 5)
    }
}
