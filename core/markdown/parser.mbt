///|
/// Target-agnostic, Sans-I/O Markdown parser for Moon Cards flashcards and
/// study replies. Produces a small safe AST and never emits raw HTML.

///|
priv struct FenceInfo {
  fence_char : Char
  fence_len : Int32
  lang : String?
}

///|
priv struct LinkMatch {
  label_start : Int32
  label_end : Int32
  url_start : Int32
  url_end : Int32
  after : Int32
}

///|
priv struct OrderedItemInfo {
  start : Int32
  content : String
}

///|
fn is_space_or_tab(c : Char) -> Bool {
  c == ' ' || c == '\t'
}

///|
fn is_word_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_'
}

///|
fn is_trim_char(c : Char) -> Bool {
  c.is_whitespace() || c.is_ascii_control()
}

///|
fn chars_to_string(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let mut i = start
  let stop = end.min(chars.length())
  while i < stop {
    if i >= 0 {
      buf.write_char(chars[i])
    }
    i = i + 1
  }
  buf.to_string()
}

///|
fn arr_to_string(chars : Array[Char]) -> String {
  let buf = StringBuilder()
  for c in chars {
    buf.write_char(c)
  }
  buf.to_string()
}

///|
fn trimmed_chars_to_string(chars : Array[Char]) -> String {
  arr_to_string(chars).trim().to_owned()
}

///|
fn is_escaped_at(chars : Array[Char], idx : Int32) -> Bool {
  let mut count = 0
  let mut j = idx - 1
  while j >= 0 && chars[j] == '\\' {
    count = count + 1
    j = j - 1
  }
  count % 2 == 1
}

///|
fn count_run(
  chars : Array[Char],
  start : Int32,
  stop : Int32,
  c : Char,
) -> Int32 {
  let mut i = start
  while i < stop && chars[i] == c {
    i = i + 1
  }
  i - start
}

///|
pub fn sanitize_url(raw : String) -> String? {
  let chars = raw.to_array()
  let n = chars.length()
  let mut start = 0
  while start < n && is_trim_char(chars[start]) {
    start = start + 1
  }
  let mut end = n
  while end > start && is_trim_char(chars[end - 1]) {
    end = end - 1
  }
  if start >= end {
    return None
  }
  for i = start; i < end; i = i + 1 {
    let c = chars[i]
    if c.is_whitespace() || c.is_ascii_control() {
      return None
    }
  }
  let trimmed = chars_to_string(chars, start, end)
  let lower = trimmed.to_lower()
  if lower.has_prefix("https://") {
    if trimmed.length() > 8 {
      return Some(trimmed)
    }
    return None
  }
  if lower.has_prefix("http://") {
    if trimmed.length() > 7 {
      return Some(trimmed)
    }
    return None
  }
  if lower.has_prefix("mailto:") {
    if trimmed.length() > 7 {
      return Some(trimmed)
    }
    return None
  }
  if trimmed.has_prefix("/") && !trimmed.has_prefix("//") {
    return Some(trimmed)
  }
  None
}

///|
fn normalize_code_span(raw : String) -> String {
  let replaced = raw.replace_all(old="\n", new=" ")
  let len = replaced.length()
  if len >= 2 &&
    replaced.has_prefix(" ") &&
    replaced.has_suffix(" ") &&
    replaced.trim().to_owned().length() > 0 {
    return replaced[1:len - 1].to_owned()
  }
  replaced
}

///|
fn find_code_close(
  chars : Array[Char],
  from : Int32,
  stop : Int32,
  run_len : Int32,
) -> Int32? {
  let mut j = from
  while j < stop {
    if chars[j] == '`' {
      let r = count_run(chars, j, stop, '`')
      if r == run_len {
        return Some(j)
      }
      j = j + r
    } else {
      j = j + 1
    }
  }
  None
}

///|
fn append_text(nodes : Array[InlineNode], text : String) -> Unit {
  if text.length() == 0 {
    return
  }
  let n = nodes.length()
  if n > 0 {
    match nodes[n - 1] {
      Text(prev) => {
        nodes[n - 1] = Text(prev + text)
        return
      }
      _ => ()
    }
  }
  nodes.push(Text(text))
}

