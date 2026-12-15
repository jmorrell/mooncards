///|
fn js_get_opt_string(o : JsVal, k : String) -> String? {
  let v = js_get_val(o, k)
  if js_is_str(v) {
    Some(js_as_str(v))
  } else {
    None
  }
}

///|
fn js_get_opt_bool(o : JsVal, k : String) -> Bool? {
  let v = js_get_val(o, k)
  if js_is_bool(v) {
    Some(js_as_bool(v))
  } else {
    None
  }
}

///|
fn js_get_opt_str_arr(o : JsVal, k : String) -> Array[String]? {
  let v = js_get_val(o, k)
  if js_is_arr(v) {
    Some(js_get_str_arr(o, k))
  } else {
    None
  }
}

///|
fn js_set_opt_string(o : JsVal, k : String, v : String?) -> Unit {
  match v {
    Some(s) => js_set_str(o, k, s)
    None => js_set_val(o, k, js_null())
  }
}

///|
fn card_from_js(v : JsVal) -> @types.CardRecord {
  let o = if js_is_obj(v) { v } else { js_obj() }
  let last_rating = match js_get_opt_string(o, "last_rating") {
    Some(s) => @types.parse_rating_name(s)
    None => None
  }
  {
    uuid: js_get_str(o, "uuid", ""),
    front: js_get_str(o, "front", ""),
    back: js_get_str(o, "back", ""),
    context: @types.normalize_context(js_get_opt_string(o, "context")),
    tags: js_get_str_arr(o, "tags"),
    flagged: js_get_bool(o, "flagged", false),
    fsrs_state: js_get_int(o, "fsrs_state", 0),
    stability: js_get_double(o, "stability", 0.0),
    difficulty: js_get_double(o, "difficulty", 0.0),
    elapsed_days: js_get_int(o, "elapsed_days", 0),
    scheduled_days: js_get_int(o, "scheduled_days", 0),
    learning_steps: js_get_int(o, "learning_steps", 0),
    reps: js_get_int(o, "reps", 0),
    lapses: js_get_int(o, "lapses", 0),
    last_reviewed: js_get_opt_string(o, "last_reviewed"),
    next_due: js_get_opt_string(o, "next_due"),
    times_reviewed: js_get_int(o, "times_reviewed", 0),
    last_rating,
    created_at: js_get_str(o, "created_at", ""),
    updated_at: js_get_str(o, "updated_at", ""),
    deleted_at: js_get_opt_string(o, "deleted_at"),
  }
}

///|
fn card_to_js(card : @types.CardRecord) -> JsVal {
  let o = js_obj()
  js_set_str(o, "uuid", card.uuid)
  js_set_str(o, "front", card.front)
  js_set_str(o, "back", card.back)
  js_set_opt_string(o, "context", card.context)
  js_set_str_arr(o, "tags", card.tags)
  js_set_bool(o, "flagged", card.flagged)
  js_set_int(o, "fsrs_state", card.fsrs_state)
  js_set_double(o, "stability", card.stability)
  js_set_double(o, "difficulty", card.difficulty)
  js_set_int(o, "elapsed_days", card.elapsed_days)
  js_set_int(o, "scheduled_days", card.scheduled_days)
  js_set_int(o, "learning_steps", card.learning_steps)
  js_set_int(o, "reps", card.reps)
  js_set_int(o, "lapses", card.lapses)
  js_set_opt_string(o, "last_reviewed", card.last_reviewed)
  js_set_opt_string(o, "next_due", card.next_due)
  js_set_int(o, "times_reviewed", card.times_reviewed)
  match card.last_rating {
    Some(rating) => js_set_str(o, "last_rating", rating.to_wire())
    None => js_set_val(o, "last_rating", js_null())
  }
  js_set_str(o, "created_at", card.created_at)
  js_set_str(o, "updated_at", card.updated_at)
  match card.deleted_at {
    Some(d) => js_set_str(o, "deleted_at", d)
    None => ()
  }
  o
}

///|
fn cards_from_js(v : JsVal) -> Array[@types.CardRecord] {
  let out : Array[@types.CardRecord] = []
  let n = js_arr_len(v)
  for i = 0; i < n; i = i + 1 {
    out.push(card_from_js(js_arr_get(v, i)))
  }
  out
}

///|
fn cards_to_js(cards : Array[@types.CardRecord]) -> JsVal {
  let arr = js_arr_new()
  for card in cards {
    js_arr_push(arr, card_to_js(card))
  }
  arr
}

///|
fn parse_mutation_kind(s : String) -> @types.MutationKind? {
  match s {
    "create" => Some(@types.Create)
    "update" => Some(@types.Update)
    "delete" => Some(@types.Delete)
    _ => None
  }
}

