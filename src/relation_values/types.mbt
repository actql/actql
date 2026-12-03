///|
#derive(Eq, Debug)
pub(all) struct Limits {
  max_rows : Int32
  max_work : Int32
  max_nodes : Int32
  max_text_bytes : Int32
  max_depth : Int32
}

///|
#derive(Eq, Debug)
pub(all) struct Usage {
  work : Int32
  nodes : Int32
  text_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  EmptySchema
  ForbiddenValueType
  InvalidParameterName(String)
  UnknownParameter(String)
  IncompatibleParameter(String)
  Decode(@decode.IssueKind)
  Contract(@contract.ContractIssue)
  Value(@value.IssueKind)
}

///|
pub struct Issue {
  kind : IssueKind
  source : @decode.Cursor
  path : Array[@decode.PathSegment]
  span : @span.Span
}

///|
/// Quoting is removed exactly once; a literal's nested structure stays opaque.
pub enum Cell {
  Literal(@value.CheckedValue, source~ : @decode.Cursor)
  Parameter(String, contract~ : @contract.Contract, source~ : @decode.Cursor)
}

///|
struct Row {
  source : @decode.Cursor
  cells : Array[Cell]
}

///|
struct CheckedValues {
  source : @decode.Cursor
  schema : @schema.Schema
  rows : Array[Row]
  pending : Array[Obligation]
  binding_cells : Array[BindingCell]
  usage : Usage
}

///|
/// A checked whole-cell Parameter occurrence, not a substituted wire value.
pub struct BindingCell {
  row : Int32
  column : Int32
  cell : Cell
  target : @contract.Contract
}

///|
/// O(1), indexed by pending-validation position, not by Parameter name.
/// Nonbinding obligations and invalid indices return None.
pub fn pending_binding_cell_at(
  v : CheckedValues,
  index : Int32,
) -> BindingCell? {
  if index <= 0 {
    None
  } else {
    v.binding_cells.get(index - 1)
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Obligation {
  BindCell(String)
  ResolvePublicationResources
}

///|
pub fn source(v : CheckedValues) -> @decode.Cursor {
  v.source
}

///|
pub fn output_schema(v : CheckedValues) -> @schema.Schema {
  v.schema
}

///|
pub fn row_count(v : CheckedValues) -> Int32 {
  v.rows.length()
}

///|
pub fn row_at(v : CheckedValues, i : Int32) -> Row? {
  if i < 0 || i >= v.rows.length() {
    None
  } else {
    Some(v.rows[i])
  }
}

///|
pub fn row_source(v : Row) -> @decode.Cursor {
  v.source
}

///|
pub fn cell_at(v : Row, i : Int32) -> Cell? {
  if i < 0 || i >= v.cells.length() {
    None
  } else {
    Some(v.cells[i])
  }
}

///|
pub fn cells(v : Row) -> Array[Cell] {
  v.cells.copy()
}

///|
pub fn usage(v : CheckedValues) -> Usage {
  v.usage
}

///|
pub fn pending_validations(v : CheckedValues) -> Array[Obligation] {
  v.pending.copy()
}

///|
/// O(1), without materializing the obligation array.
pub fn pending_validation_count(v : CheckedValues) -> Int32 {
  v.pending.length()
}

///|
/// O(1); invalid indices return None. Retains authored obligation order.
pub fn pending_validation_at(v : CheckedValues, index : Int32) -> Obligation? {
  v.pending.get(index)
}

///|
priv struct Budget {
  limits : Limits
  mut work : Int32
  mut nodes : Int32
  mut text : Int32
}

///|
priv suberror Stop {
  Stop(Issue)
}

///|
fn[T] fail(s : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({
    kind,
    source: s,
    path: @decode.cursor_path(s),
    span: @decode.cursor_span(s),
  })
}

///|
fn[T] decoded(
  result : Result[T, @decode.Issue],
  source : @decode.Cursor,
) -> T raise Stop {
  match result {
    Ok(v) => v
    Err(e) =>
      raise Stop({
        kind: Decode(e.kind),
        source,
        path: Array::from_fixed_array(e.path),
        span: e.span,
      })
  }
}

///|
fn spend(b : Budget, s : @decode.Cursor, n : Int32) -> Unit raise Stop {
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

///|
// Charges an iterative source walk and returns its measured traversal envelope.
fn scan(b : Budget, source : @decode.Cursor) -> Usage raise Stop {
  let (work, nodes, text) = (b.work, b.nodes, b.text)
  let stack = [(source, 0)]
  while stack.pop() is Some((s, depth)) {
    spend(b, s, 1)
    if b.nodes == 0 {
      fail(s, BudgetExceeded)
    }
    b.nodes -= 1
    match @decode.view(s) {
      TextValue(t) => charge(b, s, t)
      ArrayValue(items) => {
        if depth >= b.limits.max_depth {
          fail(s, BudgetExceeded)
        }
        spend(b, s, items.length())
        for item in items {
          stack.push((item, depth + 1))
        }
      }
      ObjectValue(obj) => {
        if depth >= b.limits.max_depth {
          fail(s, BudgetExceeded)
        }
        let names = @decode.object_field_names(s).unwrap()
        spend(b, s, names.length())
        for name in names {
          charge(b, s, name)
          stack.push((@decode.lookup(obj, name).unwrap(), depth + 1))
        }
      }
      _ => ()
    }
  }
  { work: work - b.work, nodes: nodes - b.nodes, text_bytes: text - b.text, }
}

///|
fn reserve(
  b : Budget,
  source : @decode.Cursor,
  used : Usage,
) -> Unit raise Stop {
  spend(b, source, used.work)
  if used.nodes > b.nodes || used.text_bytes > b.text {
    fail(source, BudgetExceeded)
  }
  b.nodes -= used.nodes
  b.text -= used.text_bytes
}

///|
fn contract_walk(
  b : Budget,
  source : @decode.Cursor,
  root : @contract.Contract,
  constructing : Bool,
) -> Int32 raise Stop {
  let before = b.work
  let stack = [(root, 0)]
  while stack.pop() is Some((c, depth)) {
    spend(b, source, 1)
    if depth > b.limits.max_depth {
      fail(source, BudgetExceeded)
    }
    match c.shape {
      @contract.Json | @contract.ResourceRef(..) | @contract.ContentRef(..) => {
        if constructing {
          fail(source, ForbiddenValueType)
        }
        match c.shape {
          @contract.ResourceRef(resource_kind~) =>
            charge(b, source, resource_kind)
          @contract.ContentRef(media_type=Some(media)) =>
            charge(b, source, media)
          _ => ()
        }
      }
      @contract.Array(item, ..) => stack.push((item, depth + 1))
      @contract.Object(fields) => {
        let n = @contract.field_count(fields)
        spend(b, source, n)
        for i in 0..<n {
          let f = @contract.field_at(fields, i).unwrap()
          charge(b, source, f.name)
          stack.push((f.contract, depth + 1))
        }
      }
      _ => ()
    }
  }
  before - b.work
}
