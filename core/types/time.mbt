///|
/// Pure UTC ISO-8601 timestamp parsing and formatting (Howard Hinnant's civil algorithm).
/// Works identically on `--target js` and `--target native` with zero platform Date dependencies.

///|
pub const MS_PER_DAY : Int64 = 86_400_000L

///|
pub const MS_PER_HOUR : Int64 = 3_600_000L

///|
pub const MS_PER_MINUTE : Int64 = 60_000L

///|
pub const MS_PER_SECOND : Int64 = 1_000L

///|
fn is_leap_year(y : Int64) -> Bool {
  (y % 4L == 0L && y % 100L != 0L) || y % 400L == 0L
}

///|
fn days_in_month(y : Int64, m : Int64) -> Int64 {
  match m {
    1L | 3L | 5L | 7L | 8L | 10L | 12L => 31L
    4L | 6L | 9L | 11L => 30L
    2L => if is_leap_year(y) { 29L } else { 28L }
    _ => 0L
  }
}

///|
/// Days since Unix epoch (1970-01-01) for a Gregorian civil date.
pub fn days_from_civil(year : Int64, month : Int64, day : Int64) -> Int64 {
  let y = if month <= 2L { year - 1L } else { year }
  let era = if y >= 0L { y / 400L } else { (y - 399L) / 400L }
  let yoe = y - era * 400L
  let mp = if month > 2L { month - 3L } else { month + 9L }
  let doy = (153L * mp + 2L) / 5L + day - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
/// Gregorian civil date (year, month, day) from days since Unix epoch (1970-01-01).
pub fn civil_from_days(z_in : Int64) -> (Int64, Int64, Int64) {
  let z = z_in + 719468L
  let era = if z >= 0L { z / 146097L } else { (z - 146096L) / 146097L }
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  let year = if m <= 2L { y + 1L } else { y }
  (year, m, d)
}

///|
/// Floor division of epoch_ms by MS_PER_DAY to get UTC day index.
pub fn utc_day_number(epoch_ms : Int64) -> Int64 {
  if epoch_ms >= 0L {
    epoch_ms / MS_PER_DAY
  } else {
    (epoch_ms - MS_PER_DAY + 1L) / MS_PER_DAY
  }
}

///|
fn parse_digits(chars : Array[Char], start : Int, count : Int) -> Int64? {
  if start + count > chars.length() {
    return None
  }
  let mut acc = 0L
  for i = 0; i < count; i = i + 1 {
    let c = chars[start + i]
    if c < '0' || c > '9' {
      return None
    }
    acc = acc * 10L + (c.to_int() - '0'.to_int()).to_int64()
  }
  Some(acc)
}

///|
/// Parse ISO-8601 timestamp string into Unix epoch milliseconds.
/// Supports `YYYY-MM-DD`, `YYYY-MM-DDTHH:MM:SSZ`, `YYYY-MM-DDTHH:MM:SS.sssZ`,
/// and timezone offsets (`+HH:MM`, `-HH:MM`).
pub fn parse_iso8601_ms(input : String) -> Int64? {
  let trimmed = input.trim().to_owned()
  if trimmed.length() < 10 {
    return None
  }
  let chars = trimmed.iter().collect()
  let n = chars.length()
  if n < 10 || chars[4] != '-' || chars[7] != '-' {
    return None
  }
  let year = match parse_digits(chars, 0, 4) {
    Some(v) => v
    None => return None
  }
  let month = match parse_digits(chars, 5, 2) {
    Some(v) => v
    None => return None
  }
  let day = match parse_digits(chars, 8, 2) {
    Some(v) => v
    None => return None
  }
  if month < 1L || month > 12L {
    return None
  }
  let max_day = days_in_month(year, month)
  if day < 1L || day > max_day {
    return None
  }
  let days = days_from_civil(year, month, day)
  if n == 10 {
    return Some(days * MS_PER_DAY)
  }
  if chars[10] != 'T' && chars[10] != 't' && chars[10] != ' ' {
    return None
  }
  if n < 19 || chars[13] != ':' || chars[16] != ':' {
    return None
  }
  let hour = match parse_digits(chars, 11, 2) {
    Some(v) => v
    None => return None
  }
  let minute = match parse_digits(chars, 14, 2) {
    Some(v) => v
    None => return None
  }
  let second = match parse_digits(chars, 17, 2) {
    Some(v) => v
    None => return None
  }
  if hour > 23L || minute > 59L || second > 59L {
    return None
  }
  let mut idx = 19
  let mut ms = 0L
  if idx < n && chars[idx] == '.' {
    idx = idx + 1
    let mut frac_digits = 0
    let mut mult = 100L
    while idx < n && chars[idx] >= '0' && chars[idx] <= '9' {
      let d = (chars[idx].to_int() - '0'.to_int()).to_int64()
      if mult > 0L {
        ms = ms + d * mult
        mult = mult / 10L
      }
      frac_digits = frac_digits + 1
      idx = idx + 1
    }
    if frac_digits == 0 {
      return None
    }
  }
  let mut tz_offset_ms = 0L
  if idx < n {
    let tz = chars[idx]
    if tz == 'Z' || tz == 'z' {
      idx = idx + 1
    } else if tz == '+' || tz == '-' {
      let sign = if tz == '+' { 1L } else { -1L }
      idx = idx + 1
      let tz_h = match parse_digits(chars, idx, 2) {
        Some(v) => v
        None => return None
      }
      idx = idx + 2
      if idx < n && chars[idx] == ':' {
        idx = idx + 1
      }
      let tz_m = match parse_digits(chars, idx, 2) {
        Some(v) => v
        None => return None
      }
      idx = idx + 2
      if tz_h > 23L || tz_m > 59L {
        return None
      }
      tz_offset_ms = sign * (tz_h * MS_PER_HOUR + tz_m * MS_PER_MINUTE)
    } else {
      return None
    }
  }
  if idx != n {
    return None
  }
  let total_ms = days * MS_PER_DAY +
    hour * MS_PER_HOUR +
    minute * MS_PER_MINUTE +
    second * MS_PER_SECOND +
    ms -
    tz_offset_ms
  Some(total_ms)
}

///|
fn pad_int(v : Int64, width : Int) -> String {
  let s = v.to_string()
  let buf = StringBuilder()
  let mut pad = width - s.length()
  while pad > 0 {
    buf.write_char('0')
    pad = pad - 1
  }
  buf.write_string(s)
  buf.to_string()
}

///|
/// Format Unix epoch milliseconds into canonical UTC ISO-8601 (`YYYY-MM-DDTHH:MM:SS.sssZ`).
pub fn format_iso8601_ms(epoch_ms : Int64) -> String {
  let days = utc_day_number(epoch_ms)
  let rem = epoch_ms - days * MS_PER_DAY
  let (year, month, day) = civil_from_days(days)
  let hour = rem / MS_PER_HOUR
  let rem2 = rem % MS_PER_HOUR
  let minute = rem2 / MS_PER_MINUTE
  let rem3 = rem2 % MS_PER_MINUTE
  let second = rem3 / MS_PER_SECOND
  let ms = rem3 % MS_PER_SECOND
  let buf = StringBuilder()
  buf.write_string(pad_int(year, 4))
  buf.write_char('-')
  buf.write_string(pad_int(month, 2))
  buf.write_char('-')
  buf.write_string(pad_int(day, 2))
  buf.write_char('T')
  buf.write_string(pad_int(hour, 2))
  buf.write_char(':')
  buf.write_string(pad_int(minute, 2))
  buf.write_char(':')
  buf.write_string(pad_int(second, 2))
  buf.write_char('.')
  buf.write_string(pad_int(ms, 3))
  buf.write_char('Z')
  buf.to_string()
}

///|
/// Format Unix epoch milliseconds into `YYYY-MM-DD` UTC date string.
pub fn format_date_ymd(epoch_ms : Int64) -> String {
  let (year, month, day) = civil_from_days(utc_day_number(epoch_ms))
  let buf = StringBuilder()
  buf.write_string(pad_int(year, 4))
  buf.write_char('-')
  buf.write_string(pad_int(month, 2))
  buf.write_char('-')
  buf.write_string(pad_int(day, 2))
  buf.to_string()
}
