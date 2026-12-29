///|
fn query_limits() -> @query_syntax.QueryLimits {
  {
    lexical: limits(),
    expression: expression_limits(),
    max_syntax_nodes: 100,
    max_cte_count: 20,
    max_work: 10000,
  }
}

///|
test "SQL grouping and Pipe aggregation retain their distinct column scopes" {
  for
    (text, scope) in [
      (
        "SELECT id, COUNT(*) AS n FROM records GROUP BY id",
        @query_syntax.GroupingScope::SqlSelect,
      ),
      (
        "FROM records |> AGGREGATE COUNT(*) AS n GROUP BY id",
        @query_syntax.GroupingScope::PipeAggregate([None], []),
      ),
    ] {
    let query = @query_syntax.parse_query(text, query_limits()).unwrap()
    match @query_syntax.operation_at(query, 0) {
      Some(Group(keys, _, actual)) => {
        assert_true(actual == scope)
        assert_eq(keys.length(), 1)
        keys.clear()
      }
      _ => fail("expected common aggregation with explicit source scope")
    }
    match @query_syntax.operation_at(query, 0) {
      Some(Group(keys, _, actual)) => {
        assert_true(actual == scope)
        assert_eq(keys.length(), 1)
      }
      _ => fail("query accessor must retain scope and its independent keys")
    }
  }
}

///|
test "Pipe current range syntax remains available after projection" {
  for
    text in [
      "FROM records AS old |> AS `current` |> SELECT current.id AS id |> WHERE id > 1 |> EXTEND id + 1 AS next |> SELECT next, id |> ORDER BY id",
      "FROM records AS old |> SET id = amount, amount = id |> SELECT id AS new_id, amount AS new_amount, old.id AS original_id, old.amount AS original_amount |> ORDER BY original_id",
    ] {
    match @query_syntax.parse_query(text, query_limits()) {
      Ok(_) => ()
      Err({ issue: Syntax(message), .. }) => fail(message)
      Err(_) => fail("query limit")
    }
  }
}

///|
test "SQL and Pipe query pair preserves ordered operations" {
  let sql = @query_syntax.parse_query(
    "SELECT id, customer_id, amount FROM orders WHERE status = 'open' ORDER BY amount DESC, id ASC;",
    query_limits(),
  ).unwrap()
  let pipe = @query_syntax.parse_query(
    "FROM orders |> WHERE status = 'open' |> SELECT id, customer_id, amount |> ORDER BY amount DESC, id ASC;",
    query_limits(),
  ).unwrap()
  for query in [sql, pipe] {
    assert_eq(@query_syntax.relation(query), [
      { value: "orders", quoted: false, },
    ])
    assert_eq(@query_syntax.operation_count(query), 3)
    match @query_syntax.operation_at(query, 0) {
      Some(Where(predicate)) =>
        assert_true(
          @query_syntax.expression_node(
            predicate,
            @query_syntax.expression_root(predicate),
          ).unwrap().kind
          is Binary("=", _, _),
        )
      _ => fail("expected source filter")
    }
    match @query_syntax.operation_at(query, 1) {
      Some(Select(columns, false)) => {
        assert_eq(columns.length(), 3)
        let names = ["id", "customer_id", "amount"]
        for index in 0..<names.length() {
          match columns[index].expression {
            Some(expression) =>
              assert_eq(
                @query_syntax.expression_node(
                  expression,
                  @query_syntax.expression_root(expression),
                ).unwrap().kind,
                Reference([{ value: names[index], quoted: false, }]),
              )
            None => fail("expected explicit projected column")
          }
        }
      }
      _ => fail("expected projection")
    }
    match @query_syntax.operation_at(query, 2) {
      Some(Order(terms)) => {
        assert_eq(terms.length(), 2)
        assert_eq(terms[0].direction, "desc")
        assert_eq(terms[0].nulls, "last")
        assert_eq(terms[1].direction, "asc")
        assert_eq(terms[1].nulls, "first")
      }
      _ => fail("expected total sort")
    }
  }
}

