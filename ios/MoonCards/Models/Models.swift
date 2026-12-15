import Foundation

enum Wire {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    static func timestamp(_ date: Date = .now) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    }

    static func date(_ string: String?) -> Date? {
        guard let string else { return nil }
        return (try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(string, strategy: .iso8601))
            ?? (try? Date.ISO8601FormatStyle().parse(string))
    }

    static func id() -> String { UUID().uuidString.lowercased() }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

func normalizeTags(_ tags: [String]) -> [String] {
    MoonCore.normalizeTags(tags)
}

enum CardStyle: String, Codable, CaseIterable {
    case sans, serif, mono
}

enum Rating: String, Codable, CaseIterable, Hashable {
    case again = "Again", hard = "Hard", good = "Good", easy = "Easy"
}

enum ReviewMode: String, Codable {
    case flashcard, choice
}

enum Bucket: String, Codable, CaseIterable {
    case new, due, scheduled
}

struct CardRecord: Codable, Identifiable, Equatable {
    var uuid = Wire.id()
    var front: String
    var back: String
    var tags: [String] = []
    var context: String?
    var flagged = false
    var fsrsState = 0
    var stability = 0.0
    var difficulty = 0.0
    var elapsedDays = 0
    var scheduledDays = 0
    var learningSteps = 0
    var reps = 0
    var lapses = 0
    var lastReviewed: String?
    var nextDue: String?
    var timesReviewed = 0
    var lastRating: Rating?
    var createdAt = Wire.timestamp()
    var updatedAt = Wire.timestamp()
    var deletedAt: String?
    var id: String { uuid }

    func bucket(at now: Date = .now) -> Bucket {
        MoonCore.cardBucket(self, at: now)
    }

    var clipboardText: String {
        MoonCore.formatClipboardCard(self)
    }
}

extension CardRecord {
    enum CodingKeys: String, CodingKey {
        case uuid, front, back, context, tags, flagged
        case fsrsState, stability, difficulty, elapsedDays, scheduledDays
        case learningSteps, reps, lapses, lastReviewed, nextDue
        case timesReviewed, lastRating, createdAt, updatedAt, deletedAt
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try fields.decodeIfPresent(String.self, forKey: .uuid) ?? Wire.id()
        front = try fields.decodeIfPresent(String.self, forKey: .front) ?? ""
        back = try fields.decodeIfPresent(String.self, forKey: .back) ?? ""
        context = try fields.decodeIfPresent(String.self, forKey: .context)
        tags = try fields.decodeIfPresent([String].self, forKey: .tags) ?? []
        flagged = try fields.decodeIfPresent(Bool.self, forKey: .flagged) ?? false
        fsrsState = try fields.decodeIfPresent(Int.self, forKey: .fsrsState) ?? 0
        stability = try fields.decodeIfPresent(Double.self, forKey: .stability) ?? 0
        difficulty = try fields.decodeIfPresent(Double.self, forKey: .difficulty) ?? 0
        elapsedDays = try fields.decodeIfPresent(Int.self, forKey: .elapsedDays) ?? 0
        scheduledDays = try fields.decodeIfPresent(Int.self, forKey: .scheduledDays) ?? 0
        learningSteps = try fields.decodeIfPresent(Int.self, forKey: .learningSteps) ?? 0
        reps = try fields.decodeIfPresent(Int.self, forKey: .reps) ?? 0
        lapses = try fields.decodeIfPresent(Int.self, forKey: .lapses) ?? 0
        lastReviewed = try fields.decodeIfPresent(String.self, forKey: .lastReviewed)
        nextDue = try fields.decodeIfPresent(String.self, forKey: .nextDue)
        timesReviewed = try fields.decodeIfPresent(Int.self, forKey: .timesReviewed) ?? 0
        lastRating = try fields.decodeIfPresent(Rating.self, forKey: .lastRating)
        createdAt = try fields.decodeIfPresent(String.self, forKey: .createdAt) ?? Wire.timestamp()
        updatedAt = try fields.decodeIfPresent(String.self, forKey: .updatedAt) ?? Wire.timestamp()
        deletedAt = try fields.decodeIfPresent(String.self, forKey: .deletedAt)
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(uuid, forKey: .uuid)
        try fields.encode(front, forKey: .front)
        try fields.encode(back, forKey: .back)
        try fields.encodeIfPresent(context, forKey: .context)
        try fields.encode(tags, forKey: .tags)
        try fields.encode(flagged, forKey: .flagged)
        try fields.encode(fsrsState, forKey: .fsrsState)
        try fields.encode(stability, forKey: .stability)
        try fields.encode(difficulty, forKey: .difficulty)
        try fields.encode(elapsedDays, forKey: .elapsedDays)
        try fields.encode(scheduledDays, forKey: .scheduledDays)
        try fields.encode(learningSteps, forKey: .learningSteps)
        try fields.encode(reps, forKey: .reps)
        try fields.encode(lapses, forKey: .lapses)
        try fields.encodeIfPresent(lastReviewed, forKey: .lastReviewed)
        try fields.encodeIfPresent(nextDue, forKey: .nextDue)
        try fields.encode(timesReviewed, forKey: .timesReviewed)
        try fields.encodeIfPresent(lastRating, forKey: .lastRating)
        try fields.encode(createdAt, forKey: .createdAt)
        try fields.encode(updatedAt, forKey: .updatedAt)
        try fields.encodeIfPresent(deletedAt, forKey: .deletedAt)
    }
}

