///|
#derive(Eq, Debug)
pub(all) enum ClassItem {
  Scalar(Int32)
  Range(Int32, Int32)
  Escape(String)
}

///|
/// Child indices belong to this Pattern only; arrays returned by node_at are copies.
#derive(Eq, Debug)
pub(all) enum Node {
  Literal(Int32)
  ClassEscape(String)
  CharacterClass(Bool, Array[ClassItem])
  Dot
  Anchor(String)
  Capture(Int32, Int32)
  Sequence(Array[Int32])
  Alternation(Array[Int32])
  Repeat(Double, Double?, Int32)
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_input_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_ast_bytes : Int32
  max_ast_nodes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum Issue {
  InvalidLimits
  BudgetExceeded
  InvalidUnicode(Int32)
  NonCanonicalText
  InvalidSyntax(Int32)
  InvalidRange(Int32)
  InvalidQuantifier(Int32)
  QuantifierOutOfRange(Int32)
  NullableRepeat(Int32)
}

///|
priv struct Entry {
  node : Node
  nullable : Bool
  depth : Int32
}

///|
struct Pattern {
  entries : Array[Entry]
  root : Int32
  captures : Int32
  cid : String
  input_bytes : Int32
  ast_bytes : Int32
  ast_nodes : Int32
}

///|
pub fn root(v : Pattern) -> Int32 {
  v.root
}

///|
pub fn capture_count(v : Pattern) -> Int32 {
  v.captures
}

///|
pub fn cid(v : Pattern) -> String {
  v.cid
}

///|
pub fn node_count(v : Pattern) -> Int32 {
  v.entries.length()
}

///|
pub fn node_at(v : Pattern, index : Int32) -> Node? {
  v.entries
  .get(index)
  .map(fn(e) {
    match e.node {
      CharacterClass(n, items) => CharacterClass(n, items.copy())
      Sequence(items) => Sequence(items.copy())
      Alternation(items) => Alternation(items.copy())
      node => node
    }
  })
}

///|
pub fn nullable(v : Pattern) -> Bool {
  v.entries[v.root].nullable
}

///|
/// Input UTF-8 bytes, complete AST bytes, complete AST JSON nodes.
pub fn usage(v : Pattern) -> (Int32, Int32, Int32) {
  (v.input_bytes, v.ast_bytes, v.ast_nodes)
}
