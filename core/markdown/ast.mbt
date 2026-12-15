///|
#derive(Eq, Debug)
pub(all) enum InlineNode {
  Text(String)
  Strong(Array[InlineNode])
  Em(Array[InlineNode])
  Strike(Array[InlineNode])
  Code(String)
  Link(label~ : Array[InlineNode], url~ : String)
  Image(alt~ : String, url~ : String)
  LineBreak
}

///|
#derive(Eq, Debug)
pub(all) enum BlockNode {
  Paragraph(Array[InlineNode])
  Heading(level~ : Int32, children~ : Array[InlineNode])
  CodeBlock(lang~ : String?, code~ : String)
  Blockquote(Array[BlockNode])
  BulletList(Array[Array[InlineNode]])
  OrderedList(start~ : Int32, items~ : Array[Array[InlineNode]])
  Table(
    headers~ : Array[Array[InlineNode]],
    rows~ : Array[Array[Array[InlineNode]]],
  )
  HorizontalRule
}

///|
#derive(Eq, Debug)
pub(all) struct MarkdownDoc {
  blocks : Array[BlockNode]
}
