///|
#derive(Eq, Debug)
pub(all) enum FrameBoundary {
  UnboundedPreceding
  Preceding(CountValue)
  CurrentRow
  Following(CountValue)
  UnboundedFollowing
}

///|
pub struct RowsFrame {
  start : FrameBoundary
  end : FrameBoundary
  source : @decode.Cursor
}

///|
pub enum AnalyticFunction {
  RowNumber
  Rank
  DenseRank
  PercentRank
  Ntile(CountValue)
  Lag(argument~ : Int32, offset~ : CountValue, fallback~ : Int32?)
  Lead(argument~ : Int32, offset~ : CountValue, fallback~ : Int32?)
  FirstValue(argument~ : Int32)
  LastValue(argument~ : Int32)
  Aggregate(CheckedAggregate)
}

///|
pub struct AnalyticCall {
  name : String
  source : @decode.Cursor
  function : AnalyticFunction
  result : @contract.Contract
}

///|
struct CheckedAnalytic {
  partition : Array[KeyField]
  order : Array[OrderTerm]
  frame : RowsFrame?
  calls : Array[AnalyticCall]
  validation_calls : Map[Int32, Int32]
}

///|
pub fn analytic(value : CheckedOperation) -> CheckedAnalytic? {
  value.analytic
}

///|
pub fn analytic_partition(value : CheckedAnalytic) -> Array[KeyField] {
  value.partition.copy()
}

///|
pub fn analytic_partition_count(value : CheckedAnalytic) -> Int32 {
  value.partition.length()
}

///|
pub fn analytic_partition_at(
  value : CheckedAnalytic,
  index : Int32,
) -> KeyField? {
  value.partition.get(index)
}

///|
pub fn analytic_call_for_validation(
  value : CheckedAnalytic,
  index : Int32,
) -> AnalyticCall? {
  value.validation_calls.get(index).bind(i => value.calls.get(i))
}

///|
/// Authored peer keys, never implicitly extended with position tie-breakers.
pub fn analytic_order(value : CheckedAnalytic) -> Array[OrderTerm] {
  value.order.copy()
}

///|
/// Indexed authored peer terms, without position-completion identity terms.
pub fn analytic_term_count(value : CheckedOperation) -> Int32 {
  value.analytic.map(a => a.order.length()).unwrap_or(0)
}

///|
pub fn analytic_term_at(value : CheckedOperation, index : Int32) -> OrderTerm? {
  value.analytic.bind(a => a.order.get(index))
}

///|
pub fn analytic_frame(value : CheckedAnalytic) -> RowsFrame? {
  value.frame
}

///|
pub fn analytic_calls(value : CheckedAnalytic) -> Array[AnalyticCall] {
  value.calls.copy()
}

///|
pub fn analytic_call_count(value : CheckedAnalytic) -> Int32 {
  value.calls.length()
}

///|
pub fn analytic_call_at(
  value : CheckedAnalytic,
  index : Int32,
) -> AnalyticCall? {
  value.calls.get(index)
}

///|
fn analytic_aggregate_needs_order(value : CheckedAggregate) -> Bool {
  aggregate_function(value) is (ArrayAgg | StringAgg | First | Last)
}

///|
/// An ordered default aggregate reads every peer as a member. Only a ROWS
/// frame or a call selecting positions needs total-order completion.
pub fn analytic_function_needs_position(
  value : AnalyticFunction,
  explicit_frame : Bool,
) -> Bool {
  match value {
    Rank | DenseRank | PercentRank => false
    Aggregate(aggregate) =>
      explicit_frame || analytic_aggregate_needs_order(aggregate)
    _ => true
  }
}

///|
fn frame_boundary(
  b : Budget,
  source : @decode.Cursor,
  parameters : Map[String, @contract.Contract],
  pending : Array[PendingValidation],
) -> FrameBoundary raise Stop {
  spend(b, source)
  match @decode.view(source) {
    TextValue(name) =>
      match name {
        "unbounded_preceding" => UnboundedPreceding
        "current_row" => CurrentRow
        "unbounded_following" => UnboundedFollowing
        _ => fail(source, InvalidFrame)
      }
    _ => {
      let obj = decoded(
        @decode.closed_object(source, ["preceding", "following"]),
        source,
      )
      match
        (@decode.lookup(obj, "preceding"), @decode.lookup(obj, "following")) {
        (Some(s), None) => Preceding(row_count(b, s, 1L, parameters, pending))
        (None, Some(s)) => Following(row_count(b, s, 1L, parameters, pending))
        _ => fail(source, InvalidFrame)
      }
    }
  }
}

