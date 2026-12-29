///|
pub enum Endpoint {
  Literal(String)
  Parameter(String)
}

///|
#derive(Eq, Debug)
pub(all) enum Obligation {
  BindTimestamp(String)
  BindStep(String)
  ValidateRange
  CheckedArithmetic
  ResolveRowBound
  ResolveResources
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  Decode(@decode.IssueKind)
  InvalidTimestamp
  UnknownParameter(String)
  IncompatibleParameter(String)
  ReversedRange
  Temporal(@temporal.IssueKind)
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
  max_depth : Int32
  max_text_bytes : Int32
}

///|
pub(all) struct Usage {
  work : Int32
  nodes : Int32
  text_bytes : Int32
}

///|
struct CheckedSeries {
  output : @carrier.Carrier
  row_count : Int64?
  source : @decode.Cursor
  start : Endpoint
  end : Endpoint
  step : @temporal.Milliseconds
  usage : Usage
}

///|
fn endpoint(
  b : Budget,
  c : @decode.Cursor,
  params : Map[String, @contract.ParameterType],
) -> Endpoint raise Stop {
  spend(b, c, 1)
  if @decode.view(c) is TextValue(text) {
    let checked = @value.admit(
      @contract.primitive(TimestampType, nullable=false),
      c,
      { max_nodes: 1, max_depth: 0, max_text_bytes: 30, },
    )
    if checked is Err(_) {
      fail(c, InvalidTimestamp)
    }
    return Literal(text)
  }
  let object = decoded(@decode.closed_object(c, ["$param"]))
  let name = decoded(@decode.text(decoded(@decode.required(object, "$param"))))
  let ty = match params.get(name) {
    Some(t) => t
    None => fail(c, UnknownParameter(name))
  }
  if ty.contract.nullable || !(ty.contract.shape is @contract.Timestamp) {
    fail(c, IncompatibleParameter(name))
  }
  Parameter(name)
}

///|
pub fn check(
  source : @decode.Cursor,
  parameters : @parameter.Declarations?,
  limits : Limits,
) -> Result[CheckedSeries, Issue] {
  try {
    if limits.max_work < 0 ||
      limits.max_nodes < 0 ||
      limits.max_depth < 0 ||
      limits.max_text_bytes < 0 {
      fail(source, InvalidLimits)
    }
    let b : Budget = {
      limits,
      work: limits.max_work,
      nodes: limits.max_nodes,
      text: limits.max_text_bytes,
    }
    scan(b, source)
    let params : Map[String, @contract.ParameterType] = Map([])
    if parameters is Some(ds) {
      let n = @parameter.declaration_count(ds)
      spend(b, source, n)
      for i in 0..<n {
        let d = @parameter.declaration_at(ds, i).unwrap()
        charge(b, source, d.name)
        params[d.name] = d.parameter_type
      }
    }
    let object = decoded(
      @decode.closed_object(source, ["start", "end", "step"]),
    )
    let start = endpoint(b, decoded(@decode.required(object, "start")), params)
    let end_source = decoded(@decode.required(object, "end"))
    let end = endpoint(b, end_source, params)
    if start is Literal(a) &&
      end is Literal(z) &&
      @value.compare_timestamp_text(a, z) == Some(1) {
      fail(end_source, ReversedRange)
    }
    let step = match
      @temporal.read_milliseconds(
        decoded(@decode.required(object, "step")),
        PositiveMilliseconds,
        parameters,
        {
          max_work: b.work,
          max_nodes: b.nodes,
          max_depth: limits.max_depth,
          max_text_bytes: b.text,
        },
      ) {
      Ok(v) => v
      Err(e) =>
        raise Stop({
          kind: Temporal(e.kind),
          path: e.path.copy(),
          span: e.span,
        })
    }
    let u = @temporal.milliseconds_usage(step)
    b.work -= u.work
    b.nodes -= u.nodes
    b.text -= u.text_bytes
    spend(b, source, 2)
    charge(b, source, "time")
    if b.nodes < 1 {
      fail(source, BudgetExceeded)
    }
    b.nodes -= 1
    let output = output_contract()
    Ok({
      output,
      row_count: known_count(start, end, @temporal.milliseconds_value(step)),
      source,
      start,
      end,
      step: @temporal.milliseconds_value(step),
      usage: {
        work: limits.max_work - b.work,
        nodes: limits.max_nodes - b.nodes,
        text_bytes: limits.max_text_bytes - b.text,
      },
    })
  } catch {
    Stop(e) => Err(e)
  }
}

