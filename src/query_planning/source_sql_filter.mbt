///|
pub fn source_sql_filter_operations() -> Array[@environment.PushdownOperation] {
  [Filter, Projection]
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
  let pending = [expression]
  let output = StringBuilder()
  let mut remaining = max_bytes
  let mut first = true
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
      @lower.expression_body(right) is @lower.Literal(original) else {
      return None
    }
    let column = @lower.expression_contract(left)
    guard !column.nullable else { return None }
    let op = match operator {
      @lower.Equal => "="
      @lower.Less => "<"
      @lower.LessEqual => "<="
      @lower.Greater => ">"
      @lower.GreaterEqual => ">="
      _ => return None
    }
    let literal = match (column.shape, original.value) {
      (@contract.Signed64, @admitted.Signed64(value)) => value.to_string()
      (@contract.Text(_), @admitted.Text(value)) if op == "=" &&
        value.length() <= remaining &&
        value.iter().all(source_sql_unescaped_text) => "'" + value + "'"
      _ => return None
    }
    let quoted = identifier(name.to_string())
    let delimiter = if first { "" } else { " AND " }
    remaining -= @utf8.encode(quoted).length() +
      op.length() +
      literal.length() +
      delimiter.length() +
      2
    if remaining < 0 {
      return None
    }
    output.write_string(delimiter)
    output.write_string(quoted)
    output.write_string(" " + op + " " + literal)
    first = false
  }
  if first {
    None
  } else {
    Some(output.to_string())
  }
}

///|
fn source_sql_unescaped_text(character : Char) -> Bool {
  character >= ' ' && character <= '~' && character != '\'' && character != '\\'
}