///|
fn mutation_from_js(v : JsVal) -> @types.PendingMutation {
  let o = if js_is_obj(v) { v } else { js_obj() }
  let kind = match parse_mutation_kind(js_get_str(o, "type", "")) {
    Some(k) => k
    None => @types.Update
  }
  let context = if !js_has_key(o, "context") {
    @types.Omit
  } else if js_is_nil(js_get_val(o, "context")) {
    @types.Clear
  } else {
    match @types.normalize_context(Some(js_get_str(o, "context", ""))) {
      Some(s) => @types.Set(s)
      None => @types.Clear
    }
  }
  {
    id: js_get_str(o, "id", ""),
    kind,
    card_uuid: js_get_str(o, "card_uuid", ""),
    front: js_get_opt_string(o, "front"),
    back: js_get_opt_string(o, "back"),
    tags: js_get_opt_str_arr(o, "tags"),
    context,
    flagged: js_get_opt_bool(o, "flagged"),
    timestamp: js_get_str(o, "timestamp", ""),
  }
}

///|
fn mutation_to_js(mutation : @types.PendingMutation) -> JsVal {
  let o = js_obj()
  js_set_str(o, "id", mutation.id)
  js_set_str(o, "type", mutation.kind.to_wire())
  js_set_str(o, "card_uuid", mutation.card_uuid)
  match mutation.front {
    Some(v) => js_set_str(o, "front", v)
    None => ()
  }
  match mutation.back {
    Some(v) => js_set_str(o, "back", v)
    None => ()
  }
  match mutation.tags {
    Some(tags) => js_set_str_arr(o, "tags", tags)
    None => ()
  }
  match mutation.context {
    @types.Omit => ()
    @types.Clear => js_set_val(o, "context", js_null())
    @types.Set(s) => js_set_str(o, "context", s)
  }
  match mutation.flagged {
    Some(v) => js_set_bool(o, "flagged", v)
    None => ()
  }
  js_set_str(o, "timestamp", mutation.timestamp)
  o
}

///|
fn mutations_from_js(v : JsVal) -> Array[@types.PendingMutation] {
  let out : Array[@types.PendingMutation] = []
  let n = js_arr_len(v)
  for i = 0; i < n; i = i + 1 {
    out.push(mutation_from_js(js_arr_get(v, i)))
  }
  out
}

///|
fn mutations_to_js(mutations : Array[@types.PendingMutation]) -> JsVal {
  let arr = js_arr_new()
  for mutation in mutations {
    js_arr_push(arr, mutation_to_js(mutation))
  }
  arr
}

///|
fn review_from_js(v : JsVal) -> @types.PendingReview {
  let o = if js_is_obj(v) { v } else { js_obj() }
  let rating = match js_get_opt_string(o, "rating") {
    Some(s) =>
      match @types.parse_rating_name(s) {
        Some(r) => r
        None => @types.Again
      }
    None => @types.Again
  }
  let mode = match js_get_opt_string(o, "mode") {
    Some(s) => @types.parse_review_mode(s)
    None => @types.Flashcard
  }
  {
    client_review_id: js_get_str(o, "client_review_id", ""),
    card_uuid: js_get_str(o, "card_uuid", ""),
    rating,
    mode,
    reviewed_at: js_get_str(o, "reviewed_at", ""),
  }
}

///|
fn review_to_js(review : @types.PendingReview) -> JsVal {
  let o = js_obj()
  js_set_str(o, "client_review_id", review.client_review_id)
  js_set_str(o, "card_uuid", review.card_uuid)
  js_set_str(o, "rating", review.rating.to_wire())
  js_set_str(o, "mode", review.mode.to_wire())
  js_set_str(o, "reviewed_at", review.reviewed_at)
  o
}

///|
fn reviews_from_js(v : JsVal) -> Array[@types.PendingReview] {
  let out : Array[@types.PendingReview] = []
  let n = js_arr_len(v)
  for i = 0; i < n; i = i + 1 {
    out.push(review_from_js(js_arr_get(v, i)))
  }
  out
}

///|
fn reviews_to_js(reviews : Array[@types.PendingReview]) -> JsVal {
  let arr = js_arr_new()
  for review in reviews {
    js_arr_push(arr, review_to_js(review))
  }
  arr
}

///|
fn config_from_js(v : JsVal) -> @types.PracticeConfig {
  if js_is_obj(v) {
    let selected_tags = @types.normalize_tags(
      js_get_str_arr(v, "selected_tags"),
    )
    let queue_mode = match js_get_opt_string(v, "queue_mode") {
      Some(s) => @types.parse_queue_mode(s)
      None => @types.Mix
    }
    {
      selected_tags,
      card_count: js_get_int(v, "card_count", 20),
      reverse_cards: js_get_bool(v, "reverse_cards", false),
      multiple_choice: js_get_bool(v, "multiple_choice", false),
      shuffle: js_get_bool(v, "shuffle", true),
      queue_mode,
    }
  } else {
    {
      selected_tags: [],
      card_count: 20,
      reverse_cards: false,
      multiple_choice: false,
      shuffle: true,
      queue_mode: @types.Mix,
    }
  }
}

