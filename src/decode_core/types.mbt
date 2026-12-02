///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  MissingField
  WrongType
  UnexpectedNull
  UnknownField
  DuplicateField
  OutOfRange
  InvalidDecimal
  InvalidUnicode
  BudgetExceeded
}

///|
pub type PathSegment = @source.PathSegment

///|
/// A detached structural path and supplied source span, not a public diagnostic.
#derive(Eq, Debug)
pub(all) struct Issue {
  kind : IssueKind
  path : Array[PathSegment]
  span : @span.Span
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_nodes : Int
  max_depth : Int
  max_string_bytes : Int
  max_total_string_bytes : Int
}

///|
pub(all) enum Presence[T] {
  Missing
  ExplicitNull
  Present(T)
}

///|
/// An immutable-by-ownership tree handle. No source arrays escape admission.
struct Cursor {
  tree : Array[OwnedNode]
  index : Int
  usage : AdmissionUsage
  preparation : AdmissionPreparationData
}

///|
/// Measurements of the entire immutable tree produced by one admission.
/// Strings include field names. Depth counts containers, not scalar leaves.
#derive(Eq, Debug)
pub(all) struct AdmissionUsage {
  nodes : Int
  depth : Int
  largest_string_bytes : Int
  total_string_bytes : Int
}

///|
struct ObjectView {
  cursor : Cursor
  fields : Map[String, Int]
}

///|
pub(all) enum ValueView {
  NullValue
  BoolValue(Bool)
  NumberValue(Double)
  TextValue(String)
  ArrayValue(Array[Cursor])
  ObjectValue(ObjectView)
}

///|
priv enum Edge {
  Root
  Element(Int)
  Field(String, @span.Span)
}

///|
priv enum OwnedValue {
  Null
  Bool(Bool)
  Number(Double)
  Text(String)
  ArrayValue(Array[Int])
  ObjectValue(Array[OwnedField])
}

///|
priv struct OwnedField {
  key : String
  span : @span.Span
  index : Int
}

///|
priv struct OwnedNode {
  value : OwnedValue
  span : @span.Span
  parent : Int
  edge : Edge
}

///|
/// Continuations retain only the active input ancestry, not all pending siblings.
priv enum Work {
  Visit(@source.Node, Int, Edge, Int)
  ArrayNext(Array[@source.Node], Int, Int, Int)
  ObjectNext(Array[@source.Field], Int, Int, Int, @shape.KeyAdmission)
}
