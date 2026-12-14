///|
fn fsrs_weights() -> Array[Double] {
  [
    0.40255, 1.18385, 3.173, 15.69105, 7.1949, 0.5345, 1.4604, 0.0046, 1.54575, 0.1192,
    1.01925, 1.9395, 0.11, 0.29605, 2.2698, 0.2315, 2.9898,
  ]
}

///|
fn precision(x : Double) -> Double {
  @math.round(x * 100_000_000.0) / 100_000_000.0
}

///|
fn min_double(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn max_double(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn clamp_double(x : Double, lo : Double, hi : Double) -> Double {
  max_double(lo, min_double(hi, x))
}

///|
fn min_int(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn max_int(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn initial_difficulty(index : Int32) -> Double {
  let w = fsrs_weights()
  let raw = w[4] - @math.exp(index.to_double() * w[5]) + 1.0
  clamp_double(precision(raw), 1.0, 10.0)
}

///|
fn memories(
  card : @types.CardRecord,
  elapsed : Int32,
) -> Array[(Double, Double)] {
  let w = fsrs_weights()
  let out : Array[(Double, Double)] = []
  if card.fsrs_state == 0 || card.stability <= 0.0 || card.difficulty <= 0.0 {
    for i = 0; i < 4; i = i + 1 {
      out.push((w[i], initial_difficulty(i)))
    }
    return out
  }
  let s = card.stability
  let d = card.difficulty
  let elapsed_d = elapsed.to_double()
  let recall = precision(@math.pow(1.0 + 19.0 / 81.0 * elapsed_d / s, -0.5))
  let growth = @math.exp(w[8]) *
    (11.0 - d) *
    @math.pow(s, -w[9]) *
    (@math.exp((1.0 - recall) * w[10]) - 1.0)
  let forgotten = w[11] *
    @math.pow(d, -w[12]) *
    (@math.pow(s + 1.0, w[13]) - 1.0) *
    @math.exp((1.0 - recall) * w[14])
  let stabilities : Array[Double] = [
    min_double(s, forgotten),
    s * (1.0 + growth * w[15]),
    s * (1.0 + growth),
    s * (1.0 + growth * w[16]),
  ]
  for i = 0; i < 4; i = i + 1 {
    let delta = -w[6] * (i - 2).to_double()
    let damped = d + precision(delta * (10.0 - d) / 9.0)
    let difficulty = precision(
      w[7] * initial_difficulty(3) + (1.0 - w[7]) * damped,
    )
    let stability = precision(clamp_double(stabilities[i], 0.01, 36500.0))
    out.push((stability, clamp_double(difficulty, 1.0, 10.0)))
  }
  out
}

///|
fn rating_of_index(index : Int32) -> @types.Rating {
  match index {
    0 => @types.Again
    1 => @types.Hard
    2 => @types.Good
    _ => @types.Easy
  }
}

///|
fn rating_index(rating : @types.Rating) -> Int32 {
  match rating {
    @types.Again => 0
    @types.Hard => 1
    @types.Good => 2
    @types.Easy => 3
  }
}

///|
pub fn outcomes(
  card : @types.CardRecord,
  now_ms : Int64,
) -> Array[@types.CardRecord] {
  let elapsed = if card.fsrs_state == 0 {
    0
  } else {
    let last_ms = match card.last_reviewed {
      Some(raw) =>
        match @types.parse_iso8601_ms(raw) {
          Some(v) => v
          None => now_ms
        }
      None => now_ms
    }
    let diff = @types.utc_day_number(now_ms) - @types.utc_day_number(last_ms)
    max_int(0, diff.to_int())
  }
  let candidates = memories(card, elapsed)
  let intervals : Array[Int32] = []
  for i = 0; i < 4; i = i + 1 {
    let (stability, _) = candidates[i]
    intervals.push(max_int(1, @math.round(stability).to_int()))
  }
  intervals[0] = min_int(intervals[0], intervals[1])
  for i = 1; i < 4; i = i + 1 {
    intervals[i] = max_int(intervals[i], intervals[i - 1] + 1)
  }
  let stamp = @types.format_iso8601_ms(now_ms)
  let prev_reps = if card.reps == 0 { card.times_reviewed } else { card.reps }
  let result : Array[@types.CardRecord] = []
  for i = 0; i < 4; i = i + 1 {
    let (stability, difficulty) = candidates[i]
    let grade = rating_of_index(i)
    let lapses = card.lapses +
      (if i == 0 && card.fsrs_state != 0 { 1 } else { 0 })
    let next_due = @types.format_iso8601_ms(
      now_ms + intervals[i].to_int64() * @types.MS_PER_DAY,
    )
    result.push({
      ..card,
      fsrs_state: 2,
      stability,
      difficulty,
      elapsed_days: elapsed,
      scheduled_days: intervals[i],
      learning_steps: 0,
      reps: prev_reps + 1,
      lapses,
      last_reviewed: Some(stamp),
      next_due: Some(next_due),
      times_reviewed: card.times_reviewed + 1,
      last_rating: Some(grade),
      updated_at: stamp,
    })
  }
  result
}

///|
pub fn apply_fsrs_rating(
  card : @types.CardRecord,
  rating : @types.Rating,
  now_ms : Int64,
) -> @types.CardRecord {
  let all = outcomes(card, now_ms)
  all[rating_index(rating)]
}

///|
pub fn format_days(days : Int32) -> String {
  if days < 30 {
    return "\{days}d"
  }
  let months = @math.round(days.to_double() / 30.0).to_int()
  if months < 12 {
    return "\{months}mo"
  }
  let tenths = @math.round(days.to_double() * 10.0 / 365.0).to_int()
  let whole = tenths / 10
  let frac = tenths % 10
  if frac == 0 {
    "\{whole}y"
  } else {
    "\{whole}.\{frac}y"
  }
}

///|
pub fn preview_intervals(
  card : @types.CardRecord,
  now_ms : Int64,
) -> Map[String, String] {
  let all = outcomes(card, now_ms)
  let m : Map[String, String] = Map([])
  m.set("Again", format_days(all[0].scheduled_days))
  m.set("Hard", format_days(all[1].scheduled_days))
  m.set("Good", format_days(all[2].scheduled_days))
  m.set("Easy", format_days(all[3].scheduled_days))
  m
}