struct PendingReview: Codable, Equatable {
    var clientReviewId = Wire.id()
    var cardUuid: String
    var rating: Rating
    var mode: ReviewMode
    var reviewedAt: String
}

struct PendingMutation: Codable, Equatable {
    enum Kind: String, Codable { case create, update, delete }
    var id = Wire.id()
    var type: Kind
    var cardUuid: String
    var front: String?
    var back: String?
    var tags: [String]?
    // An empty string clears existing context. Omission leaves it untouched.
    var context: String?
    var flagged: Bool?
    var timestamp = Wire.timestamp()
}

extension PendingMutation {
    enum CodingKeys: String, CodingKey {
        case id, type, cardUuid, front, back, tags, context, flagged, timestamp
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decodeIfPresent(String.self, forKey: .id) ?? Wire.id()
        type = try fields.decode(Kind.self, forKey: .type)
        cardUuid = try fields.decode(String.self, forKey: .cardUuid)
        front = try fields.decodeIfPresent(String.self, forKey: .front)
        back = try fields.decodeIfPresent(String.self, forKey: .back)
        tags = try fields.decodeIfPresent([String].self, forKey: .tags)
        if fields.contains(.context) {
            if try fields.decodeNil(forKey: .context) {
                context = ""
            } else {
                context = try fields.decode(String.self, forKey: .context)
            }
        } else {
            context = nil
        }
        flagged = try fields.decodeIfPresent(Bool.self, forKey: .flagged)
        timestamp = try fields.decodeIfPresent(String.self, forKey: .timestamp) ?? Wire.timestamp()
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(id, forKey: .id)
        try fields.encode(type, forKey: .type)
        try fields.encode(cardUuid, forKey: .cardUuid)
        try fields.encodeIfPresent(front, forKey: .front)
        try fields.encodeIfPresent(back, forKey: .back)
        try fields.encodeIfPresent(tags, forKey: .tags)
        try fields.encodeIfPresent(context, forKey: .context)
        try fields.encodeIfPresent(flagged, forKey: .flagged)
        try fields.encode(timestamp, forKey: .timestamp)
    }
}

struct UserProfile: Codable, Equatable {
    var username: String
    var cardStyle: CardStyle
    var speechLang: String?
}

struct TagSummary: Codable, Identifiable {
    let name: String
    var total = 0
    var due = 0
    var newCount = 0
    var id: String { name }
    var ready: Int { due + newCount }
}

struct DailyActivity: Codable, Identifiable, Equatable {
    let date: String
    var count: Int
    var id: String { date }
}

struct CardDraft: Codable, Equatable {
    var uuid: String
    var front: String
    var back: String
    var tags: [String] = []
    var context: String?
    var flagged: Bool = false
}

struct MarkdownDoc: Codable, Equatable {
    var blocks: [MarkdownBlock] = []

    init(blocks: [MarkdownBlock] = []) {
        self.blocks = blocks
    }
}

enum MarkdownBlock: Codable, Equatable {
    case paragraph([MarkdownInline])
    case heading(level: Int, children: [MarkdownInline])
    case codeBlock(lang: String?, code: String)
    case blockquote([MarkdownBlock])
    case bulletList([[MarkdownInline]])
    case orderedList(start: Int, items: [[MarkdownInline]])
    case table(headers: [[MarkdownInline]], rows: [[[MarkdownInline]]])
    case horizontalRule

