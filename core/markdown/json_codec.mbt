///|
/// Wire JSON codecs for the Markdown AST. Kept in a separate file so that
/// parser-only consumers can stay independent of JSON parsing helpers.

///|
fn inlines_to_json(nodes : Array[InlineNode]) -> Json {
  let arr : Array[Json] = []
  for node in nodes {
    arr.push(node.to_wire_json())
  }
  Json::array(arr)
}

///|
fn inline_rows_to_json(rows : Array[Array[InlineNode]]) -> Json {
  let arr : Array[Json] = []
  for row in rows {
    arr.push(inlines_to_json(row))
  }
  Json::array(arr)
}

///|
fn table_rows_to_json(rows : Array[Array[Array[InlineNode]]]) -> Json {
  let arr : Array[Json] = []
  for row in rows {
    arr.push(inline_rows_to_json(row))
  }
  Json::array(arr)
}

///|
fn blocks_to_json(blocks : Array[BlockNode]) -> Json {
  let arr : Array[Json] = []
  for block in blocks {
    arr.push(block.to_wire_json())
  }
  Json::array(arr)
}

///|
pub fn InlineNode::to_wire_json(self : InlineNode) -> Json {
  let m : Map[String, Json] = Map([])
  match self {
    Text(text) => {
      m.set("type", Json::string("text"))
      m.set("text", Json::string(text))
    }
    Strong(children) => {
      m.set("type", Json::string("strong"))
      m.set("children", inlines_to_json(children))
    }
    Em(children) => {
      m.set("type", Json::string("em"))
      m.set("children", inlines_to_json(children))
    }
    Strike(children) => {
      m.set("type", Json::string("strike"))
      m.set("children", inlines_to_json(children))
    }
    Code(code) => {
      m.set("type", Json::string("code"))
      m.set("code", Json::string(code))
    }
    Link(label~, url~) => {
      m.set("type", Json::string("link"))
      m.set("url", Json::string(url))
      m.set("children", inlines_to_json(label))
    }
    Image(alt~, url~) => {
      m.set("type", Json::string("image"))
      m.set("alt", Json::string(alt))
      m.set("url", Json::string(url))
    }
    LineBreak => m.set("type", Json::string("line_break"))
  }
  Json::object(m)
}

///|
pub fn BlockNode::to_wire_json(self : BlockNode) -> Json {
  let m : Map[String, Json] = Map([])
  match self {
    Paragraph(children) => {
      m.set("type", Json::string("paragraph"))
      m.set("children", inlines_to_json(children))
    }
    Heading(level~, children~) => {
      m.set("type", Json::string("heading"))
      m.set("level", Json::number(level.to_double()))
      m.set("children", inlines_to_json(children))
    }
    CodeBlock(lang~, code~) => {
      m.set("type", Json::string("code_block"))
      let lang_json = match lang {
        Some(l) => Json::string(l)
        None => Json::null()
      }
      m.set("lang", lang_json)
      m.set("code", Json::string(code))
    }
    Blockquote(blocks) => {
      m.set("type", Json::string("blockquote"))
      m.set("blocks", blocks_to_json(blocks))
    }
    BulletList(items) => {
      m.set("type", Json::string("bullet_list"))
      m.set("items", inline_rows_to_json(items))
    }
    OrderedList(start~, items~) => {
      m.set("type", Json::string("ordered_list"))
      m.set("start", Json::number(start.to_double()))
      m.set("items", inline_rows_to_json(items))
    }
    Table(headers~, rows~) => {
      m.set("type", Json::string("table"))
      m.set("headers", inline_rows_to_json(headers))
      m.set("rows", table_rows_to_json(rows))
    }
    HorizontalRule => m.set("type", Json::string("hr"))
  }
  Json::object(m)
}

///|
pub fn MarkdownDoc::to_wire_json(self : MarkdownDoc) -> Json {
  let m : Map[String, Json] = Map([])
  m.set("blocks", blocks_to_json(self.blocks))
  Json::object(m)
}