///|
fn append_nodes(nodes : Array[InlineNode], extra : Array[InlineNode]) -> Unit {
  for node in extra {
    match node {
      Text(text) => append_text(nodes, text)
      _ => nodes.push(node)
    }
  }
}

///|
fn find_close_run(
  chars : Array[Char],
  from : Int32,
  stop : Int32,
  c : Char,
  count : Int32,
) -> Int32? {
  let mut j = from
  while j < stop {
    let ch = chars[j]
    if ch == '\\' {
      j = j + 2
    } else if ch == '`' {
      let r = count_run(chars, j, stop, '`')
      match find_code_close(chars, j + r, stop, r) {
        Some(close) => j = close + r
        None => j = j + r
      }
    } else if ch == c {
      let r = count_run(chars, j, stop, c)
      let mut candidate = -1
      if r == count {
        candidate = j
      } else if count == 2 && r == 3 {
        candidate = j + 1
      }
      if candidate >= 0 && candidate > from {
        let after = candidate + count
        if !chars[candidate - 1].is_whitespace() &&
          (c != '_' || after >= stop || !is_word_char(chars[after])) {
          return Some(candidate)
        }
      }
      j = j + r
    } else {
      j = j + 1
    }
  }
  None
}

///|
fn try_parse_emphasis(
  chars : Array[Char],
  start : Int32,
  i : Int32,
  stop : Int32,
  c : Char,
  nodes : Array[InlineNode],
) -> Int32? {
  let r = count_run(chars, i, stop, c)
  if i + r >= stop || chars[i + r].is_whitespace() {
    return None
  }
  if c == '_' && i > start && is_word_char(chars[i - 1]) {
    return None
  }
  if r >= 3 {
    match find_close_run(chars, i + 3, stop, c, 3) {
      Some(close) => {
        let inner = parse_inline_range(chars, i + 3, close)
        nodes.push(Em([Strong(inner)]))
        return Some(close + 3)
      }
      None => ()
    }
  }
  if r >= 2 {
    match find_close_run(chars, i + 2, stop, c, 2) {
      Some(close) => {
        let inner = parse_inline_range(chars, i + 2, close)
        nodes.push(Strong(inner))
        return Some(close + 2)
      }
      None => ()
    }
  }
  if r == 1 {
    match find_close_run(chars, i + 1, stop, c, 1) {
      Some(close) => {
        let inner = parse_inline_range(chars, i + 1, close)
        nodes.push(Em(inner))
        return Some(close + 1)
      }
      None => ()
    }
  }
  None
}

///|
fn parse_bracket_link(
  chars : Array[Char],
  open_bracket : Int32,
  stop : Int32,
) -> LinkMatch? {
  let mut j = open_bracket + 1
  let mut bracket_depth = 0
  let mut close_bracket = -1
  while j < stop {
    let c = chars[j]
    if c == '\\' {
      j = j + 2
    } else if c == '\n' {
      return None
    } else if c == '[' {
      bracket_depth = bracket_depth + 1
      j = j + 1
    } else if c == ']' {
      if bracket_depth == 0 {
        close_bracket = j
        break
      }
      bracket_depth = bracket_depth - 1
      j = j + 1
    } else {
      j = j + 1
    }
  }
  if close_bracket < 0 {
    return None
  }
  if close_bracket + 1 >= stop || chars[close_bracket + 1] != '(' {
    return None
  }
  let mut k = close_bracket + 2
  let mut paren_depth = 1
  let mut close_paren = -1
  while k < stop {
    let c = chars[k]
    if c == '\\' {
      k = k + 2
    } else if c == '\n' {
      return None
    } else if c == '(' {
      paren_depth = paren_depth + 1
      k = k + 1
    } else if c == ')' {
      paren_depth = paren_depth - 1
      if paren_depth == 0 {
        close_paren = k
        break
      }
      k = k + 1
    } else {
      k = k + 1
    }
  }
  if close_paren < 0 {
    return None
  }
  Some({
    label_start: open_bracket + 1,
    label_end: close_bracket,
    url_start: close_bracket + 2,
    url_end: close_paren,
    after: close_paren + 1,
  })
}

