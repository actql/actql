///|
test "retained Explanation compares every original field, including missing companion wires" {
  let original = [
    "definition", "admission", "program", "parameters", "facts", "compiled plan",
    "plan view", "context", "template",
  ]
  let matches = (wire : Array[String?], context : Bool) => {
    same_retained_run_explanation_original(
      original[0],
      Some(original[1]),
      original[2],
      original[3],
      Some(original[4]),
      Some(original[5]),
      Some(original[6]),
      if context {
        Some(original[7])
      } else {
        None
      },
      if context {
        Some(original[8])
      } else {
        None
      },
      wire[0].unwrap(),
      wire[1],
      wire[2].unwrap(),
      wire[3].unwrap(),
      wire[4],
      wire[5],
      wire[6],
      wire[7],
      wire[8],
    )
  }
  let current = original.map(value => Some(value))
  assert_true(matches(current, true))
  for index in 0..<current.length() {
    let wire = current.copy()
    wire[index] = Some("replacement")
    assert_false(matches(wire, true))
  }
  for index in [1, 4, 5, 6, 7, 8] {
    let wire = current.copy()
    wire[index] = None
    assert_false(matches(wire, true))
  }
  current[7] = None
  current[8] = None
  assert_true(matches(current, false))
}

///|
test "retained explanation reads exact compiler Facts and full original Run without recompilation" {
  for tasks in [false, true] {
    let (prepared, compiled, definition) = local_values_invocation_fixture(
      tasks,
    )
    let (original, view) = capture_client_structural_explanation_plan_original(
      compiled, prepared, 1000000, 100000, 100,
    ).unwrap()
    let facts = seal_client_structural_explanation_facts(
      original, compiled, prepared, 1000000, 100000, 100,
    ).unwrap()
    let identity = prepared_client_identity(prepared)
    let wire = retained_client_run_explanation_view(
      definition,
      Some(client_compiled_run_plan(compiled)),
      identity.program_definition_cid,
      identity.parameter_values_cid,
      Some(view),
      Retained(@publication.run_evidence_value_json(facts)),
      "local-values",
      "sha256:" + "a".repeat(64),
      @publication.publication_contract_identity(definition),
      1000000,
      100000,
      100,
    ).unwrap()
    let read = @publication.parse_interactive_run_control_shape(
      "run_explanation_view", wire, 1000000, 100000, 100,
    ).unwrap()
    let explanation = @canonical.object_field(read, "explanation").unwrap()
    assert_eq(
      retained_explanation_text(explanation, "state"),
      Some("projected"),
    )
    let returned = @canonical.object_field(explanation, "facts").unwrap()
    assert_eq(
      @canonical.stringify_value(returned, 1000000, 100000, 100),
      @publication.run_evidence_value_json(facts),
    )
    let reference = @canonical.object_field(read, "run_ref").unwrap()
    assert_eq(
      retained_explanation_text(reference, "runDefinitionCid"),
      Some(@publication.publication_contract_identity(definition)),
    )
    assert_eq(
      retained_explanation_text(reference, "namespaceId"),
      Some("local-values"),
    )
  }
}

