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
  path : FixedArray[PathSegment]
  span : @span.Span
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_nodes : Int32
  max_depth : Int32
  max_string_bytes : Int32
  max_total_string_bytes : Int32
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
  index : Int32
  usage : AdmissionUsage
  preparation : AdmissionPreparationData
}

///|
/// Measurements of the entire immutable tree produced by one admission.
/// Strings include field names. Depth counts containers, not scalar leaves.
#derive(Eq, Debug)
pub(all) struct AdmissionUsage {
  nodes : Int32
  depth : Int32
  largest_string_bytes : Int32
  total_string_bytes : Int32
}

///|
struct ObjectView {
  cursor : Cursor
  fields : Map[String, Int32]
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
  Element(Int32)
  Field(String, @span.Span)
}

///|
priv enum OwnedValue {
  Null
  Bool(Bool)
  Number(Double)
  Text(String)
  ArrayValue(Array[Int32])
  ObjectValue(Array[OwnedField])
}

///|
priv struct OwnedField {
  key : String
  span : @span.Span
  index : Int32
}

///|
priv struct OwnedNode {
  value : OwnedValue
  span : @span.Span
  parent : Int32
  edge : Edge
  path_depth : Int32
}

///|
/// Continuations retain only the active input ancestry, not all pending siblings.
priv enum Work {
  Visit(@source.Node, Int32, Edge, Int32)
  ArrayNext(Array[@source.Node], Int32, Int32, Int32)
  ObjectNext(Array[@source.Field], Int32, Int32, Int32, @shape.KeyAdmission)
}