///|
fn parse_inline_range(
  chars : Array[Char],
  start : Int32,
  stop : Int32,
) -> Array[InlineNode] {
  let nodes : Array[InlineNode] = []
  let mut i = start
  while i < stop {
    let c = chars[i]
    if c == '\\' {
      if i + 1 < stop && chars[i + 1].is_ascii_punctuation() {
        append_text(nodes, chars_to_string(chars, i + 1, i + 2))
        i = i + 2
      } else {
        append_text(nodes, "\\")
        i = i + 1
      }
    } else if c == '\n' {
      nodes.push(LineBreak)
      i = i + 1
    } else if c == '`' {
      let run = count_run(chars, i, stop, '`')
      match find_code_close(chars, i + run, stop, run) {
        Some(close) => {
          let raw = chars_to_string(chars, i + run, close)
          nodes.push(Code(normalize_code_span(raw)))
          i = close + run
        }
        None => {
          append_text(nodes, chars_to_string(chars, i, i + run))
          i = i + run
        }
      }
    } else if c == '!' && i + 1 < stop && chars[i + 1] == '[' {
      match parse_bracket_link(chars, i + 1, stop) {
        Some(m) => {
          let alt = chars_to_string(chars, m.label_start, m.label_end)
          let raw_url = chars_to_string(chars, m.url_start, m.url_end)
          match sanitize_url(raw_url) {
            Some(url) => {
              nodes.push(Image(alt~, url~))
              i = m.after
            }
            None => {
              append_text(nodes, alt)
              i = m.after
            }
          }
        }
        None => {
          append_text(nodes, "!")
          i = i + 1
        }
      }
    } else if c == '[' {
      match parse_bracket_link(chars, i, stop) {
        Some(m) => {
          let raw_url = chars_to_string(chars, m.url_start, m.url_end)
          match sanitize_url(raw_url) {
            Some(url) => {
              let label = parse_inline_range(chars, m.label_start, m.label_end)
              nodes.push(Link(label~, url~))
              i = m.after
            }
            None => {
              let label = parse_inline_range(chars, m.label_start, m.label_end)
              append_nodes(nodes, label)
              i = m.after
            }
          }
        }
        None => {
          append_text(nodes, "[")
          i = i + 1
        }
      }
    } else if c == '~' && i + 1 < stop && chars[i + 1] == '~' {
      if i + 2 < stop && !chars[i + 2].is_whitespace() {
        match find_close_run(chars, i + 2, stop, '~', 2) {
          Some(close) => {
            let inner = parse_inline_range(chars, i + 2, close)
            nodes.push(Strike(inner))
            i = close + 2
          }
          None => {
            append_text(nodes, "~~")
            i = i + 2
          }
        }
      } else {
        append_text(nodes, "~~")
        i = i + 2
      }
    } else if c == '*' || c == '_' {
      let r = count_run(chars, i, stop, c)
      match try_parse_emphasis(chars, start, i, stop, c, nodes) {
        Some(next) => i = next
        None => {
          append_text(nodes, chars_to_string(chars, i, i + r))
          i = i + r
        }
      }
    } else {
      append_text(nodes, c.to_string())
      i = i + 1
    }
  }
  nodes
}

///|
fn parse_inlines(input : String) -> Array[InlineNode] {
  let chars = input.to_array()
  parse_inline_range(chars, 0, chars.length())
}

///|
fn lines_from_input(input : String) -> Array[String] {
  let normalized = input
    .replace_all(old="\r\n", new="\n")
    .replace_all(old="\r", new="\n")
  let lines : Array[String] = []
  for seg in normalized.split("\n") {
    lines.push(seg.to_owned())
  }
  lines
}

///|
fn join_lines(lines : Array[String]) -> String {
  let buf = StringBuilder()
  for i = 0; i < lines.length(); i = i + 1 {
    if i > 0 {
      buf.write_string("\n")
    }
    buf.write_string(lines[i])
  }
  buf.to_string()
}

///|
fn is_blank_line(line : String) -> Bool {
  line.trim().to_owned().length() == 0
}

///|
fn starts_with_indent(line : String) -> Bool {
  let chars = line.to_array()
  if chars.length() == 0 {
    return false
  }
  is_space_or_tab(chars[0])
}

