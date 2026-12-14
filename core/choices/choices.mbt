///|
pub const SHORT_ANSWER_MAX : Int32 = 80

///|
pub const DISTRACTORS : Int32 = 3

///|
priv struct Rng {
  mut state : UInt64
}

///|
fn Rng::new(seed : Int64) -> Rng {
  let state = if seed == 0L {
    0x9e3779b97f4a7c15UL
  } else {
    seed.reinterpret_as_uint64()
  }
  { state, }
}

///|
fn Rng::next_u64(self : Rng) -> UInt64 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 7)
  x = x ^ (x << 17)
  self.state = x
  x
}

///|
fn Rng::next_bound(self : Rng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  let value = self.next_u64()
  (value % bound.to_uint64()).to_int()
}

///|
fn is_lone_markdown_image(text : String) -> Bool {
  let chars = text.iter().collect()
  let n = chars.length()
  if n < 5 || chars[0] != '!' || chars[1] != '[' || chars[n - 1] != ')' {
    return false
  }
  let mut close = 2
  while close < n && chars[close] != ']' {
    if chars[close] == '\n' {
      return false
    }
    close = close + 1
  }
  if close + 1 >= n || chars[close + 1] != '(' {
    return false
  }
  let url_start = close + 2
  let url_end = n - 1
  if url_start >= url_end {
    return false
  }
  for i = url_start; i < url_end; i = i + 1 {
    let c = chars[i]
    if c == ')' || c.is_whitespace() {
      return false
    }
  }
  true
}

///|
pub fn is_short_answer(text : String) -> Bool {
  let stripped = text.trim().to_owned()
  if stripped.length() == 0 || stripped.contains("\n") {
    return false
  }
  stripped.length() <= SHORT_ANSWER_MAX || is_lone_markdown_image(stripped)
}

///|
fn normalize_key(text : String) -> String {
  let trimmed = text.trim()
  let buf = StringBuilder()
  let mut pending_space = false
  let mut started = false
  for c in trimmed {
    if c.is_ascii_whitespace() {
      if started {
        pending_space = true
      }
    } else {
      if pending_space {
        buf.write_char(' ')
        pending_space = false
      }
      buf.write_char(c)
      started = true
    }
  }
  buf.to_string().to_lower()
}

///|
fn[T] shuffle_array(arr : Array[T], rng : Rng) -> Unit {
  let mut i = arr.length() - 1
  while i > 0 {
    let j = rng.next_bound(i + 1)
    let tmp = arr[i]
    arr[i] = arr[j]
    arr[j] = tmp
    i = i - 1
  }
}

///|
pub fn build_choice_options(
  card : @types.CardRecord,
  pool : Array[@types.CardRecord],
  reversed : Bool,
  seed : Int64,
) -> Array[@types.ChoiceOption]? {
  let answer = if reversed { card.front } else { card.back }
  let answer_trimmed = answer.trim().to_owned()
  if !is_short_answer(answer_trimmed) {
    return None
  }
  let correct_key = normalize_key(answer_trimmed)
  let seen : Map[String, Bool] = Map([])
  seen.set(correct_key, true)
  let candidates : Array[String] = []
  for other in pool {
    if other.uuid == card.uuid {
      continue
    }
    let raw = if reversed { other.front } else { other.back }
    let candidate = raw.trim().to_owned()
    if !is_short_answer(candidate) {
      continue
    }
    let key = normalize_key(candidate)
    if seen.contains(key) {
      continue
    }
    seen.set(key, true)
    candidates.push(candidate)
  }
  if candidates.length() < DISTRACTORS {
    return None
  }
  let rng = Rng::new(seed)
  shuffle_array(candidates, rng)
  let options : Array[@types.ChoiceOption] = []
  for i = 0; i < DISTRACTORS; i = i + 1 {
    options.push({ content: candidates[i], correct: false, rating: Again, })
  }
  options.push({ content: answer_trimmed, correct: true, rating: Hard, })
  shuffle_array(options, rng)
  Some(options)
}
