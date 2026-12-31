///|
pub(all) struct Budget {
  limits : Limits
  mut work : Int32
  mut nodes : Int32
  mut text : Int32
}

///|
pub(all) suberror Stop {
  Stop(Issue)
}

///|
pub fn[T] fail(c : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({
    kind,
    path: @decode.cursor_path(c),
    span: @decode.cursor_span(c),
  })
}

///|
pub fn[T] decoded(result : Result[T, @decode.Issue]) -> T raise Stop {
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
pub fn spend(b : Budget, c : @decode.Cursor, n : Int32) -> Unit raise Stop {
  if n > b.work {
    fail(c, BudgetExceeded)
  }
  b.work -= n
}

///|
pub fn charge(b : Budget, c : @decode.Cursor, text : String) -> Unit raise Stop {
  match @scalar.admit_utf8_length(text, b.text) {
    Ok(n) => b.text -= n
    Err(_) => fail(c, BudgetExceeded)
  }
}

///|
pub fn scan(b : Budget, source : @decode.Cursor) -> Unit raise Stop {
  let budget : @decode.TypingCursorBudget[Limits] = {
    limits: b.limits,
    work: b.work,
    nodes: b.nodes,
    text: b.text,
  }
  let checked = budget.scan(source, b.limits.max_depth)
  b.work = budget.work
  b.nodes = budget.nodes
  b.text = budget.text
  match checked {
    Ok(_) => ()
    Err(TypingCursorBudgetExceeded(cursor)) => fail(cursor, BudgetExceeded)
    Err(TypingCursorDecodeIssue(issue)) => decoded(Err(issue))
  }
}
