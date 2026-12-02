///|
/// An admitted checked contract. Construction is private; views are read-only.
pub struct Contract {
  nullable : Bool
  shape : Shape
}

///|
pub enum Shape {
  Text(TextLimits)
  Number
  Boolean
  Timestamp
  Date
  Json
  Decimal(precision~ : Int32, scale~ : Int32)
  Array(Contract, max_items~ : Int64?)
  Object(Fields)
  Vector(dimensions~ : Double)
  ResourceRef(resource_kind~ : String)
  ContentRef(media_type~ : String?)
  Signed64
  Bytes
}

///|
#derive(Eq, Debug)
pub struct TextLimits {
  min_length : Int64?
  max_codepoints : Int64?
  max_utf8_bytes : Int64?
  enumeration : TextEnumeration?
}

///|
/// Ordered checked data, not a public mutable array or a distinct value kind.
#derive(Eq, Debug)
struct TextEnumeration {
  values : Array[String]
}

///|
pub struct Field {
  name : String
  contract : Contract
}

///|
struct Fields {
  values : Array[Field]
  // Immutable aggregate from the constructor's original UTF-8 admission.
  name_bytes : Int32
}

///|
pub fn fields(value : Fields) -> Array[Field] {
  value.values.copy()
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_nodes : Int32
  max_depth : Int32
  max_text_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ContractIssue {
  UnknownType(String)
  InvalidFieldName(String)
  NonCanonicalText
  InvalidUnicode
  InvalidFixedField
  InvalidRange
  BudgetExceeded
}

///|
#derive(Eq, Debug)
pub(all) enum AdmissionError {
  InvalidLimits
  Decode(@decode.Issue)
  ContractIssue(
    ContractIssue,
    path~ : Array[@decode.PathSegment],
    span~ : @span.Span,
  )
}

///|
priv suberror Abort {
  Abort(AdmissionError)
}

///|
#derive(Eq, Debug)
pub(all) suberror RelationError {
  InvalidRelationLimit
  RelationLimit
}
