///|
#derive(Eq, Debug)
pub(all) enum Rating {
  Again
  Hard
  Good
  Easy
}

///|
pub fn Rating::to_wire(self : Rating) -> String {
  match self {
    Again => "Again"
    Hard => "Hard"
    Good => "Good"
    Easy => "Easy"
  }
}

///|
pub fn parse_rating_name(input : String) -> Rating? {
  let norm = input.trim().to_owned().to_lower()
  match norm {
    "again" | "1" => Some(Again)
    "hard" | "2" => Some(Hard)
    "good" | "3" => Some(Good)
    "easy" | "4" => Some(Easy)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum ReviewMode {
  Flashcard
  Choice
}

///|
pub fn ReviewMode::to_wire(self : ReviewMode) -> String {
  match self {
    Flashcard => "flashcard"
    Choice => "choice"
  }
}

///|
pub fn parse_review_mode(input : String) -> ReviewMode {
  match input.trim().to_owned().to_lower() {
    "choice" => Choice
    _ => Flashcard
  }
}

///|
#derive(Eq, Debug)
pub(all) enum CardStyle {
  Sans
  Serif
  Mono
}

///|
pub fn CardStyle::to_wire(self : CardStyle) -> String {
  match self {
    Sans => "sans"
    Serif => "serif"
    Mono => "mono"
  }
}

///|
pub fn parse_card_style(input : String) -> CardStyle? {
  match input.trim().to_owned().to_lower() {
    "sans" => Some(Sans)
    "serif" => Some(Serif)
    "mono" => Some(Mono)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum QueueMode {
  Mix
  DueFirst
  NewOnly
}

///|
pub fn QueueMode::to_wire(self : QueueMode) -> String {
  match self {
    Mix => "mix"
    DueFirst => "due-first"
    NewOnly => "new-only"
  }
}

///|
pub fn parse_queue_mode(input : String) -> QueueMode {
  match input.trim().to_owned().to_lower() {
    "due-first" | "duefirst" => DueFirst
    "new-only" | "newonly" => NewOnly
    _ => Mix
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Bucket {
  New
  Due
  Scheduled
}

///|
pub fn Bucket::to_wire(self : Bucket) -> String {
  match self {
    New => "new"
    Due => "due"
    Scheduled => "scheduled"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct CardRecord {
  uuid : String
  front : String
  back : String
  context : String?
  tags : Array[String]
  flagged : Bool
  fsrs_state : Int
  stability : Double
  difficulty : Double
  elapsed_days : Int
  scheduled_days : Int
  learning_steps : Int
  reps : Int
  lapses : Int
  last_reviewed : String?
  next_due : String?
  times_reviewed : Int
  last_rating : Rating?
  created_at : String
  updated_at : String
  deleted_at : String?
}

///|
pub fn CardRecord::new_blank(
  uuid : String,
  front : String,
  back : String,
  tags : Array[String],
  now_iso : String,
  context? : String? = None,
  flagged? : Bool = false,
) -> CardRecord {
  {
    uuid,
    front: front.trim().to_owned(),
    back: back.trim().to_owned(),
    context: normalize_context(context),
    tags: normalize_tags(tags),
    flagged,
    fsrs_state: 0,
    stability: 0.0,
    difficulty: 0.0,
    elapsed_days: 0,
    scheduled_days: 0,
    learning_steps: 0,
    reps: 0,
    lapses: 0,
    last_reviewed: None,
    next_due: None,
    times_reviewed: 0,
    last_rating: None,
    created_at: now_iso,
    updated_at: now_iso,
    deleted_at: None,
  }
}

///|
#derive(Eq, Debug)
pub(all) struct PendingReview {
  client_review_id : String
  card_uuid : String
  rating : Rating
  mode : ReviewMode
  reviewed_at : String
}

///|
#derive(Eq, Debug)
pub(all) enum MutationKind {
  Create
  Update
  Delete
}

///|
pub fn MutationKind::to_wire(self : MutationKind) -> String {
  match self {
    Create => "create"
    Update => "update"
    Delete => "delete"
  }
}

///|
/// Distinguishes omitting `context` in a patch from explicitly clearing it (`null` / blank) or setting a note.
#derive(Eq, Debug)
pub(all) enum ContextPatch {
  Omit
  Clear
  Set(String)
}

///|
#derive(Eq, Debug)
pub(all) struct PendingMutation {
  id : String
  kind : MutationKind
  card_uuid : String
  front : String?
  back : String?
  tags : Array[String]?
  context : ContextPatch
  flagged : Bool?
  timestamp : String
}

///|
#derive(Eq, Debug)
pub(all) struct UserProfile {
  username : String
  card_style : CardStyle
  speech_lang : String
}

///|
#derive(Eq, Debug)
pub(all) struct TagSummary {
  name : String
  total : Int
  due : Int
  new_count : Int
}

///|
#derive(Eq, Debug)
pub(all) struct DailyActivity {
  date : String
  count : Int
}

///|
#derive(Eq, Debug)
pub(all) struct SyncRequest {
  reviews : Array[PendingReview]
  mutations : Array[PendingMutation]
}

///|
#derive(Eq, Debug)
pub(all) struct SyncResponse {
  server_time : String
  applied_reviews : Int
  skipped_reviews : Int
  applied_mutations : Int
  cards : Array[CardRecord]
  tags : Array[TagSummary]
  activity : Array[DailyActivity]
  user : UserProfile
}

///|
#derive(Eq, Debug)
pub(all) struct PracticeConfig {
  selected_tags : Array[String]
  card_count : Int
  reverse_cards : Bool
  multiple_choice : Bool
  shuffle : Bool
  queue_mode : QueueMode
}

///|
#derive(Eq, Debug)
pub(all) struct ChoiceOption {
  content : String
  correct : Bool
  rating : Rating
}

///|
#derive(Eq, Debug)
pub(all) struct StarterCardInput {
  front : String
  back : String
  tags : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) enum ChatRole {
  User
  Assistant
}

///|
pub fn ChatRole::to_wire(self : ChatRole) -> String {
  match self {
    User => "user"
    Assistant => "assistant"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct ChatMessage {
  role : ChatRole
  content : String
}

///|
#derive(Eq, Debug)
pub(all) struct ChatSource {
  title : String
  url : String
}

///|
#derive(Eq, Debug)
pub(all) struct ChatCardSnapshot {
  front : String
  back : String
  tags : Array[String]
  context : String?
}

///|
#derive(Eq, Debug)
pub(all) struct ChatRequest {
  card_uuid : String?
  card_snapshot : ChatCardSnapshot?
  messages : Array[ChatMessage]
}

///|
/// Missing fields in patches are left untouched; blank/whitespace-only context clears to None.
pub fn normalize_context(context : String?) -> String? {
  match context {
    None => None
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        None
      } else {
        Some(trimmed)
      }
    }
  }
}

///|
fn strip_leading_hashes(s : String) -> String {
  let chars = s.iter().collect()
  let mut start = 0
  while start < chars.length() && chars[start] == '#' {
    start = start + 1
  }
  if start == 0 {
    return s
  }
  let buf = StringBuilder()
  for i = start; i < chars.length(); i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
pub fn normalize_tags(raw : Array[String]) -> Array[String] {
  let seen : Map[String, Bool] = Map([])
  let out : Array[String] = []
  for item in raw {
    let trimmed = item.trim().to_owned().to_lower()
    let clean = strip_leading_hashes(trimmed).trim().to_owned()
    if clean.length() > 0 && !seen.contains(clean) {
      seen.set(clean, true)
      out.push(clean)
    }
  }
  out.sort()
  out
}

///|
pub fn normalize_tags_csv(csv : String) -> Array[String] {
  let parts : Array[String] = []
  for seg in csv.split(",") {
    parts.push(seg.to_owned())
  }
  normalize_tags(parts)
}

///|
pub fn card_bucket(card : CardRecord, now_ms : Int64) -> Bucket {
  match card.next_due {
    None => New
    Some(due_str) =>
      match parse_iso8601_ms(due_str) {
        None => New
        Some(due_ms) => if due_ms <= now_ms { Due } else { Scheduled }
      }
  }
}
