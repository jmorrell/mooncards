///|
#derive(Eq, Debug)
pub(all) struct CardDraft {
  uuid : String
  front : String
  back : String
  tags : Array[String]
  context : String?
  flagged : Bool
}

///|
fn validate_draft(draft : CardDraft) -> Result[(String, String), String] {
  let front = draft.front.trim().to_owned()
  let back = draft.back.trim().to_owned()
  if front.length() == 0 || back.length() == 0 {
    return Err("Both front and back are required.")
  }
  Ok((front, back))
}

///|
fn normalize_sorted_tags(raw : Array[String]) -> Array[String] {
  let out = @types.normalize_tags(raw)
  out.sort_by(fn(a, b) { a.lexical_compare(b) })
  out
}

///|
fn string_arrays_equal(left : Array[String], right : Array[String]) -> Bool {
  if left.length() != right.length() {
    return false
  }
  for i = 0; i < left.length(); i = i + 1 {
    if left[i] != right[i] {
      return false
    }
  }
  true
}

///|
pub fn build_create_card_op(
  draft : CardDraft,
  mutation_id : String,
  now_iso : String,
) -> Result[(@types.CardRecord, @types.PendingMutation), String] {
  let (front, back) = match validate_draft(draft) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let normalized_context = @types.normalize_context(draft.context)
  let tags = normalize_sorted_tags(draft.tags)
  let blank = @types.CardRecord::new_blank(
    draft.uuid,
    front,
    back,
    tags,
    now_iso,
    context=normalized_context,
    flagged=draft.flagged,
  )
  let card = { ..blank, tags: tags.copy(), }
  let context_patch = match draft.context {
    None => @types.Omit
    Some(_) =>
      match normalized_context {
        Some(clean) => @types.Set(clean)
        None => @types.Clear
      }
  }
  let mutation : @types.PendingMutation = {
    id: mutation_id,
    kind: Create,
    card_uuid: card.uuid,
    front: Some(card.front),
    back: Some(card.back),
    tags: Some(card.tags.copy()),
    context: context_patch,
    flagged: Some(card.flagged),
    timestamp: now_iso,
  }
  Ok((card, mutation))
}

///|
pub fn build_update_card_op(
  previous : @types.CardRecord,
  draft : CardDraft,
  mutation_id : String,
  now_iso : String,
) -> Result[(@types.CardRecord, @types.PendingMutation)?, String] {
  let (front, back) = match validate_draft(draft) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let tags = normalize_sorted_tags(draft.tags)
  let previous_tags = normalize_sorted_tags(previous.tags)
  let next_context = @types.normalize_context(draft.context)
  let previous_context = @types.normalize_context(previous.context)

  let front_patch = if front != previous.front { Some(front) } else { None }
  let back_patch = if back != previous.back { Some(back) } else { None }
  let tags_changed = !string_arrays_equal(tags, previous_tags)
  let tags_patch = if tags_changed { Some(tags.copy()) } else { None }
  let context_patch = if next_context == previous_context {
    @types.Omit
  } else {
    match next_context {
      Some(clean) => @types.Set(clean)
      None => @types.Clear
    }
  }
  let flagged_patch = if draft.flagged != previous.flagged {
    Some(draft.flagged)
  } else {
    None
  }

  let mut changed = false
  match front_patch {
    Some(_) => changed = true
    None => ()
  }
  match back_patch {
    Some(_) => changed = true
    None => ()
  }
  match tags_patch {
    Some(_) => changed = true
    None => ()
  }
  match context_patch {
    Omit => ()
    _ => changed = true
  }
  match flagged_patch {
    Some(_) => changed = true
    None => ()
  }
  if !changed {
    return Ok(None)
  }

  let mutation : @types.PendingMutation = {
    id: mutation_id,
    kind: Update,
    card_uuid: previous.uuid,
    front: front_patch,
    back: back_patch,
    tags: tags_patch,
    context: context_patch,
    flagged: flagged_patch,
    timestamp: now_iso,
  }
  let updated_context = match context_patch {
    Omit => previous.context
    Clear => None
    Set(clean) => Some(clean)
  }
  let updated_tags = if tags_changed { tags } else { previous.tags }
  let updated : @types.CardRecord = {
    ..previous,
    front,
    back,
    tags: updated_tags,
    context: updated_context,
    flagged: draft.flagged,
    updated_at: now_iso,
  }
  Ok(Some((updated, mutation)))
}

