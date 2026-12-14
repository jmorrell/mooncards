///|
fn scheduled_days_of(cards : Array[@types.CardRecord]) -> Array[Int32] {
  let out : Array[Int32] = []
  for c in cards {
    out.push(c.scheduled_days)
  }
  out
}

///|
fn assert_close(actual : Double, expected : Double, eps : Double) -> Unit raise {
  let diff = if actual > expected {
    actual - expected
  } else {
    expected - actual
  }
  if diff > eps {
    fail("expected \{expected}, got \{actual} (diff \{diff} > \{eps})")
  }
}

///|
test "fsrs-5 golden vector" {
  let start = @types.parse_iso8601_ms("2026-08-01T23:58:00.000Z").unwrap()
  let day = @types.MS_PER_DAY
  let card = @types.CardRecord::new_blank(
    "golden",
    "front",
    "back",
    [],
    "2026-08-01T23:58:00.000Z",
  )
  // Step 0: offset 0d, Good
  let step0 = outcomes(card, start)
  assert_eq(scheduled_days_of(step0), [1, 2, 3, 16])
  let c0 = apply_fsrs_rating(card, @types.Good, start)
  assert_eq(c0.scheduled_days, 3)
  assert_close(c0.stability, 3.173, 1.0e-7)
  assert_close(c0.difficulty, 5.28243442, 1.0e-8)
  // Step 1: offset 3d, Again
  let t1 = start + 3L * day
  let step1 = outcomes(c0, t1)
  assert_eq(scheduled_days_of(step1), [1, 5, 11, 26])
  let c1 = apply_fsrs_rating(c0, @types.Again, t1)
  assert_eq(c1.scheduled_days, 1)
  assert_close(c1.stability, 1.05556109, 1.0e-8)
  assert_close(c1.difficulty, 6.79693258, 1.0e-8)
  // Step 2: offset 3d, Hard
  let step2 = outcomes(c1, t1)
  assert_eq(scheduled_days_of(step2), [1, 2, 3, 4])
  let c2 = apply_fsrs_rating(c1, @types.Hard, t1)
  assert_eq(c2.scheduled_days, 2)
  assert_close(c2.stability, 1.05556109, 1.0e-8)
  assert_close(c2.difficulty, 7.29785961, 1.0e-8)
  // Step 3: offset 6d, Easy
  let t3 = start + 6L * day
  let step3 = outcomes(c2, t3)
  assert_eq(scheduled_days_of(step3), [1, 2, 6, 15])
  let c3 = apply_fsrs_rating(c2, @types.Easy, t3)
  assert_eq(c3.scheduled_days, 15)
  assert_close(c3.stability, 15.12159898, 1.0e-8)
  assert_close(c3.difficulty, 6.8426718, 1.0e-8)
  // Step 4: offset 26d, Good
  let t4 = start + 26L * day
  let step4 = outcomes(c3, t4)
  assert_eq(scheduled_days_of(step4), [3, 22, 44, 103])
  let c4 = apply_fsrs_rating(c3, @types.Good, t4)
  assert_eq(c4.scheduled_days, 44)
  assert_close(c4.stability, 44.45302796, 1.0e-8)
  assert_close(c4.difficulty, 6.82602822, 1.0e-8)
  assert_eq(c4.next_due, Some("2026-10-10T23:58:00.000Z"))
}

///|
test "fsrs UTC midnight boundary increments elapsed days and lapses" {
  let start = @types.parse_iso8601_ms("2026-08-01T23:58:00.000Z").unwrap()
  let card = @types.CardRecord::new_blank(
    "midnight",
    "front",
    "back",
    [],
    "2026-08-01T23:58:00.000Z",
  )
  let learned = apply_fsrs_rating(card, @types.Good, start)
  // 3 minutes later crosses UTC midnight into 2026-08-02.
  let after_midnight = start + 180_000L
  let again = apply_fsrs_rating(learned, @types.Again, after_midnight)
  assert_eq(again.elapsed_days, 1)
  assert_eq(again.lapses, 1)
  assert_eq(again.scheduled_days, 1)
  assert_eq(again.next_due, Some("2026-08-03T00:01:00.000Z"))
}

///|
test "fsrs previews and format_days" {
  let start = @types.parse_iso8601_ms("2026-08-01T23:58:00.000Z").unwrap()
  let card = @types.CardRecord::new_blank(
    "preview",
    "front",
    "back",
    [],
    "2026-08-01T23:58:00.000Z",
  )
  let previews = preview_intervals(card, start)
  assert_eq(previews.get("Again"), Some("1d"))
  assert_eq(previews.get("Hard"), Some("2d"))
  assert_eq(previews.get("Good"), Some("3d"))
  assert_eq(previews.get("Easy"), Some("16d"))
  assert_eq(format_days(1), "1d")
  assert_eq(format_days(29), "29d")
  assert_eq(format_days(30), "1mo")
  assert_eq(format_days(45), "2mo")
  assert_eq(format_days(365), "1y")
  assert_eq(format_days(548), "1.5y")
}
