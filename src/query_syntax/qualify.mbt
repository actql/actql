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
  let serial = [self.synthetic_sources]
  let syntax_nodes = [0]
  let limits = {
    ..self.limits.expression,
    max_nodes: self.limits.expression.max_nodes - self.expression_nodes,
    max_work: self.limits.expression.max_work.min(
      self.limits.max_work - self.work,
    ),
  }
  let primary = fn(
    index : Int32,
    limits : ExpressionLimits,
  ) -> Result[(NamePart, Int32, Int32, Int32)?, Diagnostic] {
    let parser : QueryParser = {
      source: self.source,
      limits: {
        ..self.limits,
        expression: limits,
        max_work: limits.max_work,
        max_syntax_nodes: self.limits.max_syntax_nodes -
        self.syntax_nodes -
        syntax_nodes[0],
      },
      index,
      work: 0,
      expression_nodes: 0,
      syntax_nodes: 0,
      source_depth: 0,
      synthetic_sources: serial[0],
      binding_scopes: [],
    }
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
      serial[0] = parser.synthetic_sources
      syntax_nodes[0] += parser.syntax_nodes
      Ok(Some((name, parser.index, parser.work, parser.expression_nodes)))
    } catch {
      QueryExpression(error) => Err(error)
      QueryAggregateOrderRequired(at) =>
        Err({
          issue: AggregateOrderRequired,
          span: Some(
            @origin.span(@origin.range(self.source.document, at, at).unwrap()),
          ),
        })
      QueryAbort(message, at) =>
        Err({
          issue: Syntax(message),
          span: Some(
            @origin.span(@origin.range(self.source.document, at, at).unwrap()),
          ),
        })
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
      self.spend(expression.work)
      self.expression_nodes += expression.nodes.length() + embedded_nodes
      self.syntax_nodes += syntax_nodes[0]
      self.index = next
      self.synthetic_sources = serial[0]
      (expression, windows, calls)
    }
    Err(error) => raise QueryExpression(error)
  }
}
