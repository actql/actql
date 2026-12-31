///|
// Clause-owned window/aggregate calls use the same bounded parsed token stream.
// Private references are AST placeholders, not user aliases or execution slots.
fn QueryParser::qualify_expression(
  self : QueryParser,
) -> (Expression, Array[Projection], Array[(NamePart, AggregateCall)]) raise QueryAbort {
  self.window_expression("aql_qualify_call_")
}

///|
// SELECT, QUALIFY and ORDER extract calls through one bounded primary callback.
// Generated names avoid every authored identifier in the original token stream.
fn QueryParser::window_expression(
  self : QueryParser,
  prefix : String,
  aggregate_prefix~ : String? = None,
  stop_before_star~ : Bool = false,
) -> (Expression, Array[Projection], Array[(NamePart, AggregateCall)]) raise QueryAbort {
  let windows : Array[Projection] = []
  let calls : Array[(NamePart, AggregateCall)] = []
  let fragment : AggregateFragment = {
    serial: self.synthetic_sources,
    syntax_nodes: 0,
  }
  let limits = self.aggregate_fragment_limits()
  let primary = fn(
    index : Int32,
    limits : ExpressionLimits,
  ) -> Result[(NamePart, Int32, Int32, Int32)?, Diagnostic] {
    let parser = self.open_aggregate_fragment(fragment, index, limits)
    let window_head = match parser.peek().value {
      Word(name) | QuotedName(name) =>
        [
          "ROW_NUMBER", "RANK", "DENSE_RANK", "PERCENT_RANK", "NTILE", "LAG", "LEAD",
          "FIRST_VALUE", "LAST_VALUE",
        ].contains(
          ascii_upper(
            if parser.peek().value is QuotedName(_) {
              parser.source.identifier(name)
            } else {
              name
            },
          ),
        ) &&
        parser.source.tokens[index + 1].value == Symbol(40)
      _ => false
    }
    let aggregate_head = parser.aggregate_head()
    if !window_head && !aggregate_head {
      return Ok(None)
    }
    try {
      let arguments : Array[(NamePart, AggregateCall)] = []
      let argument_prefix = aggregate_prefix.unwrap_or(prefix)
      let (expression, aggregate) = if aggregate_head {
        (
          None,
          Some(
            parser.aggregate(
              calls=Some(arguments),
              aggregate_prefix=argument_prefix,
            ),
          ),
        )
      } else {
        let (expression, embedded) = parser.aggregate_expression(
          argument_prefix,
        )
        arguments.append(embedded)
        (Some(expression), None)
      }
      let name = parser.fresh_producer(
        if parser.has("OVER") {
          prefix
        } else {
          aggregate_prefix.unwrap_or(prefix)
        },
      )
      if parser.has("OVER") {
        // Ordinary aggregate operands feed a window from GROUP outputs.
        // Only confirmed window calls may contain these extracted arguments.
        calls.append(arguments)
        // Ordinary aggregates in OVER are evaluated by GROUP before ANALYTIC.
        // Keep their parser-owned references in the same clause's call list.
        let window = parser.over(
          calls=Some(calls),
          aggregate_prefix=aggregate_prefix.unwrap_or(prefix),
        )
        windows.push({
          expression: None,
          aggregate: None,
          analytic: Some({ expression, aggregate, window, }),
          name: Some(name),
          star: None,
          except_columns: [],
          replacements: [],
        })
      } else if aggregate is Some(call) {
        if !arguments.is_empty() {
          raise QueryAbort(
            "Ordinary aggregate cannot contain an aggregate call",
            parser.peek().start,
          )
        }
        calls.push((name, call))
      } else {
        raise QueryAbort("Window call requires OVER", parser.peek().start)
      }
      Ok(Some(fragment.retain(parser, name)))
    } catch {
      failure => Err(self.aggregate_fragment_diagnostic(failure))
    }
  }
  match
    parse_fragment_resolved(
      self.source,
      self.index,
      limits,
      Some(primary),
      stop_before_star~,
    ) {
    Ok((expression, next, embedded_nodes)) => {
      self.finish_aggregate_fragment(fragment, expression, next, embedded_nodes)
      (expression, windows, calls)
    }
    Err(error) => raise QueryExpression(error)
  }
}
