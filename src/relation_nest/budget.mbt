///|
priv suberror Stop {
  Stop(Issue)
}

///|
priv struct Budget {
  limits : Limits
  mut work : Int32
  mut text : Int32
  mut nodes : Int32
}

///|
fn[T] fail(source : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({
    source,
    kind,
    path: @decode.cursor_path(source),
    span: @decode.cursor_span(source),
  })
}

///|
fn[T] decoded(
  value : Result[T, @decode.Issue],
  source : @decode.Cursor,
) -> T raise Stop {
  match value {
    Ok(v) => v
    Err(_) => fail(source, InvalidBody)
  }
}

///|
fn spend(
  b : Budget,
  source : @decode.Cursor,
  n~ : Int32 = 1,
) -> Unit raise Stop {
  if n < 0 || n > b.work {
    fail(source, BudgetExceeded)
  }
  b.work -= n
}

///|
fn charge(
  b : Budget,
  source : @decode.Cursor,
  name : String,
) -> Unit raise Stop {
  match @scalar.admit_utf8_length(name, b.text) {
    Ok(n) => b.text -= n
    Err(_) => fail(source, BudgetExceeded)
  }
}

///|
fn field_name(
  b : Budget,
  source : @decode.Cursor,
  name : String,
) -> Unit raise Stop {
  spend(b, source)
  let bytes = b.text
  charge(b, source, name)
  match
    @contract.object_contract(
      [(name, @contract.primitive(NumberType, nullable=false))],
      nullable=false,
      max_fields=1,
      max_name_bytes=bytes,
    ) {
    Ok(_) => ()
    Err(_) => fail(source, InvalidName(name))
  }
}

///|
fn dataflow_name(source : @decode.Cursor) -> String raise Stop {
  let name = decoded(@decode.text(source), source)
  if name == "" || @canonical.normalize_nfc_lf(name) != Ok(name) {
    fail(source, InvalidName(name))
  }
  name
}

///|
fn source_preflight(b : Budget, root : @decode.Cursor) -> Unit raise Stop {
  let budget : @decode.TypingCursorBudget[Limits] = {
    limits: b.limits,
    work: b.work,
    nodes: b.nodes,
    text: b.text,
  }
  let checked = budget.scan_charging_edges(root, b.limits.max_depth)
  b.work = budget.work
  b.nodes = budget.nodes
  b.text = budget.text
  match checked {
    Ok(_) => ()
    Err(TypingCursorBudgetExceeded(cursor)) => fail(cursor, BudgetExceeded)
    Err(TypingCursorDecodeIssue(_)) => fail(root, InvalidBody)
  }
}

///|
fn contract_preflight(
  b : Budget,
  source : @decode.Cursor,
  root : @contract.Contract,
  depth~ : Int32 = 0,
) -> Unit raise Stop {
  let remaining : @contract.PreflightBudget = { work: b.work, text: b.text, }
  let ready = remaining.charge_contracts([(root, depth)], b.limits.max_depth)
  b.work = remaining.work
  b.text = remaining.text
  if !ready {
    fail(source, BudgetExceeded)
  }
}
