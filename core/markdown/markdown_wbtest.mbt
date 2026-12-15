///|
test "headings and paragraphs" {
  let doc = parse_markdown(
    "# Title\n\n###### Small\n\n## Closed ##\n\n####### Not heading",
  )
  assert_eq(doc.blocks, [
    Heading(level=1, children=[Text("Title")]),
    Heading(level=6, children=[Text("Small")]),
    Heading(level=2, children=[Text("Closed")]),
    Paragraph([Text("####### Not heading")]),
  ])
}

///|
test "paragraph soft line breaks and inline spans" {
  let doc = parse_markdown("Hello **world**!\nSecond `line`")
  assert_eq(doc.blocks, [
    Paragraph([
      Text("Hello "),
      Strong([Text("world")]),
      Text("!"),
      LineBreak,
      Text("Second "),
      Code("line"),
    ]),
  ])
}

///|
test "inline emphasis, strike, and nesting" {
  let doc = parse_markdown(
    "**bold** and *italic* and ~~strike~~ and __under__ and _em_",
  )
  assert_eq(doc.blocks, [
    Paragraph([
      Strong([Text("bold")]),
      Text(" and "),
      Em([Text("italic")]),
      Text(" and "),
      Strike([Text("strike")]),
      Text(" and "),
      Strong([Text("under")]),
      Text(" and "),
      Em([Text("em")]),
    ]),
  ])
  assert_eq(parse_markdown("**bold *italic* end**").blocks, [
    Paragraph([Strong([Text("bold "), Em([Text("italic")]), Text(" end")])]),
  ])
  assert_eq(parse_markdown("***both***").blocks, [
    Paragraph([Em([Strong([Text("both")])])]),
  ])
  // Intraword underscores are not emphasis.
  assert_eq(parse_markdown("snake_case_name").blocks, [
    Paragraph([Text("snake_case_name")]),
  ])
}

///|
test "backslash escapes" {
  let doc = parse_markdown("\\*not italic\\* \\[x\\] \\`code\\`")
  assert_eq(doc.blocks, [Paragraph([Text("*not italic* [x] `code`")])])
}

///|
test "links, images, and unsafe URL rejection" {
  assert_eq(parse_markdown("[OpenAI](https://openai.com)").blocks, [
    Paragraph([Link(label=[Text("OpenAI")], url="https://openai.com")]),
  ])
  assert_eq(parse_markdown("[secure](http://example.com)").blocks, [
    Paragraph([Link(label=[Text("secure")], url="http://example.com")]),
  ])
  assert_eq(parse_markdown("[local](/cards/1)").blocks, [
    Paragraph([Text("local")]),
  ])
  assert_eq(parse_markdown("[mail](mailto:help@example.com)").blocks, [
    Paragraph([Text("mail")]),
  ])
  assert_eq(parse_markdown("![diagram](https://example.com/a.png)").blocks, [
    Paragraph([Image(alt="diagram", url="https://example.com/a.png")]),
  ])
  assert_eq(parse_markdown("![local](/pic.png)").blocks, [
    Paragraph([Text("local")]),
  ])
  assert_eq(parse_markdown("[bad](javascript:alert(1))").blocks, [
    Paragraph([Text("bad")]),
  ])
  assert_eq(parse_markdown("![bad](javascript:alert(1))").blocks, [
    Paragraph([Text("bad")]),
  ])
  assert_eq(
    parse_markdown("[x](data:text/html,<script>alert(1)</script>)").blocks,
    [Paragraph([Text("x")])],
  )
  assert_eq(parse_markdown("[x](  JaVaScRiPt:foo)").blocks, [
    Paragraph([Text("x")]),
  ])
  assert_eq(parse_markdown("[x](vbscript:msgbox(1))").blocks, [
    Paragraph([Text("x")]),
  ])
  assert_eq(parse_markdown("[x](//evil.example/path)").blocks, [
    Paragraph([Text("x")]),
  ])
}