///|
pub fn build_delete_cards_ops(
  cards : Array[@types.CardRecord],
  uuids : Array[String],
  mutation_ids : Array[String],
  now_iso : String,
) -> (Array[@types.CardRecord], Array[@types.PendingMutation]) {
  let remaining : Array[@types.CardRecord] = []
  for card in cards {
    if !uuids.contains(card.uuid) {
      remaining.push(card)
    }
  }
  let mutations : Array[@types.PendingMutation] = []
  let handled : Map[String, Bool] = Map([])
  for i = 0; i < uuids.length(); i = i + 1 {
    let uuid = uuids[i]
    if !handled.contains(uuid) {
      handled.set(uuid, true)
      let mut exists = false
      for card in cards {
        if card.uuid == uuid {
          exists = true
        }
      }
      if exists {
        let mutation_id = if i < mutation_ids.length() {
          mutation_ids[i]
        } else {
          ""
        }
        mutations.push({
          id: mutation_id,
          kind: Delete,
          card_uuid: uuid,
          front: None,
          back: None,
          tags: None,
          context: Omit,
          flagged: None,
          timestamp: now_iso,
        })
      }
    }
  }
  (remaining, mutations)
}

///|
pub fn build_rate_card_op(
  card : @types.CardRecord,
  rating : @types.Rating,
  mode : @types.ReviewMode,
  review_id : String,
  now_ms : Int64,
) -> (@types.CardRecord, @types.PendingReview) {
  let updated = @fsrs.apply_fsrs_rating(card, rating, now_ms)
  let review : @types.PendingReview = {
    client_review_id: review_id,
    card_uuid: card.uuid,
    rating,
    mode,
    reviewed_at: @types.format_iso8601_ms(now_ms),
  }
  (updated, review)
}

///|
#derive(Eq, Debug)
pub(all) struct SyncCoordinator {
  in_flight : Bool
  sync_again : Bool
  fresh_requested : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum SyncStartDecision {
  StartNow(SyncCoordinator)
  WaitInFlight(SyncCoordinator)
}

///|
#derive(Eq, Debug)
pub(all) enum SyncFinishDecision {
  Done(SyncCoordinator)
  RunAgain(SyncCoordinator)
}

///|
pub fn SyncCoordinator::idle() -> SyncCoordinator {
  { in_flight: false, sync_again: false, fresh_requested: false, }
}

///|
pub fn SyncCoordinator::request_sync(
  self : SyncCoordinator,
  fresh : Bool,
) -> SyncStartDecision {
  if self.in_flight {
    WaitInFlight({
      in_flight: true,
      sync_again: true,
      fresh_requested: self.fresh_requested || fresh,
    })
  } else {
    StartNow({ in_flight: true, sync_again: false, fresh_requested: fresh, })
  }
}

///|
pub fn SyncCoordinator::finish_sync(
  self : SyncCoordinator,
  online : Bool,
  pending_count : Int32,
) -> SyncFinishDecision {
  if online && (self.sync_again || self.fresh_requested || pending_count > 0) {
    RunAgain({ in_flight: true, sync_again: false, fresh_requested: false, })
  } else {
    Done(SyncCoordinator::idle())
  }
}

///|
pub fn check_server_switch(
  current_server : String,
  target_server_raw : String,
  pending_count : Int32,
) -> Result[String, String] {
  let target = match @sync.validate_server_url(target_server_raw) {
    Some(clean) => clean
    None => return Err("Enter an HTTPS server URL, or a local development URL.")
  }
  let current = match @sync.validate_server_url(current_server) {
    Some(clean) => clean
    None => current_server
  }
  if target != current && pending_count > 0 {
    return Err(
      "Sign in to your previous server to sync queued changes before switching servers.",
    )
  }
  Ok(target)
}

///|
pub fn check_account_switch(
  current_username : String?,
  incoming_username : String,
  pending_count : Int32,
) -> Result[Bool, String] {
  match current_username {
    None => Ok(false)
    Some(owner) =>
      if owner == incoming_username {
        Ok(false)
      } else if pending_count == 0 {
        Ok(true)
      } else {
        Err("Sign in as \{owner} to sync pending changes first.")
      }
  }
}

///|
#derive(Eq, Debug)
pub(all) enum ChatGuardResult {
  Proceed
  NeedsSync
  BlockedOffline
  BlockedError(String)
}

///|
pub fn check_chat_precondition(
  online : Bool,
  signed_in : Bool,
  pending_count : Int32,
  last_sync_error : String?,
) -> ChatGuardResult {
  if !online {
    return BlockedOffline
  }
  if !signed_in {
    return BlockedError("Your session expired. Sign in to sync your changes.")
  }
  if pending_count > 0 {
    match last_sync_error {
      Some(error) => BlockedError(error)
      None => NeedsSync
    }
  } else {
    Proceed
  }
}
