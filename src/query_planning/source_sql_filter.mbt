///|
pub fn source_sql_filter_operations() -> Array[@environment.PushdownOperation] {
  [Filter, Projection]
}

///|
/// Visit comparisons in their original AND order. The provider selects its
/// exact typed translations from these checked field and literal pairs.
pub fn[E] visit_checked_source_filter(
  expression : @lower.Expression,
  unsupported : E,
  visit : (String, @lower.BinaryOperator, @contract.Shape, @admitted.Value) -> Result[
    Unit,
    E,
  ],
) -> Result[Unit, E] {
  let pending = [expression]
  while pending.pop() is Some(term) {
    if @lower.expression_body(term) is @lower.Many(And, terms) {
      for offset in 0..<terms.length() {
        pending.push(terms[terms.length() - 1 - offset])
      }
      continue
    }
    guard @lower.expression_body(term) is @lower.Binary(operator, left, right) &&
      @lower.expression_body(left)
      is @lower.Field(_, @relation.InputField(@schema.Unqualified(name))) &&
      @lower.expression_body(right) is @lower.Literal(literal) &&
      !@lower.expression_contract(left).nullable else {
      return Err(unsupported)
    }
    match
      visit(
        name,
        operator,
        @lower.expression_contract(left).shape,
        literal.value,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Render a conjunction of checked comparisons over one admitted source.
/// SQL keeps the original comparison residual. In particular, a provider
/// collation can admit additional text matches.
pub fn render_source_sql_filter(
  expression : @lower.Expression,
  identifier : (String) -> String,
  max_bytes : Int32,
) -> String? {
  let output = StringBuilder()
  let mut remaining = max_bytes
  let mut first = true
  let translated = visit_checked_source_filter(expression, (), (
    name,
    operator,
    shape,
    value,
  ) => {
    let op = match operator {
      @lower.Equal => "="
      @lower.Less => "<"
      @lower.LessEqual => "<="
      @lower.Greater => ">"
      @lower.GreaterEqual => ">="
      _ => return Err(())
    }
    let literal = match (shape, value) {
      (@contract.Signed64, @admitted.Signed64(value)) => value.to_string()
      (@contract.Text(_), @admitted.Text(value)) if op == "=" &&
        value.length() <= remaining &&
        value.iter().all(source_sql_unescaped_text) => "'" + value + "'"
      _ => return Err(())
    }
    let quoted = identifier(name)
    let delimiter = if first { "" } else { " AND " }
    remaining -= @utf8.encode(quoted).length() +
      op.length() +
      literal.length() +
      delimiter.length() +
      2
    if remaining < 0 {
      return Err(())
    }
    output.write_string(delimiter)
    output.write_string(quoted)
    output.write_string(" " + op + " " + literal)
    first = false
    Ok(())
  })
  if translated is Err(_) || first {
    None
  } else {
    Some(output.to_string())
  }
}

///|
fn source_sql_unescaped_text(character : Char) -> Bool {
  character >= ' ' && character <= '~' && character != '\'' && character != '\\'
}
