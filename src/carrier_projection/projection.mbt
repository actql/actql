///|
#derive(Eq, Debug)
pub(all) enum Operation {
  Events
  Vectors
  NodeRows
  EdgeRows
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  WrongCarrier(@carrier.Kind)
  IncompleteGraph
  UnsupportedGraphOperation
  OutputCollision(@row.FieldName)
  OutputTypeConflict(@row.FieldName)
  UnknownDefinition(String)
  UnknownLabel(String)
}

///|
pub struct Issue {
  kind : IssueKind
  path : Array[@decode.PathSegment]
  span : @span.Span
}

///|
pub(all) struct Limits {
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
struct CheckedProjection {
  operation : Operation
  source : @decode.Cursor
  input : @carrier.Carrier
  output : @carrier.Carrier
  usage : Usage
  definition : String?
  label : String?
}

///|
fn issue(source : @decode.Cursor, kind : IssueKind) -> Issue {
  {
    kind,
    path: @decode.cursor_path(source),
    span: @decode.cursor_span(source),
  }
}

///|
/// Explicit Carrier-to-Relation projection. Preserve only admitted semantic
/// field knowledge; do not synthesize physical backend columns or proofs.
/// Limits cover this source and field inspection, not already-owned children.
pub fn check(
  operation : Operation,
  source : @decode.Cursor,
  input : @carrier.Carrier,
  limits : Limits,
) -> Result[CheckedProjection, Issue] {
  if limits.max_work < 0 ||
    limits.max_nodes < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_depth < 0 {
    return Err(issue(source, InvalidLimits))
  }
  if limits.max_work == 0 || limits.max_nodes == 0 {
    return Err(issue(source, BudgetExceeded))
  }
  if operation != NodeRows &&
    operation != EdgeRows &&
    @decode.boolean(source) != Ok(true) {
    return Err(issue(source, InvalidBody))
  }
  let expected = match operation {
    Events => @carrier.EventsKind
    Vectors => @carrier.VectorsKind
    NodeRows | EdgeRows => @carrier.GraphKind
  }
  if @carrier.kind(input) != expected {
    return Err(issue(source, WrongCarrier(@carrier.kind(input))))
  }
  if operation == NodeRows || operation == EdgeRows {
    return check_graph_rows(operation, source, input, limits)
  }
  let records = match input {
    @carrier.EventValue(e) => e.records
    @carrier.VectorValue(v) => @carrier.vector_records(v)
    @carrier.Opaque(_) => @carrier.unknown_rows()
    _ => return Err(issue(source, WrongCarrier(@carrier.kind(input))))
  }
  let count = @carrier.field_count(records)
  if count > limits.max_work - 1 {
    return Err(issue(source, BudgetExceeded))
  }
  let mut text = limits.max_text_bytes
  for i in 0..<count {
    let name = @row.reference_name(@carrier.field_at(records, i).unwrap().name)
    match @scalar.admit_utf8_length(name, text) {
      Ok(size) => text -= size
      Err(_) => return Err(issue(source, BudgetExceeded))
    }
  }
  Ok({
    operation,
    source,
    input,
    output: @carrier.relation(records),
    usage: {
      work: count + 1,
      nodes: 1,
      text_bytes: limits.max_text_bytes - text,
    },
    definition: None,
    label: None,
  })
}

///|
pub fn operation(value : CheckedProjection) -> Operation {
  value.operation
}

///|
pub fn source(value : CheckedProjection) -> @decode.Cursor {
  value.source
}

///|
pub fn input(value : CheckedProjection) -> @carrier.Carrier {
  value.input
}

///|
pub fn output(value : CheckedProjection) -> @carrier.Carrier {
  value.output
}

///|
pub fn usage(value : CheckedProjection) -> Usage {
  value.usage
}

///|
/// Resolved definition selector; None can still carry a label selector.
pub fn selected_definition(value : CheckedProjection) -> String? {
  value.definition
}

///|
/// Deterministic admitted spelling of the selected label, not sampled row data.
pub fn selected_label(value : CheckedProjection) -> String? {
  value.label
}