///|
test "sanitize_url allows only http and https URLs" {
  assert_eq(
    sanitize_url("https://example.com/a"),
    Some("https://example.com/a"),
  )
  assert_eq(sanitize_url("http://example.com"), Some("http://example.com"))
  assert_eq(sanitize_url("HTTP://example.com"), Some("HTTP://example.com"))
  assert_eq(sanitize_url("\t https://ok.test \n"), Some("https://ok.test"))
  assert_eq(sanitize_url("javascript:alert(1)"), None)
  assert_eq(sanitize_url("java\tscript:alert(1)"), None)
  assert_eq(sanitize_url("  JaVaScRiPt:foo"), None)
  assert_eq(sanitize_url("data:text/html,<script>"), None)
  assert_eq(sanitize_url("data:text/html,hi"), None)
  assert_eq(sanitize_url("vbscript:msgbox(1)"), None)
  assert_eq(sanitize_url("mailto:test@example.com"), None)
  assert_eq(sanitize_url("mailto:a@b.com"), None)
  assert_eq(sanitize_url("/relative/path"), None)
  assert_eq(sanitize_url("  /relative/path \t"), None)
  assert_eq(sanitize_url("/\\evil.com"), None)
  assert_eq(sanitize_url("//evil.com"), None)
  assert_eq(sanitize_url("//evil.example/x"), None)
  assert_eq(sanitize_url("https:///bad"), None)
  assert_eq(sanitize_url("https://\\evil"), None)
  assert_eq(sanitize_url("https://?x"), None)
  assert_eq(sanitize_url("https://#x"), None)
  assert_eq(sanitize_url("https://example.com/a b"), None)
  assert_eq(sanitize_url("ftp://example.com"), None)
  assert_eq(sanitize_url("file:///etc/passwd"), None)
  assert_eq(sanitize_url("blob:https://example.com/x"), None)
  assert_eq(sanitize_url("   "), None)
  assert_eq(sanitize_url(""), None)
  assert_eq(sanitize_url("https://"), None)
}

///|
test "raw HTML is literal text" {
  assert_eq(parse_markdown("<script>alert(1)</script>").blocks, [
    Paragraph([Text("<script>alert(1)</script>")]),
  ])
  assert_eq(parse_markdown("Hello <img src=x onerror=alert(1)> world").blocks, [
    Paragraph([Text("Hello <img src=x onerror=alert(1)> world")]),
  ])
  assert_eq(parse_markdown("<b>bold</b>").blocks, [
    Paragraph([Text("<b>bold</b>")]),
  ])
}

///|
test "fenced code blocks" {
  let doc = parse_markdown(
    "```moonbit\nlet x = 1\n// hi\n```\n\n~~~\nplain text\n~~~\n\n```\nunclosed fence",
  )
  assert_eq(doc.blocks, [
    CodeBlock(lang=Some("moonbit"), code="let x = 1\n// hi"),
    CodeBlock(lang=None, code="plain text"),
    CodeBlock(lang=None, code="unclosed fence"),
  ])
}

///|
test "lists, blockquotes, horizontal rules" {
  let doc = parse_markdown(
    "- one\n- two\n\n3. third\n4. fourth\n\n> quoted *text*\n> continued\n\n---",
  )
  assert_eq(doc.blocks, [
    BulletList([[Text("one")], [Text("two")]]),
    OrderedList(start=3, items=[[Text("third")], [Text("fourth")]]),
    Blockquote([
      Paragraph([
        Text("quoted "),
        Em([Text("text")]),
        LineBreak,
        Text("continued"),
      ]),
    ]),
    HorizontalRule,
  ])
  assert_eq(parse_markdown("* a\n+ b").blocks, [
    BulletList([[Text("a")], [Text("b")]]),
  ])
}

///|
test "nested blockquotes" {
  let doc = parse_markdown("> outer\n> > inner\n> after")
  assert_eq(doc.blocks, [
    Blockquote([
      Paragraph([Text("outer")]),
      Blockquote([Paragraph([Text("inner")])]),
      Paragraph([Text("after")]),
    ]),
  ])
}

///|
test "GFM pipe tables" {
  let doc = parse_markdown(
    "| Name | Value |\n| --- | :---: |\n| **A** | `x` |\n| B | 2 |",
  )
  assert_eq(doc.blocks, [
    Table(headers=[[Text("Name")], [Text("Value")]], rows=[
      [[Strong([Text("A")])], [Code("x")]],
      [[Text("B")], [Text("2")]],
    ]),
  ])
  let doc2 = parse_markdown("A | B\n--- | ---\n1 | 2")
  assert_eq(doc2.blocks, [
    Table(headers=[[Text("A")], [Text("B")]], rows=[[[Text("1")], [Text("2")]]]),
  ])
}