///|
fn session_item_to_js(item : @practice.SessionItem) -> JsVal {
  let o = js_obj()
  js_set_str(o, "card_uuid", item.card_uuid)
  js_set_bool(o, "reversed", item.reversed)
  js_set_bool(o, "choice", item.choice)
  o
}

///|
fn session_to_js(session : @practice.StudySession) -> JsVal {
  let o = js_obj()
  let items = js_arr_new()
  for item in session.items {
    js_arr_push(items, session_item_to_js(item))
  }
  js_set_val(o, "items", items)
  js_set_str_arr(o, "tags", session.tags)
  js_set_int(o, "again_count", session.again_count)
  js_set_int(o, "hard_count", session.hard_count)
  js_set_int(o, "good_count", session.good_count)
  js_set_int(o, "easy_count", session.easy_count)
  js_set_bool(o, "finished", session.finished)
  o
}

///|
fn session_from_js(v : JsVal) -> @practice.StudySession? {
  if !js_is_obj(v) {
    return None
  }
  let items_val = js_get_val(v, "items")
  if !js_is_arr(items_val) {
    return None
  }
  let items : Array[@practice.SessionItem] = []
  let n = js_arr_len(items_val)
  for i = 0; i < n; i = i + 1 {
    let entry = js_arr_get(items_val, i)
    if !js_is_obj(entry) {
      return None
    }
    items.push({
      card_uuid: js_get_str(entry, "card_uuid", ""),
      reversed: js_get_bool(entry, "reversed", false),
      choice: js_get_bool(entry, "choice", false),
    })
  }
  let tags = js_get_str_arr(v, "tags")
  Some({
    items,
    tags,
    again_count: js_get_int(v, "again_count", 0),
    hard_count: js_get_int(v, "hard_count", 0),
    good_count: js_get_int(v, "good_count", 0),
    easy_count: js_get_int(v, "easy_count", 0),
    finished: js_get_bool(v, "finished", items.length() == 0),
  })
}

///|
fn activity_from_js(v : JsVal) -> Array[@types.DailyActivity] {
  let out : Array[@types.DailyActivity] = []
  let n = js_arr_len(v)
  for i = 0; i < n; i = i + 1 {
    let entry = js_arr_get(v, i)
    if js_is_obj(entry) {
      out.push({
        date: js_get_str(entry, "date", ""),
        count: js_get_int(entry, "count", 0),
      })
    }
  }
  out
}

///|
fn tag_summary_to_js(tag : @types.TagSummary) -> JsVal {
  let o = js_obj()
  js_set_str(o, "name", tag.name)
  js_set_int(o, "total", tag.total)
  js_set_int(o, "due", tag.due)
  js_set_int(o, "new_count", tag.new_count)
  o
}

///|
fn tag_summaries_to_js(tags : Array[@types.TagSummary]) -> JsVal {
  let arr = js_arr_new()
  for tag in tags {
    js_arr_push(arr, tag_summary_to_js(tag))
  }
  arr
}

///|
fn daily_activity_to_js(entry : @types.DailyActivity) -> JsVal {
  let o = js_obj()
  js_set_str(o, "date", entry.date)
  js_set_int(o, "count", entry.count)
  o
}

///|
fn choice_option_to_js(option : @types.ChoiceOption) -> JsVal {
  let o = js_obj()
  js_set_str(o, "content", option.content)
  js_set_bool(o, "correct", option.correct)
  js_set_str(o, "rating", option.rating.to_wire())
  o
}

///|
fn starter_card_to_js(card : @types.StarterCardInput) -> JsVal {
  let o = js_obj()
  js_set_str(o, "front", card.front)
  js_set_str(o, "back", card.back)
  js_set_str_arr(o, "tags", card.tags)
  o
}

