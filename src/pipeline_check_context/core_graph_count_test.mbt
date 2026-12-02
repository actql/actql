///|
test "Graph count contracts retain construction and row bridge occurrences" {
  let requirements = operation_order_fixture(
    (
      #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[]},"as":"seed"},{"derive":{"x":"concat($p, to_string($n))"}},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"seed","key":["id"],"labels":[{"name":"Node","properties":{"mode":"all_columns"}}]}],"edges":[{"name":"E","from":"seed","key":["id"],"source":{"definition":"N","key":["id"]},"target":{"definition":"N","key":["dst"]}}]},"as":"g"},{"match_nodes":{"definition":"N","where":"true","fields":["id"]}}]
    ),
    graph=true,
  )
  let identity = @pipeline_check_context.expression_closure_identity(
    @pipeline_check_context.operation_requirements_expressions(requirements),
  )
  let inventory = @pipeline_check_context.collect_core_contracts(identity, {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 100,
  }).unwrap()
  let mut roots = 0
  let mut bodies = 0
  for i in 0..<@pipeline_check_context.core_contract_root_count(inventory) {
    let root = @pipeline_check_context.core_contract_root_at(inventory, i).unwrap()
    if root.site is OperationGraphCountRules(stage, visit, step) {
      let operation = @pipeline.step_at(
          @pipeline_check_context.program_identity_producer_at(
            identity, stage, visit,
          ).unwrap(),
          step,
        ).unwrap().operation
      assert_true(
        operation is @pipeline.GraphConstruction(..) ||
        operation is @pipeline.GraphMatch(_),
      )
      assert_eq(root.body, GraphConstructionCountRules)
      assert_true(
        stage_has_contract(inventory, stage, GraphConstructionCountRules),
      )
      roots += 1
    }
  }
  for i in 0..<@pipeline_check_context.core_contract_body_count(inventory) {
    if @pipeline_check_context.core_contract_body_at(inventory, i) ==
      Some(GraphConstructionCountRules) {
      bodies += 1
    }
  }
  assert_true(roots >= 2)
  assert_eq(bodies, 1)
  let exact : @pipeline_check_context.CoreContractLimits = {
    max_work: @pipeline_check_context.core_contract_usage(inventory).0,
    max_roots: @pipeline_check_context.core_contract_root_count(inventory),
    max_bodies: @pipeline_check_context.core_contract_body_count(inventory),
    max_edges: @pipeline_check_context.core_contract_usage(inventory).1,
  }
  assert_true(
    @pipeline_check_context.collect_core_contracts(identity, exact) is Ok(_),
  )
  assert_true(
    @pipeline_check_context.collect_core_contracts(identity, {
      ..exact,
      max_work: exact.max_work - 1,
    })
    is Err(BudgetExceeded),
  )
}