///|
test "Spanish starter deck cards and Unicode" {
  let doc = parse_markdown(
    "¿Qué onda? 😀 **México** *está* `genial`\n\n- Mañana\n- Niño\n\n# ¿Cómo estás?",
  )
  assert_eq(doc.blocks, [
    Paragraph([
      Text("¿Qué onda? 😀 "),
      Strong([Text("México")]),
      Text(" "),
      Em([Text("está")]),
      Text(" "),
      Code("genial"),
    ]),
    BulletList([[Text("Mañana")], [Text("Niño")]]),
    Heading(level=1, children=[Text("¿Cómo estás?")]),
  ])
}

///|
test "unclosed delimiters fuzz cases" {
  assert_eq(parse_markdown("**unclosed").blocks, [
    Paragraph([Text("**unclosed")]),
  ])
  assert_eq(parse_markdown("`unclosed").blocks, [Paragraph([Text("`unclosed")])])
  assert_eq(parse_markdown("[unclosed").blocks, [Paragraph([Text("[unclosed")])])
  assert_eq(parse_markdown("![unclosed").blocks, [
    Paragraph([Text("![unclosed")]),
  ])
  assert_eq(parse_markdown("![bad](javascript:alert(1)").blocks, [
    Paragraph([Text("![bad](javascript:alert(1)")]),
  ])
  assert_eq(parse_markdown("~~unclosed").blocks, [
    Paragraph([Text("~~unclosed")]),
  ])
  assert_eq(parse_markdown("*unclosed").blocks, [Paragraph([Text("*unclosed")])])
  assert_eq(parse_markdown("_unclosed").blocks, [Paragraph([Text("_unclosed")])])
  assert_eq(parse_markdown("__unclosed").blocks, [
    Paragraph([Text("__unclosed")]),
  ])
  assert_eq(parse_markdown("[a](unclosed").blocks, [
    Paragraph([Text("[a](unclosed")]),
  ])
  assert_eq(parse_markdown("[[[[[").blocks, [Paragraph([Text("[[[[[")])])
  assert_eq(parse_markdown("***").blocks, [HorizontalRule])
}

///|
test "wire json codec shapes" {
  let doc = parse_markdown(
    "# Hi\n\n- a\n- b\n\n| H |\n| --- |\n| v |\n\n```js\nx\n```",
  )
  match doc.to_wire_json() {
    Object(root) =>
      match root.get("blocks") {
        Some(Array(blocks)) => {
          assert_eq(blocks.length(), 4)
          match blocks[0] {
            Object(heading) => {
              match heading.get("type") {
                Some(String(t)) => assert_eq(t, "heading")
                _ => fail("expected heading type")
              }
              match heading.get("level") {
                Some(Number(n, ..)) => assert_eq(n.to_int(), 1)
                _ => fail("expected heading level")
              }
            }
            _ => fail("expected heading object")
          }
          match blocks[3] {
            Object(code_block) => {
              match code_block.get("type") {
                Some(String(t)) => assert_eq(t, "code_block")
                _ => fail("expected code_block type")
              }
              match code_block.get("lang") {
                Some(String(lang)) => assert_eq(lang, "js")
                _ => fail("expected lang string")
              }
            }
            _ => fail("expected code_block object")
          }
        }
        _ => fail("expected blocks array")
      }
    _ => fail("expected root object")
  }
  let imgs = Image(alt="x", url="https://e").to_wire_json()
  match imgs {
    Object(m) => {
      match m.get("type") {
        Some(String(t)) => assert_eq(t, "image")
        _ => fail("expected image")
      }
      match m.get("alt") {
        Some(String(s)) => assert_eq(s, "x")
        _ => fail("expected alt")
      }
    }
    _ => fail("expected image object")
  }
  let hr = HorizontalRule.to_wire_json()
  match hr {
    Object(m) =>
      match m.get("type") {
        Some(String(t)) => assert_eq(t, "hr")
        _ => fail("expected hr")
      }
    _ => fail("expected hr object")
  }
  let br = LineBreak.to_wire_json()
  match br {
    Object(m) =>
      match m.get("type") {
        Some(String(t)) => assert_eq(t, "line_break")
        _ => fail("expected line_break")
      }
    _ => fail("expected line_break object")
  }
}
