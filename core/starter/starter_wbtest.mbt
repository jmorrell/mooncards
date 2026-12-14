///|
test "mexico starter deck has 20 valid cards" {
  let cards = mexico_starter_cards()
  assert_eq(cards.length(), 20)
  for card in cards {
    assert_true(card.front.trim().to_owned().length() > 0)
    assert_true(card.back.trim().to_owned().length() > 0)
    assert_true(card.tags.length() > 0)
    for tag in card.tags {
      let trimmed = tag.trim().to_owned()
      assert_true(trimmed.length() > 0)
      assert_true(trimmed == trimmed.to_lower())
      assert_false(trimmed.has_prefix("#"))
    }
  }
}