    private enum CodingKeys: String, CodingKey {
        case type, children, level, lang, code, blocks, items, start, headers, rows
    }

    private enum Kind: String, Codable {
        case paragraph
        case heading
        case codeBlock = "code_block"
        case blockquote
        case bulletList = "bullet_list"
        case orderedList = "ordered_list"
        case table
        case horizontalRule = "hr"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        switch try fields.decode(Kind.self, forKey: .type) {
        case .paragraph:
            self = .paragraph(try fields.decode([MarkdownInline].self, forKey: .children))
        case .heading:
            self = .heading(
                level: try fields.decode(Int.self, forKey: .level),
                children: try fields.decode([MarkdownInline].self, forKey: .children)
            )
        case .codeBlock:
            self = .codeBlock(
                lang: try fields.decodeIfPresent(String.self, forKey: .lang),
                code: try fields.decode(String.self, forKey: .code)
            )
        case .blockquote:
            self = .blockquote(try fields.decode([MarkdownBlock].self, forKey: .blocks))
        case .bulletList:
            self = .bulletList(try fields.decode([[MarkdownInline]].self, forKey: .items))
        case .orderedList:
            self = .orderedList(
                start: try fields.decode(Int.self, forKey: .start),
                items: try fields.decode([[MarkdownInline]].self, forKey: .items)
            )
        case .table:
            self = .table(
                headers: try fields.decode([[MarkdownInline]].self, forKey: .headers),
                rows: try fields.decode([[[MarkdownInline]]].self, forKey: .rows)
            )
        case .horizontalRule:
            self = .horizontalRule
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .paragraph(let children):
            try fields.encode(Kind.paragraph, forKey: .type)
            try fields.encode(children, forKey: .children)
        case .heading(let level, let children):
            try fields.encode(Kind.heading, forKey: .type)
            try fields.encode(level, forKey: .level)
            try fields.encode(children, forKey: .children)
        case .codeBlock(let lang, let code):
            try fields.encode(Kind.codeBlock, forKey: .type)
            try fields.encode(lang, forKey: .lang)
            try fields.encode(code, forKey: .code)
        case .blockquote(let blocks):
            try fields.encode(Kind.blockquote, forKey: .type)
            try fields.encode(blocks, forKey: .blocks)
        case .bulletList(let items):
            try fields.encode(Kind.bulletList, forKey: .type)
            try fields.encode(items, forKey: .items)
        case .orderedList(let start, let items):
            try fields.encode(Kind.orderedList, forKey: .type)
            try fields.encode(start, forKey: .start)
            try fields.encode(items, forKey: .items)
        case .table(let headers, let rows):
            try fields.encode(Kind.table, forKey: .type)
            try fields.encode(headers, forKey: .headers)
            try fields.encode(rows, forKey: .rows)
        case .horizontalRule:
            try fields.encode(Kind.horizontalRule, forKey: .type)
        }
    }
}

enum MarkdownInline: Codable, Equatable {
    case text(String)
    case strong([MarkdownInline])
    case em([MarkdownInline])
    case strike([MarkdownInline])
    case code(String)
    case link(url: String, children: [MarkdownInline])
    case image(alt: String, url: String)
    case lineBreak

    private enum CodingKeys: String, CodingKey {
        case type, text, children, code, url, alt, lineBreak
    }

