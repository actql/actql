///|
test "original W0 compat-23 rejects ARRAY operands at the checked Vector boundary" {
  let sql =
    #|SELECT VECTOR_INNER_PRODUCT([1.0,0.0],[0.0,2.0]) AS dot, VECTOR_L2_DISTANCE([1.0,0.0],[1.0,2.0]) AS dist, VECTOR_COSINE_SIMILARITY([1.0,0.0],[2.0,0.0]) AS cos
  let actual = @query_program.compile(
    @query.parse_query(sql, syntax_limits()).unwrap(),
    pair_context(),
    construction_limits(),
  ).unwrap()
  guard @check.check_parsed(
      actual,
      check_environment(veca=true),
      None,
      check_limits(),
    )
    is Rejected(diagnostic) else {
    fail(
      "the original ordinary ARRAY operands must not acquire a typed Vector contract",
    )
  }
  guard @check.diagnostic_cause(diagnostic)
    is Source(SourceView(Program(Program(Pipeline(_, issue))))) else {
    raise @check.diagnostic_cause(diagnostic)
  }
  assert_true(issue.kind is Operation(Expression(TypeMismatch("typed vector"))))
}