///|
test "retained explanation distinguishes Facts limits and encoding from Plan refusal" {
  let (prepared, compiled, definition) = local_values_invocation_fixture(false)
  let limits = (65536, 8192, 64)
  let (original, view) = capture_client_structural_explanation_plan_original(
    compiled,
    prepared,
    limits.0,
    limits.1,
    limits.2,
  ).unwrap()
  let facts = @publication.run_evidence_value_json(
    seal_client_structural_explanation_facts(
      original,
      compiled,
      prepared,
      limits.0,
      limits.1,
      limits.2,
    ).unwrap(),
  )
  let identity = prepared_client_identity(prepared)
  let definition_cid = @publication.publication_contract_identity(definition)
  let view_bytes = @utf8.encode(view).length()
  let facts_bytes = @utf8.encode(facts).length()
  assert_true(facts_bytes < view_bytes)
  let response_budget = view_bytes + 2048
  let oversized_facts = facts + " ".repeat(response_budget - facts_bytes + 1)
  let bindings = Ref(0)
  let render = (budget, selected) => {
    retained_client_run_explanation_view(
      definition,
      Some(client_compiled_run_plan(compiled)),
      identity.program_definition_cid,
      identity.parameter_values_cid,
      Some(view),
      Retained(selected),
      "local-values",
      "sha256:" + "a".repeat(64),
      definition_cid,
      budget,
      limits.1,
      limits.2,
      before_binding=Some((_, _) => {
        bindings.val += 1
        true
      }),
    )
  }
  assert_true(
    render(view_bytes - 1, facts)
    is Err(Contract(InvalidWire) | InvalidReadLimits),
  )
  assert_eq(bindings.val, 0)
  let cases = [
    (oversized_facts, "RunExplanationReadLimit"),
    ("{", "RunExplanationEncodingRejected"),
    (" " + facts, "RunExplanationEncodingRejected"),
    ("", "RunExplanationEncodingRejected"),
  ]
  for (body, code) in cases {
    let retained = @publication.parse_interactive_run_control_shape(
      "run_explanation_view",
      render(response_budget, body).unwrap(),
      response_budget,
      limits.1,
      limits.2,
    ).unwrap()
    let explanation = @canonical.object_field(retained, "explanation").unwrap()
    assert_eq(retained_explanation_text(explanation, "state"), Some("refused"))
    assert_eq(retained_explanation_text(explanation, "code"), Some(code))
    let returned_plan = @canonical.object_field(retained, "plan_view").unwrap()
    assert_eq(
      @canonical.stringify_value(returned_plan, limits.0, limits.1, limits.2),
      view,
    )
  }
  assert_eq(bindings.val, cases.length())
  // The same bounded parser distinguishes input geometry from malformed
  // bytes for both caller-selected node and depth ceilings.
  for (nodes, depth) in [(1, limits.2), (limits.1, 1)] {
    assert_true(
      parse_retained_explanation_shape(
        "explanation_facts",
        facts,
        limits.0,
        nodes,
        depth,
      )
      is Err(LimitExceeded),
    )
  }
}