    private enum Kind: String, Codable {
        case text, strong, em, strike, code, link, image
        case lineBreak = "line_break"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        switch try fields.decode(Kind.self, forKey: .type) {
        case .text:
            self = .text(try fields.decode(String.self, forKey: .text))
        case .strong:
            self = .strong(try fields.decode([MarkdownInline].self, forKey: .children))
        case .em:
            self = .em(try fields.decode([MarkdownInline].self, forKey: .children))
        case .strike:
            self = .strike(try fields.decode([MarkdownInline].self, forKey: .children))
        case .code:
            self = .code(try fields.decode(String.self, forKey: .code))
        case .link:
            self = .link(
                url: try fields.decode(String.self, forKey: .url),
                children: try fields.decode([MarkdownInline].self, forKey: .children)
            )
        case .image:
            self = .image(
                alt: try fields.decode(String.self, forKey: .alt),
                url: try fields.decode(String.self, forKey: .url)
            )
        case .lineBreak:
            self = .lineBreak
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let text):
            try fields.encode(Kind.text, forKey: .type)
            try fields.encode(text, forKey: .text)
        case .strong(let children):
            try fields.encode(Kind.strong, forKey: .type)
            try fields.encode(children, forKey: .children)
        case .em(let children):
            try fields.encode(Kind.em, forKey: .type)
            try fields.encode(children, forKey: .children)
        case .strike(let children):
            try fields.encode(Kind.strike, forKey: .type)
            try fields.encode(children, forKey: .children)
        case .code(let code):
            try fields.encode(Kind.code, forKey: .type)
            try fields.encode(code, forKey: .code)
        case .link(let url, let children):
            try fields.encode(Kind.link, forKey: .type)
            try fields.encode(url, forKey: .url)
            try fields.encode(children, forKey: .children)
        case .image(let alt, let url):
            try fields.encode(Kind.image, forKey: .type)
            try fields.encode(alt, forKey: .alt)
            try fields.encode(url, forKey: .url)
        case .lineBreak:
            try fields.encode(Kind.lineBreak, forKey: .type)
        }
    }
}

struct SyncCoordinatorState: Codable, Equatable {
    var inFlight: Bool = false
    var syncAgain: Bool = false
    var freshRequested: Bool = false

    init(inFlight: Bool = false, syncAgain: Bool = false, freshRequested: Bool = false) {
        self.inFlight = inFlight
        self.syncAgain = syncAgain
        self.freshRequested = freshRequested
    }
}

enum SyncStartDecision: Codable, Equatable {
    case startNow(SyncCoordinatorState)
    case waitInFlight(SyncCoordinatorState)

    var state: SyncCoordinatorState {
        switch self {
        case .startNow(let state), .waitInFlight(let state): state
        }
    }

    private enum CodingKeys: String, CodingKey { case action, state }
    private enum Action: String, Codable {
        case startNow = "start_now"
        case waitInFlight = "wait_in_flight"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let action = try fields.decode(Action.self, forKey: .action)
        let state = try fields.decode(SyncCoordinatorState.self, forKey: .state)
        switch action {
        case .startNow: self = .startNow(state)
        case .waitInFlight: self = .waitInFlight(state)
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .startNow(let state):
            try fields.encode(Action.startNow, forKey: .action)
            try fields.encode(state, forKey: .state)
        case .waitInFlight(let state):
            try fields.encode(Action.waitInFlight, forKey: .action)
            try fields.encode(state, forKey: .state)
        }
    }
}

enum SyncFinishDecision: Codable, Equatable {
    case done(SyncCoordinatorState)
    case runAgain(SyncCoordinatorState)

    var state: SyncCoordinatorState {
        switch self {
        case .done(let state), .runAgain(let state): state
        }
    }

    private enum CodingKeys: String, CodingKey { case action, state }
    private enum Action: String, Codable {
        case done
        case runAgain = "run_again"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let action = try fields.decode(Action.self, forKey: .action)
        let state = try fields.decode(SyncCoordinatorState.self, forKey: .state)
        switch action {
        case .done: self = .done(state)
        case .runAgain: self = .runAgain(state)
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .done(let state):
            try fields.encode(Action.done, forKey: .action)
            try fields.encode(state, forKey: .state)
        case .runAgain(let state):
            try fields.encode(Action.runAgain, forKey: .action)
            try fields.encode(state, forKey: .state)
        }
    }
}

enum ChatGuardResult: Codable, Equatable {
    case proceed
    case needsSync
    case blockedOffline
    case blockedError(String)

    private enum CodingKeys: String, CodingKey { case status, error }
    private enum Status: String, Codable {
        case proceed
        case needsSync = "needs_sync"
        case blockedOffline = "blocked_offline"
        case blockedError = "blocked_error"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        switch try fields.decode(Status.self, forKey: .status) {
        case .proceed:
            self = .proceed
        case .needsSync:
            self = .needsSync
        case .blockedOffline:
            self = .blockedOffline
        case .blockedError:
            self = .blockedError(try fields.decodeIfPresent(String.self, forKey: .error) ?? "")
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .proceed:
            try fields.encode(Status.proceed, forKey: .status)
        case .needsSync:
            try fields.encode(Status.needsSync, forKey: .status)
        case .blockedOffline:
            try fields.encode(Status.blockedOffline, forKey: .status)
        case .blockedError(let message):
            try fields.encode(Status.blockedError, forKey: .status)
            try fields.encode(message, forKey: .error)
        }
    }
}

