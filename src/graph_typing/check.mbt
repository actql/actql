///|
#derive(Eq, Debug)
pub(all) enum Direction {
  Incoming
  Outgoing
  Both
}

///|
pub enum Count {
  Literal(Int64)
  Parameter(String)
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidBody
  Decode(@decode.IssueKind)
  WrongCarrier(@carrier.Kind)
  InvalidCount
  IncompleteGraph
  UnsupportedGraphProfile
  UnsupportedGraphOperation
  IncompatibleGraphDomains
  UnionDefinitionIdentityMismatch(String)
  UnionKeyIdentityMismatch(String, Int32)
  UnknownDeltaField(String)
  UntypedDeltaField(String)
  InvalidDeltaType
  DeltaContractMismatch
  UnknownConstructionField(String)
  InvalidConstructionIdentity
  InvalidConstructionLabel
  DuplicateConstructionField(String)
  InvalidPropertyStrategy(String)
  UnknownMergeProperty(String)
  IncompatiblePropertyStrategy(String)
  ScopeCollision(String)
  MissingEdgeLabel
  InvalidWeight
  DuplicateMatchField(String)
  UnknownMatchField(String)
  UntypedMatchField(String)
  InvalidName(String)
  ContractMismatch(@alignment.IssueKind)
  UnknownParameter(String)
  IncompatibleParameter(String)
}

///|
pub struct Issue {
  // Original failure cursor when retained by this checker, never reconstructed.
  source : @decode.Cursor?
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
fn[T] fail(c : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({
    source: Some(c),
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
        source: None,
        kind: Decode(e.kind),
        path: Array::from_fixed_array(e.path),
        span: e.span,
      })
  }
}

///|
fn spend(b : Budget, c : @decode.Cursor, n : Int32) -> Unit raise Stop {
  if n > b.work {
    fail(c, BudgetExceeded)
  }
  b.work -= n
}

///|
fn charge(b : Budget, c : @decode.Cursor, text : String) -> Unit raise Stop {
  match @scalar.admit_utf8_length(text, b.text) {
    Ok(n) => b.text -= n
    Err(_) => fail(c, BudgetExceeded)
  }
}

///|
fn scan(b : Budget, source : @decode.Cursor) -> Unit raise Stop {
  let stack = [(source, 0)]
  while stack.pop() is Some((c, depth)) {
    if b.nodes == 0 {
      fail(c, BudgetExceeded)
    }
    b.nodes -= 1
    spend(b, c, 1)
    match @decode.view(c) {
      TextValue(text) => charge(b, c, text)
      ArrayValue(xs) => {
        if depth >= b.limits.max_depth || xs.length() > b.nodes {
          fail(c, BudgetExceeded)
        }
        for x in xs.rev_iter() {
          stack.push((x, depth + 1))
        }
      }
      ObjectValue(obj) => {
        let keys = decoded(@decode.object_field_names(c))
        if depth >= b.limits.max_depth || keys.length() > b.nodes {
          fail(c, BudgetExceeded)
        }
        for key in keys.rev_iter() {
          charge(b, c, key)
          stack.push((@decode.lookup(obj, key).unwrap(), depth + 1))
        }
      }
      _ => ()
    }
  }
}

///|
fn count(
  c : @decode.Cursor,
  parameters : Map[String, @contract.Contract],
  minimum~ : Int64 = 1L,
) -> Count raise Stop {
  if @decode.view(c) is NumberValue(number) {
    guard @scalar.read_safe_integer(number) is Some(n) && n >= minimum else {
      fail(c, InvalidCount)
    }
    return Literal(n)
  }
  let object = decoded(@decode.closed_object(c, ["$param"]))
  let name = decoded(@decode.text(decoded(@decode.required(object, "$param"))))
  let ty = match parameters.get(name) {
    Some(c) => c
    None => fail(c, UnknownParameter(name))
  }
  if ty.nullable || !(ty.shape is @contract.Number) {
    fail(c, IncompatibleParameter(name))
  }
  Parameter(name)
}
