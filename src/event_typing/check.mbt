///|
#derive(Eq, Debug)
pub(all) enum Policy {
  Drop
  Mark
}

///|
pub enum WatermarkThreshold {
  FixedThreshold(Double)
  ThresholdParameter(String)
}

///|
pub(all) enum Options {
  ToEvents
  Watermark(WatermarkThreshold, Policy)
  Dedupe(DedupeSpec)
  Session(SessionSpec)
}

///|
#derive(Eq, Debug)
pub(all) enum Obligation {
  ValidateEventValues
  ValidateUniqueIdentities
  ResolveTeaProfile
  ResolveEventResources
  WatermarkClassification
  ConvertTimestampClock
  FailOnTopTie
  BindWatermark(String)
  BindGap(String)
  SessionArithmetic
  SessionIdentity
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  Decode(@decode.IssueKind)
  WrongCarrier(@carrier.Kind)
  UnknownOutputFields
  OutputCollision(String)
  InvalidRole(@carrier.Issue)
  UnknownField(String)
  UnknownFieldType(String)
  NotKeyComparable(String)
  NotAuthorOrderable(String)
  InvalidOrder
  UnknownParameter(String)
  IncompatibleParameter(String)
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
#derive(Eq, Debug)
pub(all) struct Usage {
  work : Int32
  nodes : Int32
  text_bytes : Int32
}

///|
struct CheckedEvent {
  source : @decode.Cursor
  input : @carrier.Carrier
  output : @carrier.Carrier
  options : Options
  usage : Usage
}

///|
pub fn check_watermark(
  source : @decode.Cursor,
  input : @carrier.Carrier,
  limits : Limits,
  parameters~ : @parameter.Declarations? = None,
) -> Result[CheckedEvent, Issue] {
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
    if @carrier.kind(input) != @carrier.EventsKind {
      fail(source, WrongCarrier(@carrier.kind(input)))
    }
    let object = decoded(
      @decode.closed_object(source, ["watermark_ms", "policy"]),
    )
    let threshold = decoded(@decode.required(object, "watermark_ms"))
    let watermark = match @decode.view(threshold) {
      @decode.ObjectValue(_) => {
        let parameter = decoded(@decode.closed_object(threshold, ["$param"]))
        let name_source = decoded(@decode.required(parameter, "$param"))
        let name = decoded(@decode.text(name_source))
        let mut found = false
        if parameters is Some(declarations) {
          let count = @parameter.declaration_count(declarations)
          spend(b, threshold, count)
          for i in 0..<count {
            let declaration = @parameter.declaration_at(declarations, i).unwrap()
            charge(b, threshold, declaration.name)
            if declaration.name == name {
              let contract = declaration.parameter_type.contract
              if contract.nullable || !(contract.shape is @contract.Number) {
                fail(name_source, IncompatibleParameter(name))
              }
              found = true
            }
          }
        }
        if !found {
          fail(name_source, UnknownParameter(name))
        }
        ThresholdParameter(name)
      }
      _ => FixedThreshold(decoded(@decode.finite_number(threshold)))
    }
    let policy_source = decoded(@decode.required(object, "policy"))
    let policy = match decoded(@decode.text(policy_source)) {
      "drop" => Drop
      "mark" => Mark
      _ => fail(policy_source, InvalidBody)
    }
    guard input is @carrier.EventValue(e) else {
      fail(source, UnknownOutputFields)
    }
    let generated = [
      ("watermark_ms", @contract.NumberType),
      ("late", @contract.BooleanType),
      ("watermark_decision", @contract.StringType),
    ]
    for (name, _) in generated {
      spend(b, source, 1)
      match @carrier.lookup(e.records, Unqualified(name)) {
        Absent => ()
        Present(_) => fail(source, OutputCollision(name))
        Unknown => fail(source, UnknownOutputFields)
      }
    }
    let fields = []
    let n = @carrier.field_count(e.records)
    spend(b, source, n)
    for i in 0..<n {
      let f = @carrier.field_at(e.records, i).unwrap()
      charge(b, source, @row.reference_name(f.name))
      fields.push((f.name, f.contract))
    }
    for (name, kind) in generated {
      charge(b, source, name)
      fields.push(
        (Unqualified(name), Some(@contract.primitive(kind, nullable=false))),
      )
    }
    let records = match
      @carrier.rows(
        fields,
        field_set=@carrier.field_set(e.records),
        max_fields=fields.length(),
        max_name_bytes=limits.max_text_bytes,
      ) {
      Ok(r) => r
      Err(_) => fail(source, BudgetExceeded)
    }
    let output = match
      @carrier.events(records, id=e.identity.name, time=e.time.name) {
      Ok(c) => c
      Err(_) => fail(source, InvalidBody)
    }
    Ok({
      source,
      input,
      output,
      options: Watermark(watermark, policy),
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
pub fn source(v : CheckedEvent) -> @decode.Cursor {
  v.source
}

///|
pub fn input(v : CheckedEvent) -> @carrier.Carrier {
  v.input
}

///|
pub fn output(v : CheckedEvent) -> @carrier.Carrier {
  v.output
}

///|
pub fn watermark(v : CheckedEvent) -> Double? {
  match v.options {
    Watermark(FixedThreshold(n), _) => Some(n)
    Watermark(ThresholdParameter(_), _) => None
    ToEvents | Dedupe(_) | Session(_) => None
  }
}

///|
pub fn policy(v : CheckedEvent) -> Policy? {
  match v.options {
    Watermark(_, p) => Some(p)
    ToEvents | Dedupe(_) | Session(_) => None
  }
}

///|
pub fn options(v : CheckedEvent) -> Options {
  v.options
}

///|
pub fn usage(v : CheckedEvent) -> Usage {
  v.usage
}

///|
pub fn pending_validations(v : CheckedEvent) -> Array[Obligation] {
  let out = []
  pending_validations_each(v, item => out.push(item))
  out
}

///|
// One bounded enumeration rule shared by copied and indexed reads.
fn pending_validations_each(
  v : CheckedEvent,
  emit : (Obligation) -> Unit,
) -> Unit {
  emit(ValidateEventValues)
  emit(ValidateUniqueIdentities)
  emit(ResolveTeaProfile)
  emit(ResolveEventResources)
  if v.options is Watermark(_, _) {
    emit(WatermarkClassification)
    if v.options is Watermark(ThresholdParameter(name), _) {
      emit(BindWatermark(name))
    }
  }
  if v.options is Dedupe(_) {
    emit(FailOnTopTie)
  }
  if v.options is Session(s) {
    emit(SessionArithmetic)
    emit(SessionIdentity)
    if s.gap is @temporal.Parameter(name, ..) {
      emit(BindGap(name))
    }
    if s.timestamp {
      emit(ConvertTimestampClock)
    }
  }
  if v.output is @carrier.EventValue(e) &&
    e.clock_encoding == @carrier.UtcTimestamp {
    if !(v.options is Session(s) && s.timestamp) {
      emit(ConvertTimestampClock)
    }
  }
}

///|
/// O(1), independent of input data size; no obligation array is materialized.
pub fn pending_validation_count(v : CheckedEvent) -> Int32 {
  let mut count = 0
  pending_validations_each(v, _ => count += 1)
  count
}

///|
/// O(1), without copying the obligation array; invalid indices return None.
pub fn pending_validation_at(v : CheckedEvent, index : Int32) -> Obligation? {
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