struct HttpEndpointSpec: Codable, Equatable {
    var httpMethod: String
    var path: String
    var timeoutSec: Int
    var expectAuth: Bool
}

enum MappedApiError: Codable, Equatable {
    case unauthorized(String)
    case serverError(Int, String)
    case invalidResponse(String)

    private enum CodingKeys: String, CodingKey { case kind, status, message }
    private enum Kind: String, Codable {
        case unauthorized
        case serverError = "server_error"
        case invalidResponse = "invalid_response"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let message = try fields.decodeIfPresent(String.self, forKey: .message) ?? ""
        switch try fields.decode(Kind.self, forKey: .kind) {
        case .unauthorized:
            self = .unauthorized(message)
        case .serverError:
            self = .serverError(
                try fields.decodeIfPresent(Int.self, forKey: .status) ?? 0,
                message
            )
        case .invalidResponse:
            self = .invalidResponse(message)
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .unauthorized(let message):
            try fields.encode(Kind.unauthorized, forKey: .kind)
            try fields.encode(message, forKey: .message)
        case .serverError(let status, let message):
            try fields.encode(Kind.serverError, forKey: .kind)
            try fields.encode(status, forKey: .status)
            try fields.encode(message, forKey: .message)
        case .invalidResponse(let message):
            try fields.encode(Kind.invalidResponse, forKey: .kind)
            try fields.encode(message, forKey: .message)
        }
    }
}

struct SyncRequest: Codable {
    var reviews: [PendingReview]
    var mutations: [PendingMutation]
}

struct SyncResponse: Codable {
    var missingContext: Set<String> = []
    let serverTime: String
    let appliedReviews: Int
    let skippedReviews: Int
    let appliedMutations: Int
    var cards: [CardRecord]
    let tags: [TagSummary]
    let activity: [DailyActivity]
    let user: UserProfile
}

struct AuthStatus: Codable {
    let initialized: Bool
    let authenticated: Bool
    let user: UserProfile?
}

struct ApiKeyInfo: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let lookup: String
    let createdAt: String
    let lastUsedAt: String?
}

struct MintedKey: Codable {
    let apiKey: String
    let key: ApiKeyInfo
}

struct StarterResult: Codable {
    let createdCount: Int
    let skippedCount: Int
}

struct ChatMessage: Codable, Equatable {
    enum Role: String, Codable { case user, assistant }
    let role: Role
    let content: String
}

struct ChatSource: Codable {
    let title: String
    let url: String
}

struct ChatAction: Codable {
    enum Kind: String, Codable { case createCard = "create_card", updateCard = "update_card", deleteCard = "delete_card" }
    let type: Kind
    let summary: String
    let cardUuid: String?
}

struct ChatRequest: Codable {
    struct Snapshot: Codable {
        let front: String
        let back: String
        let tags: [String]
        let context: String?
    }
    let cardUuid: String?
    let cardSnapshot: Snapshot?
    let messages: [ChatMessage]
}

struct ChatResponse: Codable {
    let reply: String
    let sources: [ChatSource]
    let actions: [ChatAction]
    let mutated: Bool
}

enum QueueMode: String, Codable, CaseIterable {
    case mix, dueFirst = "due-first", newOnly = "new-only"
    var label: String {
        switch self {
        case .mix: "Mix"
        case .dueFirst: "Due first"
        case .newOnly: "New only"
        }
    }
}

struct PracticeConfig: Codable, Equatable {
    var selectedTags: Set<String> = []
    var cardCount = 20
    var reverseCards = false
    var multipleChoice = false
    var shuffle = true
    var queueMode = QueueMode.mix
}

struct ChoiceOption: Codable, Equatable, Identifiable {
    let content: String
    let correct: Bool
    let rating: Rating
    var id: String { content }
}

