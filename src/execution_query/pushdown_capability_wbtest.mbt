///|
test "an undeclared Source operation never calls installed capability assessment" {
  let mut calls = 0
  let capability : SourcePushdownCapability = {
    declaration: None,
    assess: _ => {
      calls += 1
      Exact
    },
  }
  assert_eq(
    assess_source_pushdown(
      Some(capability),
      [ProjectColumns([@schema.Unqualified("Id")][:])][:],
    ),
    [@environment.Residual(OperationUndeclared)],
  )
  assert_eq(calls, 0)
}
