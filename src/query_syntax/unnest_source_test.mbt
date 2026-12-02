///|
test "UNNEST source preserves array value alias and zero-based offset names" {
  for
    text in [
      "SELECT element, position FROM UNNEST(@items) AS element WITH OFFSET AS position ORDER BY position",
      "FROM UNNEST(@items) AS element WITH OFFSET AS position |> SELECT element, position |> ORDER BY position",
    ] {
    let query = @query_syntax.parse_query(text, query_limits()).unwrap()
    assert_true(@query_syntax.relation(query).is_empty())
    guard @query_syntax.operation_at(query, 0)
      is Some(UnnestSource(expression, element, Some(position))) else {
      fail("the source is a value-table expansion, not a Relation name")
    }
    assert_eq(element.value, "element")
    assert_eq(position.value, "position")
    assert_true(
      @query_syntax.expression_node(
        expression,
        @query_syntax.expression_root(expression),
      ).unwrap().kind
      is ParameterReference("items"),
    )
  }
}