struct StudySession: Identifiable, Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var cardUuid: String
        var id: String { cardUuid }
        var reversed: Bool
        var choice: Bool

        init(cardUuid: String, reversed: Bool, choice: Bool) {
            self.cardUuid = cardUuid
            self.reversed = reversed
            self.choice = choice
        }

        init(id: String, reversed: Bool, choice: Bool) {
            self.init(cardUuid: id, reversed: reversed, choice: choice)
        }
    }

    var id = UUID()
    var items: [Item]
    var tags: [String] = []
    var againCount = 0
    var hardCount = 0
    var goodCount = 0
    var easyCount = 0
    var finished = false
    var started = Date.now
    var finishedAt: Date?

    var title: String {
        tags.isEmpty ? "All Cards" : tags.sorted().map { "#\($0)" }.joined(separator: " · ")
    }

    var completed: Int { hardCount + goodCount + easyCount }

    var ratings: [Rating: Int] {
        [.again: againCount, .hard: hardCount, .good: goodCount, .easy: easyCount]
    }

    mutating func advance(_ grade: Rating) {
        self = MoonCore.practiceAdvanceSession(self, rating: grade)
    }
}

extension StudySession {
    enum CodingKeys: String, CodingKey {
        case items, tags, againCount, hardCount, goodCount, easyCount, finished
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        items = try fields.decodeIfPresent([Item].self, forKey: .items) ?? []
        tags = try fields.decodeIfPresent([String].self, forKey: .tags) ?? []
        againCount = try fields.decodeIfPresent(Int.self, forKey: .againCount) ?? 0
        hardCount = try fields.decodeIfPresent(Int.self, forKey: .hardCount) ?? 0
        goodCount = try fields.decodeIfPresent(Int.self, forKey: .goodCount) ?? 0
        easyCount = try fields.decodeIfPresent(Int.self, forKey: .easyCount) ?? 0
        finished = try fields.decodeIfPresent(Bool.self, forKey: .finished) ?? items.isEmpty
        id = UUID()
        started = Date.now
        finishedAt = finished ? Date.now : nil
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(items, forKey: .items)
        try fields.encode(tags, forKey: .tags)
        try fields.encode(againCount, forKey: .againCount)
        try fields.encode(hardCount, forKey: .hardCount)
        try fields.encode(goodCount, forKey: .goodCount)
        try fields.encode(easyCount, forKey: .easyCount)
        try fields.encode(finished, forKey: .finished)
    }
}

// Some older workers omit the context key. Distinguish omission from an explicit null.
extension SyncResponse {
    enum CodingKeys: String, CodingKey {
        case serverTime, appliedReviews, skippedReviews, appliedMutations, cards, tags, activity, user
    }

    private struct RemoteCard: Decodable {
        enum Field: String, CodingKey { case context }
        let card: CardRecord
        let lacksContextField: Bool
        init(from decoder: Decoder) throws {
            card = try CardRecord(from: decoder)
            lacksContextField = try !decoder.container(keyedBy: Field.self).contains(.context)
        }
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let records = try values.decode([RemoteCard].self, forKey: .cards)
        self.init(
            missingContext: Set(records.filter(\.lacksContextField).map(\.card.uuid)),
            serverTime: try values.decode(String.self, forKey: .serverTime),
            appliedReviews: try values.decode(Int.self, forKey: .appliedReviews),
            skippedReviews: try values.decode(Int.self, forKey: .skippedReviews),
            appliedMutations: try values.decode(Int.self, forKey: .appliedMutations),
            cards: records.map(\.card),
            tags: try values.decode([TagSummary].self, forKey: .tags),
            activity: try values.decode([DailyActivity].self, forKey: .activity),
            user: try values.decode(UserProfile.self, forKey: .user)
        )
    }
}

extension ChatAction {
    enum CodingKeys: String, CodingKey { case type, summary, cardUuid }
    private enum Detail: String, CodingKey { case uuid, card }
    private struct Preview: Decodable { let front: String }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let detail = try decoder.container(keyedBy: Detail.self)
        type = try fields.decode(Kind.self, forKey: .type)
        cardUuid = try fields.decodeIfPresent(String.self, forKey: .cardUuid)
            ?? detail.decodeIfPresent(String.self, forKey: .uuid)
        let label: String = switch type {
        case .createCard: "Created card"
        case .updateCard: "Updated card"
        case .deleteCard: "Deleted card"
        }
        let preview = try detail.decodeIfPresent(Preview.self, forKey: .card)
        summary = try fields.decodeIfPresent(String.self, forKey: .summary)
            ?? (preview.map { label + " · " + $0.front } ?? label)
    }
}