///|
fn boundary_class(value : FrameBoundary) -> Int32 {
  match value {
    UnboundedPreceding => 0
    Preceding(_) => 1
    CurrentRow => 2
    Following(_) => 3
    UnboundedFollowing => 4
  }
}

///|
fn read_frame(
  b : Budget,
  source : @decode.Cursor,
  parameters : Map[String, @contract.Contract],
  pending : Array[PendingValidation],
) -> RowsFrame raise Stop {
  let obj = decoded(@decode.closed_object(source, ["start", "end"]), source)
  let start = frame_boundary(
    b,
    decoded(@decode.required(obj, "start"), source),
    parameters,
    pending,
  )
  let end = frame_boundary(
    b,
    decoded(@decode.required(obj, "end"), source),
    parameters,
    pending,
  )
  if start is UnboundedFollowing ||
    end is UnboundedPreceding ||
    boundary_class(start) > boundary_class(end) {
    fail(source, InvalidFrame)
  }
  match (start, end) {
    (Preceding(a), Preceding(z)) | (Following(a), Following(z)) =>
      match (a, z) {
        (Literal(a), Literal(z)) =>
          if (start is Preceding(_) && a < z) ||
            (start is Following(_) && a > z) {
            fail(source, InvalidFrame)
          }
        _ => if a != z { pending.push({ kind: BoundFrameOrder, source, }) }
      }
    _ => ()
  }
  { start, end, source, }
}