///|
fn study_stats_to_js(stats : @sync.StudyStats) -> JsVal {
  let o = js_obj()
  js_set_int(o, "total_cards", stats.total_cards)
  js_set_int(o, "due_now", stats.due_now)
  js_set_int(o, "new_cards", stats.new_cards)
  js_set_int(o, "scheduled_cards", stats.scheduled_cards)
  js_set_int(o, "flagged_count", stats.flagged_count)
  js_set_int(o, "reviews_last_30_days", stats.reviews_last_30_days)
  let tags = js_arr_new()
  for tag in stats.tags {
    js_arr_push(tags, tag_summary_to_js(tag))
  }
  js_set_val(o, "tags", tags)
  let activity = js_arr_new()
  for entry in stats.daily_activity {
    js_arr_push(activity, daily_activity_to_js(entry))
  }
  js_set_val(o, "daily_activity", activity)
  let hardest = js_arr_new()
  for summary in stats.hardest_cards {
    let h = js_obj()
    js_set_str(h, "uuid", summary.uuid)
    js_set_str(h, "front", summary.front)
    js_set_str(h, "back", summary.back)
    js_set_opt_string(h, "context", summary.context)
    js_set_str_arr(h, "tags", summary.tags)
    js_set_double(h, "difficulty", summary.difficulty)
    js_set_int(h, "lapses", summary.lapses)
    js_set_int(h, "times_reviewed", summary.times_reviewed)
    match summary.last_rating {
      Some(rating) => js_set_str(h, "last_rating", rating.to_wire())
      None => js_set_val(h, "last_rating", js_null())
    }
    js_arr_push(hardest, h)
  }
  js_set_val(o, "hardest_cards", hardest)
  let flagged = js_arr_new()
  for summary in stats.flagged_cards {
    let f = js_obj()
    js_set_str(f, "uuid", summary.uuid)
    js_set_str(f, "front", summary.front)
    js_set_str(f, "back", summary.back)
    js_set_opt_string(f, "context", summary.context)
    js_set_str_arr(f, "tags", summary.tags)
    js_arr_push(flagged, f)
  }
  js_set_val(o, "flagged_cards", flagged)
  o
}

///|
#export_name("mc_normalize_tags")
pub fn mc_normalize_tags(tags : JsVal) -> JsVal {
  str_array_to_js(@types.normalize_tags(js_values_to_str_array(tags)))
}

///|
#export_name("mc_normalize_tags_csv")
pub fn mc_normalize_tags_csv(csv : String) -> JsVal {
  str_array_to_js(@types.normalize_tags_csv(csv))
}

///|
#export_name("mc_normalize_context")
pub fn mc_normalize_context(context : JsVal) -> JsVal {
  if js_is_nil(context) || !js_is_str(context) {
    return js_null()
  }
  match @types.normalize_context(Some(js_as_str(context))) {
    Some(s) => js_str_val(s)
    None => js_null()
  }
}

///|
#export_name("mc_card_bucket")
pub fn mc_card_bucket(card : JsVal, now_ms : Double) -> String {
  @types.card_bucket(card_from_js(card), now_ms.to_int64()).to_wire()
}

///|
#export_name("mc_parse_rating")
pub fn mc_parse_rating(input : String) -> JsVal {
  match @types.parse_rating_name(input) {
    Some(rating) => js_str_val(rating.to_wire())
    None => js_null()
  }
}

///|
#export_name("mc_fsrs_outcomes")
pub fn mc_fsrs_outcomes(card : JsVal, now_ms : Double) -> JsVal {
  cards_to_js(@fsrs.outcomes(card_from_js(card), now_ms.to_int64()))
}

///|
#export_name("mc_fsrs_rate")
pub fn mc_fsrs_rate(card : JsVal, rating : String, now_ms : Double) -> JsVal {
  let parsed = match @types.parse_rating_name(rating) {
    Some(r) => r
    None => @types.Again
  }
  card_to_js(
    @fsrs.apply_fsrs_rating(card_from_js(card), parsed, now_ms.to_int64()),
  )
}

///|
#export_name("mc_fsrs_preview_intervals")
pub fn mc_fsrs_preview_intervals(card : JsVal, now_ms : Double) -> JsVal {
  let intervals = @fsrs.preview_intervals(card_from_js(card), now_ms.to_int64())
  let o = js_obj()
  for key in ["Again", "Hard", "Good", "Easy"] {
    match intervals.get(key) {
      Some(value) => js_set_str(o, key, value)
      None => ()
    }
  }
  o
}

///|
#export_name("mc_fsrs_format_days")
pub fn mc_fsrs_format_days(days : Int32) -> String {
  @fsrs.format_days(days)
}

///|
#export_name("mc_starter_deck")
pub fn mc_starter_deck() -> JsVal {
  let arr = js_arr_new()
  for card in @starter.mexico_starter_cards() {
    js_arr_push(arr, starter_card_to_js(card))
  }
  arr
}

///|
#export_name("mc_choice_is_short")
pub fn mc_choice_is_short(text : String) -> Bool {
  @choices.is_short_answer(text)
}

///|
#export_name("mc_choice_build_options")
pub fn mc_choice_build_options(
  card : JsVal,
  pool : JsVal,
  reversed : Bool,
  seed : Double,
) -> JsVal {
  match
    @choices.build_choice_options(
      card_from_js(card),
      cards_from_js(pool),
      reversed,
      seed.to_int64(),
    ) {
    Some(options) => {
      let arr = js_arr_new()
      for option in options {
        js_arr_push(arr, choice_option_to_js(option))
      }
      arr
    }
    None => js_null()
  }
}