///|
test "query source clauses reject partial and unsupported input" {
  for
    text in [
      "SELECT a FROM", "SELECT a FROM t WHERE", "SELECT a FROM t ORDER BY", "SELECT a FROM t LIMIT -1",
      "SELECT a FROM t LIMIT 1.5", "SELECT a FROM t ORDER BY a; SELECT b FROM t",
      "FROM t |> DELETE a", "SELECT 1 AS x JOIN t ON TRUE",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "incomplete NEAREST and standalone KEEP reject with original spans" {
  for
    source in [
      "FROM records |> NEAREST records KEEP (id) AS neighbor", "FROM records |> KEEP (id)",
    ] {
    match
      @query_syntax.parse_query(
        source,
        query_limits(),
        source_path="scope.pipe",
      ) {
      Err({ issue: Syntax(message), span: Some(span), }) => {
        assert_true(message != "")
        assert_eq(span.source_path, "scope.pipe")
        assert_eq(span.start_line, 1)
        assert_true(span.start_column >= 17)
      }
      _ => fail("KEEP must not produce an unchecked Program")
    }
  }
  // These words are not newly reserved identifiers outside operator position.
  assert_true(
    @query_syntax.parse_query(
      "SELECT infer, nearest, keep FROM records",
      query_limits(),
    )
    is Ok(_),
  )
}

///|
test "query construction charges syntax nodes and work at exact limits" {
  let text = "SELECT id FROM rows ORDER BY id"
  let admitted = @query_syntax.parse_query(text, {
    ..query_limits(),
    max_syntax_nodes: 2,
  }).unwrap()
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_syntax_nodes: 1, })
    is Err(_),
  )
  let work = @query_syntax.query_work(admitted)
  assert_true(work > 0)
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_work: work, })
    is Ok(_),
  )
  assert_true(
    @query_syntax.parse_query(text, { ..query_limits(), max_work: work - 1, })
    is Err(_),
  )
}

///|
test "query diagnostics point into the original Unicode source" {
  let text = "--😀\r\nSELECT id FROM rows LIMIT 0"
  match
    @query_syntax.parse_query(text, query_limits(), source_path="query.sql") {
    Err({ issue: Syntax(_), span: Some(span), }) => {
      assert_eq(span.source_path, "query.sql")
      assert_eq(span.start_line, 2)
      assert_eq(span.start_column, 27)
    }
    _ => fail("expected a bounded LIMIT diagnostic")
  }
}

///|
test "noncorrelated FROM subqueries keep bounded dataflow and source alias" {
  let sql = @query_syntax.parse_query(
    "SELECT s.id FROM (SELECT id FROM orders WHERE id > 1) AS s",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(sql), 1)
  assert_eq(@query_syntax.relation(sql), [
    @query_syntax.query_binding_at(sql, 0).unwrap().name,
  ])
  assert_eq(
    @query_syntax.relation_alias(sql),
    Some({ value: "s", quoted: false, }),
  )
  assert_eq(
    @query_syntax.relation(
      @query_syntax.query_binding_at(sql, 0).unwrap().query,
    ),
    [{ value: "orders", quoted: false, }],
  )
  let ordered = @query_syntax.parse_query(
    "SELECT s.id FROM (SELECT id FROM orders ORDER BY id LIMIT 2) AS s",
    query_limits(),
  ).unwrap()
  assert_eq(
    @query_syntax.operation_count(
      @query_syntax.query_binding_at(ordered, 0).unwrap().query,
    ),
    3,
  )
  let pipe = @query_syntax.parse_query(
    "FROM (SELECT id FROM orders WHERE id > 1) AS s |> SELECT s.id",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(pipe), 1)
  assert_eq(
    @query_syntax.relation_alias(pipe),
    @query_syntax.relation_alias(sql),
  )
  let nested = @query_syntax.parse_query(
    "SELECT outer_rows.id FROM (SELECT inner_rows.id FROM (SELECT id FROM orders) AS inner_rows) AS outer_rows",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(nested), 2)
  assert_eq(
    @query_syntax.relation(
      @query_syntax.query_binding_at(nested, 1).unwrap().query,
    ),
    [@query_syntax.query_binding_at(nested, 0).unwrap().name],
  )
  assert_true(
    @query_syntax.parse_query(
      "SELECT outer_rows.id FROM (SELECT inner_rows.id FROM (SELECT id FROM orders) AS inner_rows) AS outer_rows",
      { ..query_limits(), max_cte_count: 1, },
    )
    is Err(_),
  )
  let unaliased = @query_syntax.parse_query(
    "SELECT id FROM (SELECT id FROM orders)",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(unaliased), 1)
  assert_eq(@query_syntax.relation_alias(unaliased), None)
  assert_eq(@query_syntax.relation(unaliased), [
    @query_syntax.query_binding_at(unaliased, 0).unwrap().name,
  ])
  assert_eq(
    @query_syntax.relation(
      @query_syntax.query_binding_at(unaliased, 0).unwrap().query,
    ),
    [{ value: "orders", quoted: false, }],
  )
  let reserved = @query_syntax.parse_query(
    "WITH aql_query_source_0 AS (SELECT id FROM orders) SELECT s.id FROM (SELECT id FROM aql_query_source_0) AS s",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(reserved), 2)
  assert_eq(
    @query_syntax.query_binding_at(reserved, 0).unwrap().name.value,
    "aql_query_source_0",
  )
  assert_eq(
    @query_syntax.query_binding_at(reserved, 1).unwrap().name.value,
    "aql_query_source_1",
  )
}

