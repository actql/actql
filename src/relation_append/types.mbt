///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_work : Int32
  max_text_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct Usage {
  work : Int32
  text_bytes : Int32
  nodes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ContractSegment {
  Item
  Field(String)
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  InvalidName(String)
  MissingField(@schema.Side, @schema.FieldName)
  IncompatibleContracts(@schema.FieldName, Array[ContractSegment])
}

///|
pub struct Issue {
  kind : IssueKind
  source : @decode.Cursor
  path : Array[@decode.PathSegment]
  span : @span.Span
}

///|
#derive(Eq, Debug)
pub(all) enum Obligation {
  ValidateInputRows
  PreserveLeftThenRightOrder
  ResolveOutputEnvelope
  ResolveIdentityAndCompleteness
}

///|
/// Local schema positions, not physical row offsets or semantic identities.
pub struct Alignment {
  field : @schema.FieldName
  left_index : Int32
  right_index : Int32
}

///|
struct CheckedAppend {
  source : @decode.Cursor
  with_name : String
  left : @schema.Schema
  right : @schema.Schema
  output : @schema.Schema
  alignment : Array[Alignment]
  usage : Usage
}

///|
pub fn source(v : CheckedAppend) -> @decode.Cursor {
  v.source
}

///|
pub fn with_name(v : CheckedAppend) -> String {
  v.with_name
}

///|
pub fn input_schema(v : CheckedAppend, side : @schema.Side) -> @schema.Schema {
  if side == Left {
    v.left
  } else {
    v.right
  }
}

///|
pub fn output_schema(v : CheckedAppend) -> @schema.Schema {
  v.output
}

///|
pub fn alignment(v : CheckedAppend) -> Array[Alignment] {
  v.alignment.copy()
}

///|
/// Bounded positional view used by typed lowering. The checked append remains
/// the authority; callers cannot mutate or reconstruct its alignment table.
pub fn alignment_at(
  v : CheckedAppend,
  index : Int32,
) -> (@schema.FieldName, Int32, Int32)? {
  v.alignment
  .get(index)
  .map(value => (value.field, value.left_index, value.right_index))
}

///|
pub fn usage(v : CheckedAppend) -> Usage {
  v.usage
}

///|
pub fn pending_validations(_v : CheckedAppend) -> Array[Obligation] {
  let out = []
  for i in 0..<pending_validation_count(_v) {
    out.push(pending_validation_at(_v, i).unwrap())
  }
  out
}

///|
/// O(1), without materializing the obligation array.
pub fn pending_validation_count(_v : CheckedAppend) -> Int32 {
  4
}

///|
/// O(1); invalid indices return None. Retains authored obligation order.
pub fn pending_validation_at(_v : CheckedAppend, index : Int32) -> Obligation? {
  match index {
    0 => Some(ValidateInputRows)
    1 => Some(PreserveLeftThenRightOrder)
    2 => Some(ResolveOutputEnvelope)
    3 => Some(ResolveIdentityAndCompleteness)
    _ => None
  }
}

///|
priv struct Budget {
  limits : Limits
  mut work : Int32
  mut text : Int32
  mut nodes : Int32
}

///|
priv suberror Stop {
  Stop(Issue)
}

///|
fn[T] fail(s : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({
    source: s,
    kind,
    path: @decode.cursor_path(s),
    span: @decode.cursor_span(s),
  })
}

///|
fn spend(b : Budget, s : @decode.Cursor, n~ : Int32 = 1) -> Unit raise Stop {
  if n < 0 || n > b.work {
    fail(s, BudgetExceeded)
  }
  b.work -= n
}

///|
fn charge(b : Budget, s : @decode.Cursor, text : String) -> Unit raise Stop {
  match @scalar.admit_utf8_length(text, b.text) {
    Ok(n) => b.text -= n
    Err(_) => fail(s, BudgetExceeded)
  }
}