///|
#export_name("mc_practice_ready_count")
pub fn mc_practice_ready_count(
  cards : JsVal,
  config : JsVal,
  now_ms : Double,
) -> Int32 {
  @practice.ready_count(
    cards_from_js(cards),
    config_from_js(config),
    now_ms.to_int64(),
  )
}

///|
#export_name("mc_practice_select")
pub fn mc_practice_select(
  cards : JsVal,
  config : JsVal,
  now_ms : Double,
  ahead : Bool,
  seed : Double,
) -> JsVal {
  cards_to_js(
    @practice.select_practice_cards(
      cards_from_js(cards),
      config_from_js(config),
      now_ms.to_int64(),
      ahead,
      seed.to_int64(),
    ),
  )
}

///|
#export_name("mc_practice_build_session")
pub fn mc_practice_build_session(
  cards : JsVal,
  config : JsVal,
  now_ms : Double,
  ahead : Bool,
  seed : Double,
) -> JsVal {
  session_to_js(
    @practice.build_study_session(
      cards_from_js(cards),
      config_from_js(config),
      now_ms.to_int64(),
      ahead,
      seed.to_int64(),
    ),
  )
}

///|
fn empty_session() -> @practice.StudySession {
  {
    items: [],
    tags: [],
    again_count: 0,
    hard_count: 0,
    good_count: 0,
    easy_count: 0,
    finished: true,
  }
}

///|
#export_name("mc_practice_advance_session")
pub fn mc_practice_advance_session(session : JsVal, rating : String) -> JsVal {
  let parsed = match @types.parse_rating_name(rating) {
    Some(r) => r
    None => @types.Again
  }
  match session_from_js(session) {
    Some(s) => session_to_js(s.advance(parsed))
    None => session_to_js(empty_session())
  }
}

///|
#export_name("mc_search_filter_cards")
pub fn mc_search_filter_cards(
  cards : JsVal,
  query : String,
  now_ms : Double,
) -> JsVal {
  cards_to_js(
    @practice.filter_cards_search(
      cards_from_js(cards),
      query,
      now_ms.to_int64(),
    ),
  )
}

///|
#export_name("mc_compute_tag_summaries")
pub fn mc_compute_tag_summaries(
  cards : JsVal,
  now_ms : Double,
  sort_by_ready : Bool,
) -> JsVal {
  tag_summaries_to_js(
    @practice.compute_tag_summaries(
      cards_from_js(cards),
      now_ms.to_int64(),
      sort_by_ready~,
    ),
  )
}

///|
#export_name("mc_sync_apply_mutation")
pub fn mc_sync_apply_mutation(cards : JsVal, mutation : JsVal) -> JsVal {
  cards_to_js(
    @sync.apply_mutation(cards_from_js(cards), mutation_from_js(mutation)),
  )
}

///|
#export_name("mc_sync_replay_pending")
pub fn mc_sync_replay_pending(
  cards : JsVal,
  mutations : JsVal,
  reviews : JsVal,
  fallback_now_ms : Double,
) -> JsVal {
  cards_to_js(
    @sync.replay_pending_changes(
      cards_from_js(cards),
      mutations_from_js(mutations),
      reviews_from_js(reviews),
      @fsrs.apply_fsrs_rating,
      fallback_now_ms.to_int64(),
    ),
  )
}

///|
#export_name("mc_sync_reconcile")
pub fn mc_sync_reconcile(
  server_cards : JsVal,
  sent_mutation_ids : JsVal,
  sent_review_ids : JsVal,
  all_pending_mutations : JsVal,
  all_pending_reviews : JsVal,
  fallback_now_ms : Double,
) -> JsVal {
  let (cards, remaining_mutations, remaining_reviews) = @sync.reconcile_sync(
    cards_from_js(server_cards),
    js_values_to_str_array(sent_mutation_ids),
    js_values_to_str_array(sent_review_ids),
    mutations_from_js(all_pending_mutations),
    reviews_from_js(all_pending_reviews),
    @fsrs.apply_fsrs_rating,
    fallback_now_ms.to_int64(),
  )
  let o = js_obj()
  js_set_val(o, "cards", cards_to_js(cards))
  js_set_val(o, "remaining_mutations", mutations_to_js(remaining_mutations))
  js_set_val(o, "remaining_reviews", reviews_to_js(remaining_reviews))
  o
}

