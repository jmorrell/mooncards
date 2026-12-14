///|
test "iso8601 parse and format roundtrip" {
  let iso = "2026-08-01T23:58:00.000Z"
  let ms = parse_iso8601_ms(iso)
  assert_true(ms is Some(_))
  let val = ms.unwrap()
  assert_eq(format_iso8601_ms(val), iso)
  assert_eq(format_date_ymd(val), "2026-08-01")
  // 3 minutes later crosses UTC midnight to 2026-08-02
  let later = val + 180_000L
  assert_eq(format_iso8601_ms(later), "2026-08-02T00:01:00.000Z")
  assert_eq(utc_day_number(later) - utc_day_number(val), 1L)
  // Without fractional seconds
  assert_eq(parse_iso8601_ms("2026-08-01T23:58:00Z"), Some(val))
  // Invalid date
  assert_eq(parse_iso8601_ms("not a date"), None)
  assert_eq(parse_iso8601_ms("2026-02-30T00:00:00Z"), None)
  // Leap year check
  assert_true(parse_iso8601_ms("2024-02-29T12:34:56.789Z") is Some(_))
  assert_eq(parse_iso8601_ms("2025-02-29T12:34:56.789Z"), None)
}

///|
test "tag normalization and buckets" {
  assert_eq(
    normalize_tags(["##Food", " #SLANG ", "food", "#", ""]),
    ["food", "slang"],
  )
  assert_eq(normalize_tags_csv("Spanish, #food, spanish"), ["food", "spanish"])
  assert_eq(normalize_context(Some("  ")), None)
  assert_eq(normalize_context(Some("  Mexican dialect  ")), Some("Mexican dialect"))
  let start_ms = parse_iso8601_ms("2026-08-01T23:58:00.000Z").unwrap()
  let card = CardRecord::new_blank(
    "u1",
    "Ahorita",
    "Right now",
    ["slang"],
    "2026-08-01T23:58:00.000Z",
  )
  assert_eq(card_bucket(card, start_ms), New)
  let invalid_due = { ..card, next_due: Some("not a date") }
  assert_eq(card_bucket(invalid_due, start_ms), New)
  let exact_due = { ..card, next_due: Some("2026-08-01T23:58:00Z") }
  assert_eq(card_bucket(exact_due, start_ms), Due)
  assert_eq(card_bucket(exact_due, start_ms - 1000L), Scheduled)
}

///|
test "card json roundtrip" {
  let card = CardRecord::new_blank(
    "card-1",
    "¿Qué onda?",
    "What's up?",
    ["#Spanish", "mexico"],
    "2026-12-08T12:00:00.000Z",
    context=Some("Casual greeting"),
    flagged=true,
  )
  let raw = card.to_wire_json().stringify()
  let parsed = @json.parse(raw)
  let decoded = card_record_from_json(parsed)
  assert_eq(decoded, Some(card))
}
