///|
fn test_card(uuid : String, front : String, back : String) -> @types.CardRecord {
  @types.CardRecord::new_blank(
    uuid,
    front,
    back,
    ["food"],
    "2026-12-08T12:00:00.000Z",
  )
}

///|
test "short answer eligibility" {
  assert_true(is_short_answer("La cuenta, por favor"))
  assert_true(is_short_answer("  Right now  "))
  assert_false(is_short_answer("  "))
  assert_false(is_short_answer(""))
  assert_false(is_short_answer("Line 1\nLine 2"))
  assert_false(is_short_answer("x".repeat(100)))
  assert_true(is_short_answer("x".repeat(80)))
  assert_false(is_short_answer("x".repeat(81)))
  // Surrogate pairs count as two UTF-16 code units each.
  assert_false(is_short_answer("😀".repeat(41)))
  assert_true(is_short_answer("😀".repeat(40)))
  assert_true(
    is_short_answer("![image](https://example.com/" + "x".repeat(100) + ")"),
  )
  assert_true(is_short_answer("![](https://example.com/x)"))
  assert_true(is_lone_markdown_image("![](https://example.com/x)"))
  assert_false(is_lone_markdown_image("![image]()"))
  assert_false(is_lone_markdown_image("![image](has space)"))
  assert_false(is_lone_markdown_image("![image](url) trailing"))
  assert_false(is_lone_markdown_image("before ![image](url)"))
  assert_false(is_lone_markdown_image("![a]b](url)"))
  assert_false(is_lone_markdown_image("![image](a)b)"))
  // Malformed image syntax only matters for answers longer than 80 units.
  assert_false(is_short_answer("![" + "x".repeat(100) + "]()"))
  assert_false(is_short_answer("![" + "x".repeat(100) + "](has space)"))
}

///|
test "normalization collapses whitespace and lowercases" {
  assert_eq(normalize_key("  RIGHT   now  "), "right now")
  assert_eq(normalize_key("Today\t  Morning"), "today morning")
  assert_eq(normalize_key("  Mañana  "), "mañana")
}

///|
test "builds four unique options with one correct answer" {
  let pool = [
    test_card("1", "La cuenta", "The check"),
    test_card("2", "Con todo", "With everything"),
    test_card("3", "Para llevar", "To go"),
    test_card("4", "Sin cebolla", "Without onion"),
  ]
  let opts = build_choice_options(pool[0], pool, false, 42L).unwrap()
  assert_eq(opts.length(), 4)
  let mut correct_count = 0
  let contents : Array[String] = []
  for opt in opts {
    contents.push(opt.content)
    if opt.correct {
      correct_count = correct_count + 1
      assert_eq(opt.content, "The check")
      assert_eq(opt.rating, Hard)
    } else {
      assert_eq(opt.rating, Again)
    }
  }
  assert_eq(correct_count, 1)
  let unique : Map[String, Bool] = Map([])
  for content in contents {
    unique.set(content, true)
  }
  assert_eq(unique.length(), 4)
}

///|
test "returns null when pool has fewer than three distinct distractors" {
  let pool = [test_card("1", "A", "One"), test_card("2", "B", "Two")]
  assert_eq(build_choice_options(pool[0], pool, false, 1L), None)
}

///|
test "dedupes whitespace and case variants and excludes non-short answers" {
  let blank = test_card("0", "Ahorita", "Right now")
  let pool = [
    test_card("1", "Una", " RIGHT   now"),
    test_card("2", "Dos", "Today"),
    test_card("3", "Tres", "Today  "),
    test_card("4", "Cuatro", "Later"),
    test_card("5", "Cinco", "Too\nlong"),
  ]
  // Only "Today" and "Later" are distinct valid distractors (Right now matches
  // the correct answer ignoring case and whitespace).
  assert_eq(build_choice_options(blank, pool, false, 7L), None)
  pool.push(test_card("6", "Seis", "Mañana"))
  pool.push(test_card("7", "Siete", "Tomorrow"))
  let choices = build_choice_options(blank, pool, false, 7L).unwrap()
  assert_eq(choices.length(), 4)
  let correct = choices.filter(fn(o) { o.correct })
  assert_eq(correct.length(), 1)
  assert_eq(correct[0].content, "Right now")
  assert_eq(correct[0].rating, Hard)
  let wrong = choices.filter(fn(o) { !o.correct })
  assert_eq(wrong.length(), 3)
  for opt in wrong {
    assert_eq(opt.rating, Again)
  }
  let contents : Array[String] = choices.map(fn(o) { o.content })
  assert_true(contents.contains("Today"))
  assert_true(contents.contains("Later"))
  // Either "Mañana" or "Tomorrow" is valid as the third distractor.
  assert_true(contents.contains("Mañana") || contents.contains("Tomorrow"))
}

///|
test "reversed mode uses front as answer" {
  let blank = test_card("0", "Ahorita", "Right now")
  let pool = [
    blank,
    test_card("1", "Una", "Today"),
    test_card("2", "Dos", "Later"),
    test_card("3", "Tres", "Tomorrow"),
  ]
  let reverse = build_choice_options(blank, pool, true, 9L).unwrap()
  let correct = reverse.filter(fn(o) { o.correct })
  assert_eq(correct.length(), 1)
  assert_eq(correct[0].content, "Ahorita")
  let wrong = reverse.filter(fn(o) { !o.correct })
  assert_eq(wrong.length(), 3)
  for opt in wrong {
    assert_true(opt.content != "Ahorita")
  }
}

///|
test "rejects non-short answers as target" {
  let long = test_card("0", "Ahorita", "x".repeat(100))
  let pool = [
    long,
    test_card("1", "Uno", "One"),
    test_card("2", "Dos", "Two"),
    test_card("3", "Tres", "Three"),
  ]
  assert_eq(build_choice_options(long, pool, false, 1L), None)
}

///|
test "deterministic for same seed and zero seed fallback" {
  let blank = test_card("0", "Ahorita", "Right now")
  let pool = [
    blank,
    test_card("1", "Uno", "Today"),
    test_card("2", "Dos", "Later"),
    test_card("3", "Tres", "Tomorrow"),
    test_card("4", "Cuatro", "Yesterday"),
  ]
  let a = build_choice_options(blank, pool, false, 123L).unwrap()
  let b = build_choice_options(blank, pool, false, 123L).unwrap()
  assert_eq(a, b)
  let c = build_choice_options(blank, pool, false, 0L).unwrap()
  let d = build_choice_options(blank, pool, false, 0L).unwrap()
  assert_eq(c, d)
  assert_eq(c.length(), 4)
}