///|
fn check_analytic(
  b : Budget,
  body : @decode.Cursor,
  input : @schema.Schema,
  visible : Map[String, (@contract.Contract, ReferenceTarget)],
  parameters : @parameter.Declarations?,
  parameter_types : Map[String, @contract.Contract],
  bindings : Array[Binding],
  pending : Array[PendingValidation],
) -> (CheckedAnalytic, Array[(@schema.FieldName, @contract.Contract)]) raise Stop {
  let obj = decoded(
    @decode.closed_object(body, [
      "partition_by", "order_by", "functions", "frame",
    ]),
    body,
  )
  let partition = row_keys(
    b,
    decoded(@decode.required(obj, "partition_by"), body),
    visible,
    unique=false,
  )
  let order_source = decoded(@decode.required(obj, "order_by"), body)
  let order = row_order(b, order_source, visible)
  let frame = @decode.lookup(obj, "frame").map(s => {
    read_frame(b, s, parameter_types, pending)
  })
  let source = decoded(@decode.required(obj, "functions"), body)
  let funcs = decoded(@decode.open_object(source), source)
  let names = decoded(@decode.object_field_names(source), source)
  if names.is_empty() {
    fail(source, EmptyBody)
  }
  spend(b, source, count=names.length())
  names.sort_by(@canonical.compare_utf16)
  let fields : Array[(@schema.FieldName, @contract.Contract)] = []
  for i in 0..<@schema.field_count(input) {
    spend(b, body)
    let f = @schema.field_at(input, i).unwrap()
    fields.push((f.name, f.contract))
  }
  let calls : Array[AnalyticCall] = []
  let validation_calls : Map[Int32, Int32] = Map([])
  let mut has_frame_call = false
  let mut needs_position = false
  for name in names {
    let s = @decode.lookup(funcs, name).unwrap()
    let validation_start = pending.length()
    field_name(b, s, name)
    if visible.contains(name) {
      fail(s, InputCollision(name))
    }
    let call = decoded(@decode.open_object(s), s)
    let fn_source = decoded(@decode.required(call, "fn"), s)
    let fn_name = decoded(@decode.text(fn_source), fn_source)
    let (function, result) = match fn_name {
      "row_number" | "rank" | "dense_rank" | "percent_rank" => {
        ignore(decoded(@decode.closed_object(s, ["fn"]), s))
        let fn_value = match fn_name {
          "row_number" => AnalyticFunction::RowNumber
          "rank" => AnalyticFunction::Rank
          "dense_rank" => AnalyticFunction::DenseRank
          _ => AnalyticFunction::PercentRank
        }
        (fn_value, @contract.primitive(NumberType, nullable=false))
      }
      "ntile" => {
        ignore(decoded(@decode.closed_object(s, ["fn", "buckets"]), s))
        let buckets = row_count(
          b,
          decoded(@decode.required(call, "buckets"), s),
          1L,
          parameter_types,
          pending,
        )
        (Ntile(buckets), @contract.primitive(Signed64Type, nullable=false))
      }
      "lag" | "lead" | "first_value" | "last_value" => {
        let navigation = fn_name == "lag" || fn_name == "lead"
        ignore(
          decoded(
            @decode.closed_object(
              s,
              if navigation {
                ["fn", "expr", "offset", "default"]
              } else {
                ["fn", "expr"]
              },
            ),
            s,
          ),
        )
        let expr_source = decoded(@decode.required(call, "expr"), s)
        let binding = expression(b, expr_source, None, visible, parameters)
        let mut result = @contract.with_nullability(
          @typing.result_type(binding.expression),
          true,
        )
        let argument = bindings.length()
        bindings.push(binding)
        let fn_value = if navigation {
          let offset = match @decode.lookup(call, "offset") {
            Some(s) => row_count(b, s, 0L, parameter_types, pending)
            None => Literal(1L)
          }
          let fallback = @decode.lookup(call, "default").map(source => {
            // A navigation default has no row scope. Parameters remain the
            // original invocation's bound values, just as for other roots.
            let binding = expression(
              b,
              source,
              None,
              Map([]),
              parameters,
              root_null_context=Some(result),
            )
            let fallback_contract = @typing.result_type(binding.expression)
            let (joined, used) = @contract.join_nullability_usage(
              result,
              fallback_contract,
              b.work,
            ) catch {
              _ => fail(source, BudgetExceeded)
            }
            spend(b, source, count=used)
            guard joined is Some(joined) else {
              fail(
                source,
                InvalidAggregateArgument("navigation default domain"),
              )
            }
            result = joined
            let index = bindings.length()
            bindings.push(binding)
            index
          })
          if fn_name == "lag" {
            AnalyticFunction::Lag(argument~, offset~, fallback~)
          } else {
            AnalyticFunction::Lead(argument~, offset~, fallback~)
          }
        } else {
          has_frame_call = true
          if fn_name == "first_value" {
            AnalyticFunction::FirstValue(argument~)
          } else {
            AnalyticFunction::LastValue(argument~)
          }
        }
        (fn_value, result)
      }
      _ => {
        let agg = check_aggregate(
          b,
          name,
          s,
          visible,
          parameters,
          parameter_types,
          bindings,
          pending,
          analytic=true,
        )
        has_frame_call = true
        (AnalyticFunction::Aggregate(agg), agg.result)
      }
    }
    let explicit_frame = frame is Some(_)
    if order.is_empty() &&
      (
        explicit_frame ||
        !(function is Aggregate(_)) ||
        analytic_function_needs_position(function, explicit_frame)
      ) {
      fail(order_source, InvalidOrder)
    }
    needs_position = needs_position ||
      analytic_function_needs_position(function, explicit_frame)
    fields.push((@schema.Unqualified(name), result))
    spend(b, s, count=pending.length() - validation_start)
    for index in validation_start..<pending.length() {
      validation_calls[index] = calls.length()
    }
    calls.push({ name, source: s, function, result, })
  }
  if !has_frame_call && frame is Some(_) {
    fail(body, InvalidFrame)
  }
  pending.push({ kind: AnalyticPeerOrder, source: order_source, })
  if needs_position {
    pending.push({ kind: AnalyticPositionOrder, source: order_source, })
  }
  pending.push({ kind: AnalyticFrameDemand, source: body, })
  pending.push({ kind: AnalyticEnvelope, source: body, })
  ({ partition, order, frame, calls, validation_calls, }, fields)
}
