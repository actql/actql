///|
test "policy expression traversal charges every node independently of unknown leaf position" {
  for
    (text, unknown) in [("id + id", false), ("1 + id", true), ("id + 1", true)] {
    let program = checked_direct_program_fixture(
      derive_body="{\"x\":\"" + text + "\"}",
    )
    let policy = publication_source_policy(program.units[0].publications[0]).unwrap()
    let operation = publication_policy_derivation_at(policy, 0).unwrap().operation
    let expression = @relation.binding_expression_at(operation, 0).unwrap()
    // Each expression has two leaves and one addition, irrespective of the
    // parser's node order. This expectation does not use a remaining-budget delta.
    assert_eq(@typing.node_count(expression), 3)
    let budget = IdentityBudget::{ work: 3, bytes: 0, nodes: 0, depth: 0, }
    assert_eq(publication_expression_unknown(expression, budget), unknown)
    assert_eq(budget.work, 0)
    let model_budget = IdentityBudget::{
      work: 3,
      bytes: 0,
      nodes: 0,
      depth: 0,
    }
    assert_false(
      publication_expression_unknown(
        expression,
        model_budget,
        model_egress=true,
      ),
    )
    assert_eq(model_budget.work, 0)
    let short = IdentityBudget::{ work: 2, bytes: 0, nodes: 0, depth: 0, }
    try publication_expression_unknown(expression, short) catch {
      BudgetExceeded => ()
      error => raise error
    } noraise {
      _ => fail("unknown provenance must not short-circuit work accounting")
    }
  }
}

///|
test "a typed runtime Parameter still needs provenance at a Model input" {
  let program = checked_direct_program_fixture(filter="\"id > $threshold\"")
  let policy = publication_source_policy(program.units[0].publications[0]).unwrap()
  let predicate = publication_policy_predicate_at(policy, 0).unwrap()
  let budget = IdentityBudget::{ work: 3, bytes: 0, nodes: 0, depth: 0, }
  assert_true(
    publication_expression_unknown(
      predicate.expression,
      budget,
      model_egress=true,
    ),
  )
  assert_eq(budget.work, 0)
}

///|
fn model_input_policy_at_fixture_result(
  program : CheckedProgram,
) -> PublicationSourcePolicy raise {
  let unit = program.units[0]
  let result = @context.publication_row_limit_result(unit.publication_rows[0])
  let walk : InferInputWalk = {
    producers: [],
    seen: Map([]),
    result_dependencies: [],
    seen_result_dependencies: Map([]),
    receiving_import: None,
    local_evidence: NotClosed,
    has_models: false,
  }
  prepare_target_source_policy(
    unit,
    0,
    @publication.target(@publication.port_result(result.port)),
    { work: 1000000, bytes: 100000, nodes: 10000, depth: 100, },
    infer_input=Some(walk),
  ).unwrap()
}

///|
test "aggregate modifiers distinguish authored literals and runtime bindings at Model egress" {
  for
    (call, unknown) in [
      (
        (
          #|{"fn":"string_agg","expr":"to_string(id)","delimiter":",","order_by":[{"id":"asc"}],"max_bytes":32}
        ),
        false,
      ),
      (
        (
          #|{"fn":"string_agg","expr":"to_string(id)","delimiter":",","order_by":[{"id":"asc"}],"max_bytes":{"$param":"modifier"}}
        ),
        true,
      ),
      (
        (
          #|{"fn":"array_agg","field":"id","order_by":[{"id":"asc"}],"max_items":4}
        ),
        false,
      ),
      (
        (
          #|{"fn":"array_agg","field":"id","order_by":[{"id":"asc"}],"max_items":{"$param":"modifier"}}
        ),
        true,
      ),
      (
        (
          #|{"fn":"percentile_cont","field":"id","fraction":0.5}
        ),
        false,
      ),
      (
        (
          #|{"fn":"percentile_cont","field":"id","fraction":{"$param":"modifier"}}
        ),
        true,
      ),
    ] {
    let group =
      $|{"by":["id"],"aggregates":{"statistic":\{call}}}
    let program = checked_direct_program_fixture(group_body=group) catch {
      LocalConstructionFailure::Source(source) => {
        let issue = LocalConstructionFailure::Source(source)
        if diagnostic_pipeline_cause(issue) is Some(cause) {
          fail(call + ": " + @debug.to_string(cause.kind))
        }
        fail(call + ": " + @debug.to_string(classify_diagnostic_cause(issue)))
      }
      issue => raise issue
    }
    let result = publication_source_policy(program.units[0].publications[0]).unwrap()
    let model = model_input_policy_at_fixture_result(program)
    assert_true(result.unknown_provenance, msg=call)
    assert_eq(model.unknown_provenance, unknown, msg=call)
    assert_eq(publication_policy_source_count(model), 1)
  }
}

///|
test "a typed SESSION gap is neutral at Model egress only when it is an authored literal" {
  for (gap, unknown) in [("1", false), ("{\"$param\":\"gap\"}", true)] {
    let program = checked_direct_program_fixture(
      event_kind="session",
      session_gap=gap,
    )
    let result = publication_source_policy(program.units[0].publications[0]).unwrap()
    let model = model_input_policy_at_fixture_result(program)
    assert_true(result.unknown_provenance)
    assert_eq(model.unknown_provenance, unknown)
    assert_eq(publication_policy_source_count(model), 1)
  }
}