///|
#export_name("mc_compute_study_stats")
pub fn mc_compute_study_stats(
  cards : JsVal,
  activity : JsVal,
  now_ms : Double,
) -> JsVal {
  study_stats_to_js(
    @sync.compute_study_stats(
      cards_from_js(cards),
      activity_from_js(activity),
      now_ms.to_int64(),
    ),
  )
}

///|
#export_name("mc_validate_server_url")
pub fn mc_validate_server_url(input : String) -> JsVal {
  match @sync.validate_server_url(input) {
    Some(url) => js_str_val(url)
    None => js_null()
  }
}

///|
#export_name("mc_build_mcp_config")
pub fn mc_build_mcp_config(base_url : String, token : String) -> String {
  @sync.build_mcp_config(base_url, token)
}

///|
#export_name("mc_format_clipboard_card")
pub fn mc_format_clipboard_card(card : JsVal) -> String {
  @sync.format_clipboard_card(card_from_js(card))
}

///|
fn md_inlines_to_js(nodes : Array[@markdown.InlineNode]) -> JsVal {
  let arr = js_arr_new()
  for node in nodes {
    js_arr_push(arr, md_inline_to_js(node))
  }
  arr
}

///|
fn md_inline_rows_to_js(rows : Array[Array[@markdown.InlineNode]]) -> JsVal {
  let arr = js_arr_new()
  for row in rows {
    js_arr_push(arr, md_inlines_to_js(row))
  }
  arr
}

///|
fn md_table_rows_to_js(
  rows : Array[Array[Array[@markdown.InlineNode]]],
) -> JsVal {
  let arr = js_arr_new()
  for row in rows {
    js_arr_push(arr, md_inline_rows_to_js(row))
  }
  arr
}

///|
fn md_inline_to_js(node : @markdown.InlineNode) -> JsVal {
  let o = js_obj()
  match node {
    @markdown.Text(text) => {
      js_set_str(o, "type", "text")
      js_set_str(o, "text", text)
    }
    @markdown.Strong(children) => {
      js_set_str(o, "type", "strong")
      js_set_val(o, "children", md_inlines_to_js(children))
    }
    @markdown.Em(children) => {
      js_set_str(o, "type", "em")
      js_set_val(o, "children", md_inlines_to_js(children))
    }
    @markdown.Strike(children) => {
      js_set_str(o, "type", "strike")
      js_set_val(o, "children", md_inlines_to_js(children))
    }
    @markdown.Code(code) => {
      js_set_str(o, "type", "code")
      js_set_str(o, "code", code)
    }
    @markdown.Link(label~, url~) => {
      js_set_str(o, "type", "link")
      js_set_str(o, "url", url)
      js_set_val(o, "children", md_inlines_to_js(label))
    }
    @markdown.Image(alt~, url~) => {
      js_set_str(o, "type", "image")
      js_set_str(o, "alt", alt)
      js_set_str(o, "url", url)
    }
    @markdown.LineBreak => js_set_str(o, "type", "line_break")
  }
  o
}

///|
fn md_blocks_to_js(blocks : Array[@markdown.BlockNode]) -> JsVal {
  let arr = js_arr_new()
  for block in blocks {
    js_arr_push(arr, md_block_to_js(block))
  }
  arr
}

///|
fn md_block_to_js(block : @markdown.BlockNode) -> JsVal {
  let o = js_obj()
  match block {
    @markdown.Paragraph(children) => {
      js_set_str(o, "type", "paragraph")
      js_set_val(o, "children", md_inlines_to_js(children))
    }
    @markdown.Heading(level~, children~) => {
      js_set_str(o, "type", "heading")
      js_set_int(o, "level", level)
      js_set_val(o, "children", md_inlines_to_js(children))
    }
    @markdown.CodeBlock(lang~, code~) => {
      js_set_str(o, "type", "code_block")
      js_set_opt_string(o, "lang", lang)
      js_set_str(o, "code", code)
    }
    @markdown.Blockquote(blocks) => {
      js_set_str(o, "type", "blockquote")
      js_set_val(o, "blocks", md_blocks_to_js(blocks))
    }
    @markdown.BulletList(items) => {
      js_set_str(o, "type", "bullet_list")
      js_set_val(o, "items", md_inline_rows_to_js(items))
    }
    @markdown.OrderedList(start~, items~) => {
      js_set_str(o, "type", "ordered_list")
      js_set_int(o, "start", start)
      js_set_val(o, "items", md_inline_rows_to_js(items))
    }
    @markdown.Table(headers~, rows~) => {
      js_set_str(o, "type", "table")
      js_set_val(o, "headers", md_inline_rows_to_js(headers))
      js_set_val(o, "rows", md_table_rows_to_js(rows))
    }
    @markdown.HorizontalRule => js_set_str(o, "type", "hr")
  }
  o
}

