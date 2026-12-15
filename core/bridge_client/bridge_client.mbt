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