///|
fn parse_heading_line(line : String) -> (Int32, String)? {
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  let mut indent = 0
  while i < n && chars[i] == ' ' && indent < 4 {
    i = i + 1
    indent = indent + 1
  }
  if indent > 3 {
    return None
  }
  let mut level = 0
  while i < n && chars[i] == '#' {
    level = level + 1
    i = i + 1
  }
  if level < 1 || level > 6 {
    return None
  }
  if i < n && !is_space_or_tab(chars[i]) {
    return None
  }
  while i < n && is_space_or_tab(chars[i]) {
    i = i + 1
  }
  let mut end = n
  while end > i && is_space_or_tab(chars[end - 1]) {
    end = end - 1
  }
  let mut hash_end = end
  while hash_end > i && chars[hash_end - 1] == '#' {
    hash_end = hash_end - 1
  }
  if hash_end < end {
    if hash_end == i {
      end = i
    } else if is_space_or_tab(chars[hash_end - 1]) {
      end = hash_end
      while end > i && is_space_or_tab(chars[end - 1]) {
        end = end - 1
      }
    }
  }
  Some((level, chars_to_string(chars, i, end)))
}

///|
fn parse_fence_open(line : String) -> FenceInfo? {
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  let mut indent = 0
  while i < n && chars[i] == ' ' && indent < 4 {
    i = i + 1
    indent = indent + 1
  }
  if indent > 3 || i >= n {
    return None
  }
  let fc = chars[i]
  if fc != '`' && fc != '~' {
    return None
  }
  let run = count_run(chars, i, n, fc)
  if run < 3 {
    return None
  }
  let rest = chars_to_string(chars, i + run, n).trim().to_owned()
  let mut lang_opt : String? = None
  if rest.length() > 0 {
    let rchars = rest.to_array()
    let mut t = 0
    while t < rchars.length() && !rchars[t].is_whitespace() {
      t = t + 1
    }
    let token = chars_to_string(rchars, 0, t).trim().to_owned()
    if token.length() > 0 {
      lang_opt = Some(token)
    }
  }
  Some({ fence_char: fc, fence_len: run, lang: lang_opt, })
}

///|
fn is_fence_close(line : String, fc : Char, min_len : Int32) -> Bool {
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  let mut indent = 0
  while i < n && chars[i] == ' ' && indent < 4 {
    i = i + 1
    indent = indent + 1
  }
  if indent > 3 || i >= n || chars[i] != fc {
    return false
  }
  let run = count_run(chars, i, n, fc)
  if run < min_len {
    return false
  }
  let mut j = i + run
  while j < n && is_space_or_tab(chars[j]) {
    j = j + 1
  }
  j == n
}

///|
fn is_hr_line(line : String) -> Bool {
  let chars = line.to_array()
  let mut marker_code = -1
  let mut count = 0
  for i = 0; i < chars.length(); i = i + 1 {
    let c = chars[i]
    if c != ' ' && c != '\t' {
      if c != '-' && c != '*' && c != '_' {
        return false
      }
      let code = c.to_int()
      if count == 0 {
        marker_code = code
      } else if code != marker_code {
        return false
      }
      count = count + 1
    }
  }
  count >= 3
}

///|
fn strip_quote_marker(line : String) -> String? {
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  let mut indent = 0
  while i < n && chars[i] == ' ' && indent < 4 {
    i = i + 1
    indent = indent + 1
  }
  if indent > 3 || i >= n || chars[i] != '>' {
    return None
  }
  i = i + 1
  if i < n && chars[i] == ' ' {
    i = i + 1
  }
  Some(chars_to_string(chars, i, n))
}

///|
fn parse_unordered_item(line : String) -> String? {
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n && is_space_or_tab(chars[i]) {
    i = i + 1
  }
  if i >= n {
    return None
  }
  let marker = chars[i]
  if marker != '-' && marker != '*' && marker != '+' {
    return None
  }
  i = i + 1
  if i < n && !is_space_or_tab(chars[i]) {
    return None
  }
  while i < n && is_space_or_tab(chars[i]) {
    i = i + 1
  }
  Some(chars_to_string(chars, i, n))
}