///|
test "retained explanation emits execution attempts linked to its own logical Steps" {
  let (prepared, compiled, definition) = local_values_invocation_fixture(true)
  let (original, view) = capture_client_structural_explanation_plan_original(
    compiled, prepared, 1000000, 100000, 100,
  ).unwrap()
  let facts = seal_client_structural_explanation_facts(
    original, compiled, prepared, 1000000, 100000, 100,
  ).unwrap()
  let facts_wire = @publication.run_evidence_value_json(facts)
  let facts_value = @publication.parse_interactive_run_control_shape(
    "explanation_facts", facts_wire, 1000000, 100000, 100,
  ).unwrap()
  guard @canonical.object_field(facts_value, "steps") is Some(Array(steps)) else {
    fail("missing logical Steps")
  }
  let id = retained_explanation_text(
    @canonical.array_at(steps, 0).unwrap(),
    "step_id",
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  let attempt_wire =
    $|{"attempt":1,"candidates":[{"registration":"local-compute","state":"selected"}],"logical_step_ids":["\{id}"],"quantities":[],"site":"local","strategy_revision":0,"task":0}
  let attempt = decode_run_execution_decision(
    attempt_wire, definition_cid, 1024, 128, 16,
  ).unwrap()
  let pushdown_attempt_wire =
    $|{"attempt":1,"candidates":[{"registration":"local-compute","state":"selected"}],"logical_step_ids":["\{id}"],"quantities":[],"site":"local","source_pushdown":[{"decision":"residual","operation":"filter","reason":"operation_undeclared","step_id":"\{id}"}],"strategy_revision":0,"task":0}
  let pushdown_attempt = decode_run_execution_decision(
    pushdown_attempt_wire, definition_cid, 2048, 128, 16,
  ).unwrap()
  let wrong_step = "sha256:" + "9".repeat(64)
  let foreign = decode_run_execution_decision(
    attempt_wire.replace_all(old=id, new=wrong_step),
    definition_cid,
    1024,
    128,
    16,
  ).unwrap()
  let identity = prepared_client_identity(prepared)
  fn render(decisions) {
    retained_client_run_explanation_view(
      definition,
      Some(client_compiled_run_plan(compiled)),
      identity.program_definition_cid,
      identity.parameter_values_cid,
      Some(view),
      Retained(facts_wire),
      "local-values",
      "sha256:" + "a".repeat(64),
      definition_cid,
      1000000,
      100000,
      100,
      execution_decisions=decisions,
    )
  }
  let wire = render([attempt]).unwrap()
  let response = @publication.parse_interactive_run_control_shape(
    "run_explanation_view", wire, 1000000, 100000, 100,
  ).unwrap()
  let explanation = @canonical.object_field(response, "explanation").unwrap()
  let attempts = @canonical.object_field(response, "execution_attempts").unwrap()
  assert_eq(
    @canonical.stringify_value(attempts, 1024, 128, 16),
    "[" + attempt_wire + "]",
  )
  let returned_facts = @canonical.object_field(explanation, "facts").unwrap()
  assert_eq(
    @canonical.stringify_value(returned_facts, 1000000, 100000, 100),
    facts_wire,
  )
  let extended = @publication.parse_interactive_run_control_shape(
    "run_explanation_view",
    render([pushdown_attempt]).unwrap(),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(
    @canonical.stringify_value(
      @canonical.object_field(extended, "execution_attempts").unwrap(),
      2048,
      128,
      16,
    ),
    "[" + pushdown_attempt_wire + "]",
  )
  let extended_explanation = @canonical.object_field(extended, "explanation").unwrap()
  assert_eq(
    @canonical.stringify_value(
      @canonical.object_field(extended_explanation, "facts").unwrap(),
      1000000,
      100000,
      100,
    ),
    facts_wire,
  )
  let foreign_pushdown = decode_run_execution_decision(
    pushdown_attempt_wire.replace_all(
      old="\"step_id\":\"" + id + "\"",
      new="\"step_id\":\"" + wrong_step + "\"",
    ),
    definition_cid,
    2048,
    128,
    16,
  ).unwrap()
  assert_true(render([foreign_pushdown]) is Err(ForeignOriginal))
  assert_true(render([foreign]) is Err(ForeignOriginal))
  assert_true(render([attempt, attempt]) is Err(ForeignOriginal))
  assert_true(
    render([{ ..attempt, definition_cid: wrong_step, }]) is Err(ForeignOriginal),
  )
}

///|
test "retained explanation refuses foreign original bindings and never disguises encoding refusal as absence" {
  let (prepared, compiled, definition) = local_values_invocation_fixture(false)
  let (original, view) = capture_client_structural_explanation_plan_original(
    compiled, prepared, 1000000, 100000, 100,
  ).unwrap()
  let facts = seal_client_structural_explanation_facts(
    original, compiled, prepared, 1000000, 100000, 100,
  ).unwrap()
  let identity = prepared_client_identity(prepared)
  let definition_cid = @publication.publication_contract_identity(definition)
  let foreign = "sha256:" + "9".repeat(64)
  for selected in 0..<5 {
    let result = retained_client_run_explanation_view(
      definition,
      if selected == 4 {
        None
      } else {
        Some(client_compiled_run_plan(compiled))
      },
      if selected == 0 {
        foreign
      } else {
        identity.program_definition_cid
      },
      if selected == 1 {
        foreign
      } else {
        identity.parameter_values_cid
      },
      Some(view),
      Retained(@publication.run_evidence_value_json(facts)),
      if selected == 2 {
        "foreign"
      } else {
        "local-values"
      },
      "sha256:" + "a".repeat(64),
      if selected == 3 {
        foreign
      } else {
        definition_cid
      },
      1000000,
      100000,
      100,
    )
    if selected == 1 {
      let read = @publication.parse_interactive_run_control_shape(
        "run_explanation_view",
        result.unwrap(),
        1000000,
        100000,
        100,
      ).unwrap()
      let explanation = @canonical.object_field(read, "explanation").unwrap()
      assert_eq(
        retained_explanation_text(explanation, "state"),
        Some("refused"),
      )
      assert_eq(
        retained_explanation_text(explanation, "code"),
        Some("RunExplanationEncodingRejected"),
      )
      let returned_plan = @canonical.object_field(read, "plan_view").unwrap()
      assert_eq(
        @canonical.stringify_value(returned_plan, 1000000, 100000, 100),
        view,
      )
    } else {
      assert_true(result is Err(ForeignOriginal))
    }
  }
  assert_true(
    retained_client_run_explanation_view(
      definition,
      None,
      identity.program_definition_cid,
      identity.parameter_values_cid,
      None,
      Missing,
      "local-values",
      "sha256:" + "a".repeat(64),
      definition_cid,
      8,
      100000,
      100,
    )
    is Err(Encoding(_)),
  )
  let missing = retained_client_run_explanation_view(
    definition,
    None,
    identity.program_definition_cid,
    identity.parameter_values_cid,
    None,
    Missing,
    "local-values",
    "sha256:" + "a".repeat(64),
    definition_cid,
    65536,
    8192,
    64,
  ).unwrap()
  let read = @publication.parse_interactive_run_control_shape(
    "run_explanation_view", missing, 65536, 8192, 64,
  ).unwrap()
  let explanation = @canonical.object_field(read, "explanation").unwrap()
  assert_eq(
    retained_explanation_text(explanation, "reason"),
    Some("not_retained"),
  )
  assert_true(@canonical.object_field(explanation, "facts") is None)
}