///|
test "LIMIT and OFFSET admit only exact safe integers" {
  let query = @query_syntax.parse_query(
    "SELECT id FROM orders LIMIT 9007199254740991 OFFSET 9007199254740991",
    query_limits(),
  ).unwrap()
  match
    @query_syntax.operation_at(query, @query_syntax.operation_count(query) - 1) {
    Some(Limit(count, offset)) => {
      assert_true(count is Integer(9007199254740991L))
      assert_true(offset is Integer(9007199254740991L))
    }
    _ => fail("expected admitted LIMIT")
  }
  for
    text in [
      "SELECT id FROM orders LIMIT 0", "SELECT id FROM orders LIMIT 9007199254740992",
      "SELECT id FROM orders LIMIT 1 OFFSET 9007199254740992", "SELECT id FROM orders LIMIT 1.5",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "SQL set operators keep explicit multiplicity and final ordering" {
  let parsed = @query_syntax.parse_query(
    "SELECT a, b FROM left_rows UNION ALL SELECT c, d FROM right_rows ORDER BY a LIMIT 4",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.set_part_count(parsed), 1)
  let part = @query_syntax.set_part_at(parsed, 0).unwrap()
  assert_eq((part.kind, part.duplicates, part.by_name), ("union", "all", false))
  assert_eq(@query_syntax.relation(part.right), [
    { value: "right_rows", quoted: false, },
  ])
  assert_eq(@query_syntax.final_operation_count(parsed), 2)
  assert_true(@query_syntax.final_operation_at(parsed, 0) is Some(Order(_)))
  assert_true(
    @query_syntax.final_operation_at(parsed, 1)
    is Some(Limit(Integer(4L), Integer(0L))),
  )
  let named = @query_syntax.parse_query(
    "SELECT a, b FROM left_rows INTERSECT DISTINCT BY NAME SELECT b, a FROM left_rows",
    query_limits(),
  ).unwrap()
  assert_true(@query_syntax.set_part_at(named, 0).unwrap().by_name)
  for
    text in [
      "SELECT a FROM left_rows INTERSECT ALL SELECT a FROM left_rows", "SELECT a FROM left_rows UNION SELECT a FROM left_rows",
      "SELECT a FROM left_rows UNION ALL SELECT a FROM left_rows EXCEPT DISTINCT SELECT a FROM left_rows",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "OVER syntax rejects unknown windows and unsupported frame kinds" {
  for
    text in [
      "SELECT ROW_NUMBER() OVER w AS pos FROM rows", "SELECT ROW_NUMBER() OVER (ORDER BY id RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS pos FROM rows",
      "SELECT ROW_NUMBER() OVER (ORDER BY id GROUPS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS pos FROM rows",
      "SELECT ROW_NUMBER() OVER (ORDER BY id ROWS BETWEEN CURRENT ROW AND CURRENT ROW EXCLUDE CURRENT ROW) AS pos FROM rows",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "OVER syntax preserves partial specifications and unused WINDOW declarations" {
  let parsed = @query_syntax.parse_query(
    "SELECT ROW_NUMBER() OVER (PARTITION BY id) AS pos FROM rows",
    query_limits(),
  ).unwrap()
  guard @query_syntax.operation_at(parsed, 0) is Some(Analytic(projections)) else {
    fail("analytic operation")
  }
  let window = projections[0].analytic.unwrap().window
  assert_eq(window.partition_by.length(), 1)
  assert_eq(window.order_by.length(), 0)
  assert_true(window.reference is None)
  let unused = @query_syntax.parse_query(
    "SELECT ROW_NUMBER() OVER (ORDER BY id) AS pos FROM rows WINDOW w AS (ORDER BY id)",
    query_limits(),
  ).unwrap()
  guard @query_syntax.operation_at(unused, 0) is Some(Analytic(retained)) else {
    fail("retained analytic operation")
  }
  assert_eq(retained[0].analytic.unwrap().window.order_by.length(), 1)
  assert_eq(@query_syntax.operation_count(unused), 2)
}

///|
test "Pipe set inputs are parenthesized and retain final ordering" {
  let parsed = @query_syntax.parse_query(
    "FROM left_rows |> SELECT a, b |> UNION ALL (SELECT c, d FROM right_rows) |> ORDER BY a |> LIMIT 4",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.set_part_count(parsed), 1)
  let part = @query_syntax.set_part_at(parsed, 0).unwrap()
  assert_eq((part.kind, part.duplicates, part.by_name), ("union", "all", false))
  assert_eq(@query_syntax.final_operation_count(parsed), 2)
  for text in ["FROM left_rows |> UNION ALL SELECT c, d FROM right_rows"] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "SQL JOIN retains qualifier and equality condition" {
  let query = @query_syntax.parse_query(
    "SELECT l.a AS a, r.d AS d FROM left_rows AS l LEFT JOIN right_rows AS r ON l.a = r.c",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.join_part_count(query), 1)
  let part = @query_syntax.join_part_at(query, 0).unwrap()
  assert_eq(part.kind, "left")
  assert_eq(part.relation, [{ value: "right_rows", quoted: false, }])
  assert_eq(part.source_alias, Some({ value: "r", quoted: false, }))
  assert_true(part.on is Some(_))
  let implicit_alias = @query_syntax.parse_query(
    "SELECT l.a AS a, r.d AS d FROM left_rows l JOIN right_rows r ON l.a = r.c",
    query_limits(),
  ).unwrap()
  assert_eq(
    @query_syntax.join_part_at(implicit_alias, 0).unwrap().kind,
    "inner",
  )
  assert_eq(
    @query_syntax.relation_alias(implicit_alias),
    Some({ value: "l", quoted: false, }),
  )
  assert_eq(
    @query_syntax.join_part_at(implicit_alias, 0).unwrap().source_alias,
    Some({ value: "r", quoted: false, }),
  )
  let piped = @query_syntax.parse_query(
    "FROM left_rows AS l |> LEFT JOIN right_rows AS r ON l.a = r.c |> SELECT l.a AS a, r.d AS d",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.join_part_count(piped), 1)
  assert_eq(@query_syntax.join_part_at(piped, 0).unwrap().kind, "left")
  assert_true(
    @query_syntax.parse_query(
      "SELECT l.a FROM left_rows AS l JOIN right_rows AS r ON l.a > r.c",
      query_limits(),
    )
    is Ok(_),
  )
}

///|
test "SQL RIGHT JOIN retains its source order aliases and equality condition" {
  for
    text in [
      "SELECT l.a FROM left_rows AS l RIGHT JOIN right_rows AS r ON l.a = r.c", "SELECT l.a FROM left_rows AS l RIGHT OUTER JOIN right_rows AS r ON l.a = r.c",
    ] {
    let query = @query_syntax.parse_query(text, query_limits()).unwrap()
    assert_eq(@query_syntax.relation(query), [
      { value: "left_rows", quoted: false, },
    ])
    assert_eq(
      @query_syntax.relation_alias(query),
      Some({ value: "l", quoted: false, }),
    )
    assert_eq(@query_syntax.join_part_count(query), 1)
    let part = @query_syntax.join_part_at(query, 0).unwrap()
    assert_eq(part.kind, "right")
    assert_eq(part.relation, [{ value: "right_rows", quoted: false, }])
    assert_eq(part.source_alias, Some({ value: "r", quoted: false, }))
    let on = part.on.unwrap()
    match
      @query_syntax.expression_node(on, @query_syntax.expression_root(on)).unwrap().kind {
      Binary("=", left, right) => {
        assert_eq(
          @query_syntax.expression_node(on, left).unwrap().kind,
          Reference([
            { value: "l", quoted: false, },
            { value: "a", quoted: false, },
          ]),
        )
        assert_eq(
          @query_syntax.expression_node(on, right).unwrap().kind,
          Reference([
            { value: "r", quoted: false, },
            { value: "c", quoted: false, },
          ]),
        )
      }
      _ => fail("expected source-order qualified equality")
    }
  }
}

///|
test "Pipe WHERE before JOIN remains a pre-join predicate" {
  let query = @query_syntax.parse_query(
    "FROM left_rows AS l |> WHERE l.a > 1 |> LEFT JOIN right_rows AS r ON l.a = r.c |> SELECT l.a AS a, r.d AS d",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.join_part_count(query), 1)
  assert_true(
    @query_syntax.join_part_at(query, 0).unwrap().pre_join_filter is Some(_),
  )
  assert_eq(@query_syntax.operation_count(query), 1)
  // A completed SET prefix is an existing left producer, not a JOIN refusal.
  let rebound = @query_syntax.parse_query(
    "FROM left_rows AS l |> SET a = 2 |> JOIN right_rows AS r ON l.a = r.c |> SELECT a",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(rebound), 1)
  let input = @query_syntax.query_binding_at(rebound, 0).unwrap().query
  assert_eq(@query_syntax.relation(input), [
    { value: "left_rows", quoted: false, },
  ])
  assert_true(@query_syntax.operation_at(input, 0) is Some(Set(_)))
  assert_eq(@query_syntax.join_part_count(rebound), 1)
  assert_eq(@query_syntax.operation_count(rebound), 1)
}

///|
test "JOIN subquery is a named source with one synthetic CTE" {
  let sql = @query_syntax.parse_query(
    "WITH base AS (SELECT id FROM orders) SELECT l.id AS left_id, r.id AS right_id FROM base AS l JOIN (SELECT id FROM base WHERE id = 'a') AS r ON l.id = r.id",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(sql), 2)
  assert_eq(
    @query_syntax.relation(
      @query_syntax.query_binding_at(sql, 1).unwrap().query,
    )[0].value,
    "base",
  )
  assert_eq(@query_syntax.join_part_at(sql, 0).unwrap().relation, [
    @query_syntax.query_binding_at(sql, 1).unwrap().name,
  ])
  assert_eq(
    @query_syntax.join_part_at(sql, 0).unwrap().source_alias,
    Some({ value: "r", quoted: false, }),
  )
  let pipe = @query_syntax.parse_query(
    "FROM base AS l |> JOIN (SELECT id FROM base) AS r ON l.id = r.id |> SELECT l.id AS left_id, r.id AS right_id",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(pipe), 1)
  assert_eq(@query_syntax.join_part_at(pipe, 0).unwrap().relation, [
    @query_syntax.query_binding_at(pipe, 0).unwrap().name,
  ])
  let unaliased = @query_syntax.parse_query(
    "SELECT l.id FROM base AS l JOIN (SELECT id FROM base) ON l.id = id",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(unaliased), 1)
  assert_eq(
    @query_syntax.relation_alias(unaliased),
    Some({ value: "l", quoted: false, }),
  )
  assert_eq(
    @query_syntax.join_part_at(unaliased, 0).unwrap().source_alias,
    None,
  )
  assert_eq(@query_syntax.join_part_at(unaliased, 0).unwrap().relation, [
    @query_syntax.query_binding_at(unaliased, 0).unwrap().name,
  ])
  assert_eq(
    @query_syntax.relation(
      @query_syntax.query_binding_at(unaliased, 0).unwrap().query,
    ),
    [{ value: "base", quoted: false, }],
  )
  let one_cte = { ..query_limits(), max_cte_count: 1, }
  assert_true(
    @query_syntax.parse_query(
      "FROM (SELECT id FROM rows) AS l |> JOIN (SELECT id FROM rows) AS r ON l.id = r.id",
      one_cte,
    )
    is Err(_),
  )
}

///|
test "nonrecursive CTE names retain declaration order and bounds" {
  let query = @query_syntax.parse_query(
    "WITH first AS (SELECT a FROM left_rows), second AS (SELECT a FROM first) SELECT a FROM second",
    query_limits(),
  ).unwrap()
  assert_eq(@query_syntax.query_binding_count(query), 2)
  assert_eq(
    @query_syntax.query_binding_at(query, 0).unwrap().name.value,
    "first",
  )
  assert_eq(
    @query_syntax.relation(
      @query_syntax.query_binding_at(query, 1).unwrap().query,
    )[0].value,
    "first",
  )
  assert_eq(@query_syntax.relation(query)[0].value, "second")
  assert_true(
    @query_syntax.parse_query(
      "WITH first AS (SELECT a FROM left_rows) SELECT a FROM first",
      { ..query_limits(), max_cte_count: 0, },
    )
    is Err(_),
  )
  for
    text in [
      "WITH RECURSIVE c AS (SELECT a FROM c) SELECT a FROM c", "WITH c AS (SELECT a FROM left_rows), c AS (SELECT a FROM left_rows) SELECT a FROM c",
    ] {
    assert_true(
      @query_syntax.parse_query(text, query_limits()) is Err(_),
      msg=text,
    )
  }
}

///|
test "standard SELECT can omit FROM and use ordinary Pipe tail" {
  for
    text in [
      "SELECT 1 AS x", "SELECT 1 AS x |> WHERE x = 1 |> SELECT x", "WITH seed AS (SELECT 1 AS x) FROM seed |> SELECT x",
    ] {
    let query = @query_syntax.parse_query(text, query_limits()).unwrap()
    if @query_syntax.query_binding_count(query) == 0 {
      assert_true(@query_syntax.relation(query).is_empty())
    }
  }
}

///|
test "EXISTS rejects a non-key projection at the visible outer range only" {
  let prefix = "WITH t AS (SELECT 1 AS n) SELECT a.n FROM t AS a WHERE EXISTS (SELECT "
  for
    (before, after) in [
      ("1 FROM t AS b WHERE b.n = ", "a.n)"),
      ("1 FROM t AS b WHERE ", "A.n = b.n)"),
      ("1 FROM t AS b JOIN t AS c ON c.n = ", "a.n)"),
      ("1 FROM t AS b JOIN t AS c ON ", "A.n = c.n JOIN t AS a ON b.n = a.n)"),
    ] {
    let start = prefix + before
    guard @query_syntax.parse_query(start + after, query_limits())
      is Err({ issue: Syntax(message), span: Some(span), }) else {
      fail("missing correlation diagnostic")
    }
    assert_true(message.contains("Correlated EXISTS"))
    assert_eq(span.start_byte, start.length())
    assert_eq(span.end_byte, start.length())
  }
  for
    suffix in [
      "b.n FROM t AS b WHERE b.n = a.n)", "b.n FROM t AS b WHERE a.n = b.n)", "1 FROM t AS a WHERE a.n = 1)",
      "1 FROM t AS b WHERE b.n = 1)", "1 FROM t AS b JOIN t AS a ON b.n = a.n)",
      "1 FROM t AS b JOIN t AS a ON b.n = a.n JOIN t AS c ON a.n = c.n WHERE a.n = 1)",
    ] {
    assert_true(
      @query_syntax.parse_query(prefix + suffix, query_limits()) is Ok(_),
    )
  }
}