///|
fn parse_ordered_item(line : String) -> OrderedItemInfo? {
  let chars = line.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n && is_space_or_tab(chars[i]) {
    i = i + 1
  }
  if i >= n {
    return None
  }
  let digit_start = i
  let mut value = 0
  while i < n && chars[i].is_ascii_digit() {
    let d = chars[i].to_int() - '0'.to_int()
    if value < 100_000_000 {
      value = value * 10 + d
    }
    i = i + 1
  }
  let digits = i - digit_start
  if digits == 0 || i >= n {
    return None
  }
  if chars[i] != '.' {
    return None
  }
  i = i + 1
  if i < n && !is_space_or_tab(chars[i]) {
    return None
  }
  while i < n && is_space_or_tab(chars[i]) {
    i = i + 1
  }
  Some({ start: value, content: chars_to_string(chars, i, n), })
}

///|
fn is_list_marker_line(line : String) -> Bool {
  match parse_unordered_item(line) {
    Some(_) => true
    None =>
      match parse_ordered_item(line) {
        Some(_) => true
        None => false
      }
  }
}

///|
fn split_table_cells(line : String) -> Array[String] {
  let chars = line.to_array()
  let n = chars.length()
  let mut start = 0
  let mut end = n
  while start < end && is_space_or_tab(chars[start]) {
    start = start + 1
  }
  while end > start && is_space_or_tab(chars[end - 1]) {
    end = end - 1
  }
  if start < end && chars[start] == '|' {
    start = start + 1
  }
  if end > start && chars[end - 1] == '|' && !is_escaped_at(chars, end - 1) {
    end = end - 1
  }
  let cells : Array[String] = []
  let mut cell : Array[Char] = []
  let mut j = start
  while j < end {
    let c = chars[j]
    if c == '\\' && j + 1 < end {
      cell.push(c)
      cell.push(chars[j + 1])
      j = j + 2
    } else if c == '|' {
      cells.push(trimmed_chars_to_string(cell))
      cell = []
      j = j + 1
    } else {
      cell.push(c)
      j = j + 1
    }
  }
  cells.push(trimmed_chars_to_string(cell))
  cells
}

///|
fn is_delimiter_cell(cell : String) -> Bool {
  let chars = cell.to_array()
  let n = chars.length()
  if n == 0 {
    return false
  }
  let mut i = 0
  if chars[0] == ':' {
    i = 1
  }
  let mut end = n
  if end > i && chars[end - 1] == ':' {
    end = end - 1
  }
  if i >= end {
    return false
  }
  for k = i; k < end; k = k + 1 {
    if chars[k] != '-' {
      return false
    }
  }
  true
}

///|
fn is_table_delimiter_line(line : String) -> Bool {
  let cells = split_table_cells(line)
  if cells.length() == 0 {
    return false
  }
  for cell in cells {
    if !is_delimiter_cell(cell) {
      return false
    }
  }
  true
}

///|
fn is_table_start(lines : Array[String], i : Int32) -> Bool {
  if i + 1 >= lines.length() {
    return false
  }
  let header = lines[i]
  let delim = lines[i + 1]
  if !header.contains("|") || !delim.contains("|") {
    return false
  }
  if !is_table_delimiter_line(delim) {
    return false
  }
  let hc = split_table_cells(header).length()
  let dc = split_table_cells(delim).length()
  hc >= 1 && hc == dc
}

///|
fn is_block_terminator(lines : Array[String], i : Int32) -> Bool {
  let line = lines[i]
  if is_blank_line(line) {
    return true
  }
  match parse_fence_open(line) {
    Some(_) => return true
    None => ()
  }
  match parse_heading_line(line) {
    Some(_) => return true
    None => ()
  }
  if is_hr_line(line) {
    return true
  }
  match strip_quote_marker(line) {
    Some(_) => return true
    None => ()
  }
  if is_table_start(lines, i) {
    return true
  }
  if parse_unordered_item(line) is Some(_) {
    return true
  }
  match parse_ordered_item(line) {
    Some(_) => return true
    None => ()
  }
  false
}