///|
#export_name("mc_parse_markdown")
pub fn mc_parse_markdown(input : String) -> JsVal {
  let doc = @markdown.parse_markdown(input)
  let o = js_obj()
  js_set_val(o, "blocks", md_blocks_to_js(doc.blocks))
  o
}

///|
#export_name("mc_sanitize_url")
pub fn mc_sanitize_url(raw : String) -> JsVal {
  match @markdown.sanitize_url(raw) {
    Some(url) => js_str_val(url)
    None => js_null()
  }
}

///|
fn draft_from_js(v : JsVal) -> @client_store.CardDraft {
  let o = if js_is_obj(v) { v } else { js_obj() }
  {
    uuid: js_get_str(o, "uuid", ""),
    front: js_get_str(o, "front", ""),
    back: js_get_str(o, "back", ""),
    tags: js_get_str_arr(o, "tags"),
    context: js_get_opt_string(o, "context"),
    flagged: js_get_bool(o, "flagged", false),
  }
}

///|
fn coord_from_js(v : JsVal) -> @client_store.SyncCoordinator {
  let o = if js_is_obj(v) { v } else { js_obj() }
  {
    in_flight: js_get_bool(o, "in_flight", false),
    sync_again: js_get_bool(o, "sync_again", false),
    fresh_requested: js_get_bool(o, "fresh_requested", false),
  }
}

///|
fn coord_to_js(coord : @client_store.SyncCoordinator) -> JsVal {
  let o = js_obj()
  js_set_bool(o, "in_flight", coord.in_flight)
  js_set_bool(o, "sync_again", coord.sync_again)
  js_set_bool(o, "fresh_requested", coord.fresh_requested)
  o
}

///|
#export_name("mc_store_build_create_card")
pub fn mc_store_build_create_card(
  draft : JsVal,
  mutation_id : String,
  now_iso : String,
) -> JsVal {
  let o = js_obj()
  match
    @client_store.build_create_card_op(
      draft_from_js(draft),
      mutation_id,
      now_iso,
    ) {
    Ok((card, mutation)) => {
      js_set_bool(o, "ok", true)
      js_set_val(o, "card", card_to_js(card))
      js_set_val(o, "mutation", mutation_to_js(mutation))
    }
    Err(error) => {
      js_set_bool(o, "ok", false)
      js_set_str(o, "error", error)
    }
  }
  o
}

///|
#export_name("mc_store_build_update_card")
pub fn mc_store_build_update_card(
  previous : JsVal,
  draft : JsVal,
  mutation_id : String,
  now_iso : String,
) -> JsVal {
  let o = js_obj()
  match
    @client_store.build_update_card_op(
      card_from_js(previous),
      draft_from_js(draft),
      mutation_id,
      now_iso,
    ) {
    Ok(Some((card, mutation))) => {
      js_set_bool(o, "ok", true)
      js_set_bool(o, "changed", true)
      js_set_val(o, "card", card_to_js(card))
      js_set_val(o, "mutation", mutation_to_js(mutation))
    }
    Ok(None) => {
      js_set_bool(o, "ok", true)
      js_set_bool(o, "changed", false)
    }
    Err(error) => {
      js_set_bool(o, "ok", false)
      js_set_str(o, "error", error)
    }
  }
  o
}

///|
#export_name("mc_store_build_delete_cards")
pub fn mc_store_build_delete_cards(
  cards : JsVal,
  uuids : JsVal,
  mutation_ids : JsVal,
  now_iso : String,
) -> JsVal {
  let (remaining, mutations) = @client_store.build_delete_cards_ops(
    cards_from_js(cards),
    js_values_to_str_array(uuids),
    js_values_to_str_array(mutation_ids),
    now_iso,
  )
  let o = js_obj()
  js_set_val(o, "cards", cards_to_js(remaining))
  js_set_val(o, "mutations", mutations_to_js(mutations))
  o
}

///|
#export_name("mc_store_build_rate_card")
pub fn mc_store_build_rate_card(
  card : JsVal,
  rating : String,
  mode : String,
  review_id : String,
  now_ms : Double,
) -> JsVal {
  let parsed_rating = match @types.parse_rating_name(rating) {
    Some(r) => r
    None => @types.Again
  }
  let parsed_mode = @types.parse_review_mode(mode)
  let (updated, review) = @client_store.build_rate_card_op(
    card_from_js(card),
    parsed_rating,
    parsed_mode,
    review_id,
    now_ms.to_int64(),
  )
  let o = js_obj()
  js_set_val(o, "card", card_to_js(updated))
  js_set_val(o, "review", review_to_js(review))
  o
}

