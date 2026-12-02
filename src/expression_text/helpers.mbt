///|
type Node = @map.Node[Range]

///|
fn Parser::node_range(self : Parser, value : @map.Value[Range]) -> Range {
  let token = self.tokens[(self.pos - 1).max(0)]
  let mut start = token.start
  let mut end = token.end
  let children = match value {
    @map.Array(xs) => xs
    @map.Object(fs) => fs.map(f => f.value)
    _ => []
  }
  for child in children {
    start = start.min(child.annotation.start)
    end = end.max(child.annotation.end)
  }
  { start, end, }
}

///|
priv suberror ExpressionError {
  SyntaxFailure(Int32, Int32)
  UnknownFunction(Int32, Int32)
  InvalidArguments(Int32, Int32)
  CapacityExceeded(Int32, Int32)
}

///|
priv struct Parsed {
  node : Node
  numeric_token : Bool
  chain : String?
}

///|
priv struct Parser {
  field_references : Array[FieldReference]
  relation_references : Array[FieldReference]
  tokens : Array[Token]
  span : @value.Span
  mut pos : Int32
  mut nodes : Int32
  max_depth : Int32
  max_nodes : Int32
}

///|
fn Parser::peek(self : Parser) -> Token {
  self.tokens[self.pos]
}

///|
fn Parser::has(self : Parser, kind : TokenKind) -> Bool {
  self.peek().kind == kind
}

///|
fn Parser::advance(self : Parser) -> Token raise ExpressionError {
  let token = self.peek()
  if token.kind == Eof {
    raise SyntaxFailure(token.start, token.end)
  }
  self.pos = self.pos + 1
  token
}

///|
fn Parser::take(self : Parser, kind : TokenKind) -> Unit raise ExpressionError {
  let token = self.peek()
  if token.kind != kind {
    raise SyntaxFailure(token.start, token.end)
  }
  ignore(self.advance())
}

///|
fn Parser::node(
  self : Parser,
  value : @map.Value[Range],
) -> Node raise ExpressionError {
  if self.nodes >= self.max_nodes {
    let token = self.peek()
    raise CapacityExceeded(token.start, token.end)
  }
  self.nodes = self.nodes + 1
  { value, span: self.span, annotation: self.node_range(value), }
}

///|
fn Parser::object(
  self : Parser,
  fields : Array[(String, Node)],
) -> Node raise ExpressionError {
  self.node(
    @map.Object(
      fields.map(pair => { key: pair.0, key_span: self.span, value: pair.1, }),
    ),
  )
}

///|
fn Parser::form(
  self : Parser,
  name : String,
  value : Node,
) -> Node raise ExpressionError {
  self.object([(name, value)])
}

///|
fn Parser::arguments(
  self : Parser,
  name : String,
  args : Array[Node],
) -> Node raise ExpressionError {
  self.form(name, self.node(@map.Array(args)))
}

///|
fn parsed(node : Node) -> Parsed {
  { node, numeric_token: false, chain: None, }
}

///|
fn literal_value(node : Node) -> Node? {
  object_get(node, "literal")
}

///|
fn precedence(token : TokenKind) -> Int32 {
  match token {
    Reserved(Or) => 1
    Reserved(And) => 2
    Reserved(Is) => 4
    Punctuation(Equal | NotEqual | Less | LessEqual | Greater | GreaterEqual) =>
      5
    Reserved(In | Between | Like) => 6
    Punctuation(Concat) => 7
    Punctuation(Plus | Minus) => 8
    Punctuation(Multiply | Divide | Modulo) => 9
    Word(_)
    | QuotedName(_)
    | StringLiteral(_)
    | NumberLiteral(..)
    | Parameter(_)
    | Eof
    | Reserved(
      Not
      | Null
      | True
      | False
      | Unknown
      | Distinct
      | From
      | Case
      | When
      | Then
      | Else
      | End
      | Cast
      | As,
    )
    | Punctuation(
      OpenParen
      | CloseParen
      | OpenBracket
      | CloseBracket
      | Comma
      | Dot,
    ) => 0
  }
}