///|
pub fn parse_markdown(input : String) -> MarkdownDoc {
  let lines = lines_from_input(input)
  let n = lines.length()
  let blocks : Array[BlockNode] = []
  let mut i = 0
  while i < n {
    let line = lines[i]
    if is_blank_line(line) {
      i = i + 1
    } else {
      match parse_fence_open(line) {
        Some(info) => {
          let code_lines : Array[String] = []
          i = i + 1
          let mut closed = false
          while i < n && !closed {
            if is_fence_close(lines[i], info.fence_char, info.fence_len) {
              closed = true
              i = i + 1
            } else {
              code_lines.push(lines[i])
              i = i + 1
            }
          }
          blocks.push(CodeBlock(lang=info.lang, code=join_lines(code_lines)))
        }
        None =>
          match parse_heading_line(line) {
            Some(pair) => {
              let (level, content) = pair
              blocks.push(Heading(level~, children=parse_inlines(content)))
              i = i + 1
            }
            None =>
              if is_hr_line(line) {
                blocks.push(HorizontalRule)
                i = i + 1
              } else {
                match strip_quote_marker(line) {
                  Some(_) => {
                    let quote_lines : Array[String] = []
                    while i < n {
                      match strip_quote_marker(lines[i]) {
                        Some(stripped) => {
                          quote_lines.push(stripped)
                          i = i + 1
                        }
                        None => break
                      }
                    }
                    let inner = parse_markdown(join_lines(quote_lines))
                    blocks.push(Blockquote(inner.blocks))
                  }
                  None =>
                    if is_table_start(lines, i) {
                      let header_cells = split_table_cells(line)
                      let headers : Array[Array[InlineNode]] = []
                      for cell in header_cells {
                        headers.push(parse_inlines(cell))
                      }
                      i = i + 2
                      let rows : Array[Array[Array[InlineNode]]] = []
                      while i < n &&
                            !is_blank_line(lines[i]) &&
                            lines[i].contains("|") {
                        let cells = split_table_cells(lines[i])
                        let row : Array[Array[InlineNode]] = []
                        for col = 0; col < header_cells.length(); col = col + 1 {
                          let cell_text = if col < cells.length() {
                            cells[col]
                          } else {
                            ""
                          }
                          row.push(parse_inlines(cell_text))
                        }
                        rows.push(row)
                        i = i + 1
                      }
                      blocks.push(Table(headers~, rows~))
                    } else {
                      match parse_unordered_item(line) {
                        Some(_) => {
                          let items : Array[Array[InlineNode]] = []
                          while i < n {
                            match parse_unordered_item(lines[i]) {
                              Some(content) => {
                                let mut item_text = content
                                i = i + 1
                                while i < n &&
                                      !is_blank_line(lines[i]) &&
                                      starts_with_indent(lines[i]) &&
                                      !is_list_marker_line(lines[i]) &&
                                      !is_hr_line(lines[i]) {
                                  item_text = item_text +
                                    "\n" +
                                    lines[i].trim().to_owned()
                                  i = i + 1
                                }
                                items.push(parse_inlines(item_text))
                              }
                              None => break
                            }
                          }
                          blocks.push(BulletList(items))
                        }
                        None =>
                          match parse_ordered_item(line) {
                            Some(_) => {
                              let items : Array[Array[InlineNode]] = []
                              let mut list_start = 1
                              let mut first = true
                              while i < n {
                                match parse_ordered_item(lines[i]) {
                                  Some(info) => {
                                    if first {
                                      list_start = info.start
                                      first = false
                                    }
                                    let mut item_text = info.content
                                    i = i + 1
                                    while i < n &&
                                          !is_blank_line(lines[i]) &&
                                          starts_with_indent(lines[i]) &&
                                          !is_list_marker_line(lines[i]) &&
                                          !is_hr_line(lines[i]) {
                                      item_text = item_text +
                                        "\n" +
                                        lines[i].trim().to_owned()
                                      i = i + 1
                                    }
                                    items.push(parse_inlines(item_text))
                                  }
                                  None => break
                                }
                              }
                              blocks.push(OrderedList(start=list_start, items~))
                            }
                            None => {
                              let para_lines : Array[String] = []
                              while i < n && !is_block_terminator(lines, i) {
                                para_lines.push(lines[i].trim().to_owned())
                                i = i + 1
                              }
                              if para_lines.length() == 0 {
                                para_lines.push(line.trim().to_owned())
                                i = i + 1
                              }
                              let content = join_lines(para_lines)
                              blocks.push(Paragraph(parse_inlines(content)))
                            }
                          }
                      }
                    }
                }
              }
          }
      }
    }
  }
  { blocks, }
}