///|
#export_name("mc_store_sync_request")
pub fn mc_store_sync_request(coord : JsVal, fresh : Bool) -> JsVal {
  let decision = @client_store.SyncCoordinator::request_sync(
    coord_from_js(coord),
    fresh,
  )
  let o = js_obj()
  match decision {
    @client_store.StartNow(next) => {
      js_set_str(o, "action", "start_now")
      js_set_val(o, "state", coord_to_js(next))
    }
    @client_store.WaitInFlight(next) => {
      js_set_str(o, "action", "wait_in_flight")
      js_set_val(o, "state", coord_to_js(next))
    }
  }
  o
}

///|
#export_name("mc_store_sync_finish")
pub fn mc_store_sync_finish(
  coord : JsVal,
  online : Bool,
  pending_count : Int32,
) -> JsVal {
  let decision = @client_store.SyncCoordinator::finish_sync(
    coord_from_js(coord),
    online,
    pending_count,
  )
  let o = js_obj()
  match decision {
    @client_store.Done(next) => {
      js_set_str(o, "action", "done")
      js_set_val(o, "state", coord_to_js(next))
    }
    @client_store.RunAgain(next) => {
      js_set_str(o, "action", "run_again")
      js_set_val(o, "state", coord_to_js(next))
    }
  }
  o
}

///|
#export_name("mc_store_check_server_switch")
pub fn mc_store_check_server_switch(
  current_server : String,
  target_server_raw : String,
  pending_count : Int32,
) -> JsVal {
  let o = js_obj()
  match
    @client_store.check_server_switch(
      current_server, target_server_raw, pending_count,
    ) {
    Ok(url) => {
      js_set_bool(o, "ok", true)
      js_set_str(o, "url", url)
    }
    Err(error) => {
      js_set_bool(o, "ok", false)
      js_set_str(o, "error", error)
    }
  }
  o
}

///|
#export_name("mc_store_check_account_switch")
pub fn mc_store_check_account_switch(
  current_username : JsVal,
  incoming_username : String,
  pending_count : Int32,
) -> JsVal {
  let current : String? = if js_is_str(current_username) {
    Some(js_as_str(current_username))
  } else {
    None
  }
  let o = js_obj()
  match
    @client_store.check_account_switch(
      current, incoming_username, pending_count,
    ) {
    Ok(clear_cache) => {
      js_set_bool(o, "ok", true)
      js_set_bool(o, "clear_cache", clear_cache)
    }
    Err(error) => {
      js_set_bool(o, "ok", false)
      js_set_str(o, "error", error)
    }
  }
  o
}

///|
#export_name("mc_store_check_chat_precondition")
pub fn mc_store_check_chat_precondition(
  online : Bool,
  signed_in : Bool,
  pending_count : Int32,
  last_sync_error : JsVal,
) -> JsVal {
  let last_error : String? = if js_is_str(last_sync_error) {
    Some(js_as_str(last_sync_error))
  } else {
    None
  }
  let o = js_obj()
  match
    @client_store.check_chat_precondition(
      online, signed_in, pending_count, last_error,
    ) {
    @client_store.Proceed => js_set_str(o, "status", "proceed")
    @client_store.NeedsSync => js_set_str(o, "status", "needs_sync")
    @client_store.BlockedOffline => js_set_str(o, "status", "blocked_offline")
    @client_store.BlockedError(message) => {
      js_set_str(o, "status", "blocked_error")
      js_set_str(o, "error", message)
    }
  }
  o
}

///|
#export_name("mc_store_api_endpoint")
pub fn mc_store_api_endpoint(name : String, param : JsVal) -> JsVal {
  let param_text = if js_is_str(param) { js_as_str(param) } else { "" }
  match @client_store.api_endpoint(name, param=param_text) {
    Some(spec) => {
      let o = js_obj()
      js_set_str(o, "http_method", spec.http_method)
      js_set_str(o, "path", spec.path)
      js_set_int(o, "timeout_sec", spec.timeout_sec)
      js_set_bool(o, "expect_auth", spec.expect_auth)
      o
    }
    None => js_null()
  }
}

///|
#export_name("mc_store_map_http_error")
pub fn mc_store_map_http_error(
  path : String,
  status : Int32,
  error_field : JsVal,
) -> JsVal {
  let error_text : String? = if js_is_str(error_field) {
    Some(js_as_str(error_field))
  } else {
    None
  }
  let mapped = @client_store.map_http_error(path, status, error_text)
  let o = js_obj()
  match mapped {
    @client_store.Unauthorized(message) => {
      js_set_str(o, "kind", "unauthorized")
      js_set_str(o, "message", message)
    }
    @client_store.ServerError(code, message) => {
      js_set_str(o, "kind", "server_error")
      js_set_int(o, "status", code)
      js_set_str(o, "message", message)
    }
    @client_store.InvalidResponse(message) => {
      js_set_str(o, "kind", "invalid_response")
      js_set_str(o, "message", message)
    }
  }
  o
}