///|
pub fn start(v : CheckedSeries) -> Endpoint {
  v.start
}

///|
pub fn end(v : CheckedSeries) -> Endpoint {
  v.end
}

///|
pub fn step(v : CheckedSeries) -> @temporal.Milliseconds {
  v.step
}

///|
pub fn source(v : CheckedSeries) -> @decode.Cursor {
  v.source
}

///|
pub fn usage(v : CheckedSeries) -> Usage {
  v.usage
}

///|
fn output_contract() -> @carrier.Carrier {
  @carrier.relation(
    @carrier.rows(
      [
        (
          Unqualified("time"),
          Some(@contract.primitive(TimestampType, nullable=false)),
        ),
      ],
      field_set=Closed,
      max_fields=1,
      max_name_bytes=4,
    ).unwrap(),
  )
}

///|
pub fn output(v : CheckedSeries) -> @carrier.Carrier {
  v.output
}

///|
pub fn pending_validations(v : CheckedSeries) -> Array[Obligation] {
  let out = []
  pending_validations_each(v, item => out.push(item))
  out
}

///|
// One bounded enumeration rule shared by copied and indexed reads.
fn pending_validations_each(
  v : CheckedSeries,
  emit : (Obligation) -> Unit,
) -> Unit {
  emit(ValidateRange)
  emit(CheckedArithmetic)
  emit(ResolveResources)
  if v.row_count is None {
    emit(ResolveRowBound)
  }
  for value in [v.start, v.end] {
    if value is Parameter(name) {
      emit(BindTimestamp(name))
    }
  }
  if v.step is @temporal.Parameter(name, ..) {
    emit(BindStep(name))
  }
}

///|
/// O(1), independent of input data size; no obligation array is materialized.
pub fn pending_validation_count(v : CheckedSeries) -> Int32 {
  let mut count = 0
  pending_validations_each(v, _ => count += 1)
  count
}

///|
/// O(1), without copying the obligation array; invalid indices return None.
pub fn pending_validation_at(v : CheckedSeries, index : Int32) -> Obligation? {
  if index < 0 {
    return None
  }
  let mut count = 0
  let mut found = None
  pending_validations_each(v, item => {
    if count == index {
      found = Some(item)
    }
    count += 1
  })
  found
}

///|
type Budget = @decode.TypingCursorBudget[Limits]

///|
priv suberror Stop {
  Stop(Issue)
}

///|
fn[T] fail(c : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({
    kind,
    path: @decode.cursor_path(c),
    span: @decode.cursor_span(c),
  })
}

///|
fn[T] decoded(result : Result[T, @decode.Issue]) -> T raise Stop {
  match result {
    Ok(v) => v
    Err(e) =>
      raise Stop({
        kind: Decode(e.kind),
        path: Array::from_fixed_array(e.path),
        span: e.span,
      })
  }
}

///|
fn spend(b : Budget, c : @decode.Cursor, n : Int32) -> Unit raise Stop {
  if !b.spend_work(n) {
    fail(c, BudgetExceeded)
  }
}

///|
fn charge(b : Budget, c : @decode.Cursor, text : String) -> Unit raise Stop {
  if !b.charge_text(text) {
    fail(c, BudgetExceeded)
  }
}

///|
fn scan(b : Budget, source : @decode.Cursor) -> Unit raise Stop {
  match b.scan(source, b.limits.max_depth) {
    Ok(_) => ()
    Err(TypingCursorBudgetExceeded(cursor)) => fail(cursor, BudgetExceeded)
    Err(TypingCursorDecodeIssue(issue)) => decoded(Err(issue))
  }
}
