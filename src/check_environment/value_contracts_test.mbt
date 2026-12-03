///|
fn value_roles() -> Array[String] {
  [
    "request_schema", "command_input", "command_output", "idempotency_key", "checkpoint",
    "lookup_request_key", "lookup_batch_request", "lookup_response_key",
  ]
}

///|
fn value_bodies(text : String) -> Map[String, Json] raise {
  let bodies : Map[String, Json] = Map([])
  for kind in value_roles() {
    bodies[kind] = @json.parse(text)
  }
  bodies
}

///|
fn value_policies(
  bodies : Map[String, Json],
  unused~ : Json? = None,
) -> @check_environment.SourceDataPolicies raise {
  let contents = reference_fixture(
    policy_body=Some(policy_body_fixture("unknown")),
    bodies~,
    unused_value=unused,
  )
  let references = @check_environment.check_catalog_references(
    contents,
    reference_caps(),
  ).unwrap()
  @check_environment.check_source_data_policies(references, policy_limits()).unwrap()
}

///|
fn protocol_value_limits() -> @check_environment.ValueContractLimits {
  {
    max_envelopes: 100,
    contracts: { max_nodes: 10000, max_depth: 1000, max_text_bytes: 100000, },
  }
}

///|
test "Command presence role is bounded validated when unused and not a general value type" {
  let text =
    #|{"additional_properties":false,"fields":{"optional":{"nullable":false,"type":"boolean"}},"required_fields":[]}
  let bodies = value_bodies("{\"nullable\":false,\"type\":\"number\"}")
  bodies["command_input"] = @json.parse(text)
  let policies = value_policies(bodies)
  let checked = @check_environment.check_protocol_value_contracts(
    policies,
    protocol_value_limits(),
  ).unwrap()
  let mut found = false
  for i in 0..<@check_environment.protocol_value_usage(checked).2 {
    let value = @check_environment.protocol_value_at(checked, i).unwrap()
    if @check_environment.contract_role(
        @check_environment.protocol_value_envelope(value),
      ) ==
      "command_input" {
      found = true
      assert_true(@check_environment.protocol_value_type(value) is None)
      let presence = @check_environment.protocol_command_input_type(value).unwrap()
      assert_eq(
        @check_environment.command_input_contract_field_count(presence),
        1,
      )
      let dependencies = @check_environment.check_body_dependencies(
        checked,
        @check_environment.protocol_value_envelope(value),
      ).unwrap()
      assert_eq(@check_environment.body_dependency_count(dependencies), 2)
      assert_true(
        @check_environment.body_dependency_at(dependencies, 0) is Some(_),
      )
      assert_eq(
        @check_environment.body_dependency_at(dependencies, 1),
        Some(
          "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1",
        ),
      )
      assert_true(
        @check_environment.body_dependency_at(dependencies, 0) !=
        @check_environment.body_dependency_at(dependencies, 1),
      )
    } else {
      assert_true(@check_environment.protocol_value_type(value) is Some(_))
      assert_true(@check_environment.protocol_command_input_type(value) is None)
    }
  }
  assert_true(found)
  for kind in value_roles() {
    if kind == "command_input" {
      continue
    }
    let wrong = value_bodies("{\"nullable\":false,\"type\":\"number\"}")
    wrong[kind] = @json.parse(text)
    assert_true(
      @check_environment.check_protocol_value_contracts(
        value_policies(wrong),
        protocol_value_limits(),
      )
      is Err(InvalidContract(_, _)),
    )
  }
  let invalid = value_bodies("{\"nullable\":false,\"type\":\"number\"}")
  invalid["command_input"] = @json.parse(
    text.replace(old="boolean", new="invalid"),
  )
  assert_true(
    @check_environment.check_protocol_value_contracts(
      value_policies(invalid),
      protocol_value_limits(),
    )
    is Err(InvalidCommandInput(_, _)),
  )
}

///|
test "eight value-contract roles share exact reader budgets and preserve envelope ownership" {
  let policies = value_policies(
    value_bodies("{\"type\":\"number\",\"nullable\":false}"),
  )
  let checked = @check_environment.check_protocol_value_contracts(
    policies,
    protocol_value_limits(),
  ).unwrap()
  assert_true(
    physical_equal(
      @check_environment.value_contract_policies(checked),
      policies,
    ),
  )
  let (nodes, text, count) = @check_environment.protocol_value_usage(checked)
  assert_eq((nodes, text, count), (8, 48, 8))
  for i in 0..<count {
    let value = @check_environment.protocol_value_at(checked, i).unwrap()
    let envelope = @check_environment.protocol_value_envelope(value)
    assert_true(
      value_roles().contains(@check_environment.contract_role(envelope)),
    )
    assert_true(
      physical_equal(
        @check_environment.protocol_value_for(checked, envelope).unwrap(),
        value,
      ),
    )
    assert_eq(
      @value_contract.stringify_checked(
        @check_environment.protocol_value_type(value).unwrap(),
        1000,
        100,
        10,
      ),
      "{\"nullable\":false,\"type\":\"number\"}",
    )
  }
  let exact : @check_environment.ValueContractLimits = {
    max_envelopes: 17,
    contracts: { max_nodes: nodes, max_depth: 0, max_text_bytes: text, },
  }
  assert_true(
    @check_environment.check_protocol_value_contracts(policies, exact) is Ok(_),
  )
  assert_true(
    @check_environment.check_protocol_value_contracts(policies, {
      ..exact,
      max_envelopes: 16,
    })
    is Err(EnvelopeLimit),
  )
  assert_true(
    @check_environment.check_protocol_value_contracts(policies, {
      ..exact,
      contracts: { ..exact.contracts, max_nodes: nodes - 1, },
    })
    is Err(InvalidContract(_, _)),
  )
  assert_true(
    @check_environment.check_protocol_value_contracts(policies, {
      ..exact,
      contracts: { ..exact.contracts, max_text_bytes: text - 1, },
    })
    is Err(InvalidContract(_, _)),
  )
  assert_true(
    @check_environment.check_protocol_value_contracts(policies, {
      ..exact,
      max_envelopes: -1,
    })
    is Err(InvalidLimits),
  )
  assert_true(@check_environment.protocol_value_at(checked, -1) is None)
  assert_true(@check_environment.protocol_value_at(checked, count) is None)
  let other = @check_environment.check_protocol_value_contracts(
    value_policies(value_bodies("{\"type\":\"number\",\"nullable\":false}")),
    exact,
  ).unwrap()
  assert_true(
    @check_environment.protocol_value_for(
      checked,
      @check_environment.protocol_value_envelope(
        @check_environment.protocol_value_at(other, 0).unwrap(),
      ),
    )
    is None,
  )
  assert_true(
    @check_environment.protocol_value_for(
      checked,
      @check_environment.data_policy_envelope(
        @check_environment.data_policy_at(policies, 0).unwrap(),
      ),
    )
    is None,
  )
}

///|
test "each value role rejects malformed checked contracts including unused contracts" {
  let scalar = "{\"type\":\"number\",\"nullable\":false}"
  for kind in value_roles() {
    for
      invalid in [
        "null", "{}", "{\"type\":\"number\"}", "{\"type\":\"object\",\"nullable\":false,\"fields\":{}}",
        "{\"type\":\"object\",\"properties\":{},\"required\":[]}", "{\"type\":\"decimal\",\"nullable\":false,\"precision\":1,\"scale\":2}",
        "{\"type\":\"vector\",\"nullable\":false,\"dimensions\":2}", "{\"type\":\"number\",\"nullable\":false,\"default\":0}",
      ] {
      let bodies = value_bodies(scalar)
      bodies[kind] = @json.parse(invalid)
      assert_true(
        @check_environment.check_protocol_value_contracts(
          value_policies(bodies),
          protocol_value_limits(),
        )
        is Err(InvalidContract(_, _)),
      )
    }
  }
  assert_true(
    @check_environment.check_protocol_value_contracts(
      value_policies(value_bodies(scalar), unused=Some(Json::null())),
      protocol_value_limits(),
    )
    is Err(InvalidContract(_, _)),
  )
  let checked = @check_environment.check_protocol_value_contracts(
    value_policies(value_bodies(scalar), unused=Some(@json.parse(scalar))),
    protocol_value_limits(),
  ).unwrap()
  assert_eq(@check_environment.protocol_value_usage(checked), (9, 54, 9))
}

///|
test "recursive checked object array decimal and reference types are retained without issuer claims" {
  let text = "{\"type\":\"object\",\"nullable\":false,\"additional_properties\":false,\"fields\":{\"amount\":{\"type\":\"decimal\",\"precision\":38,\"scale\":19,\"nullable\":true},\"items\":{\"type\":\"array\",\"nullable\":false,\"max_items\":0,\"items\":{\"type\":\"resource_ref\",\"nullable\":false,\"resource_kind\":\"record\"}}}}"
  let checked = @check_environment.check_protocol_value_contracts(
    value_policies(value_bodies(text)),
    protocol_value_limits(),
  ).unwrap()
  let expected = canonical_fixture(@json.parse(text))
  for i in 0..<8 {
    assert_eq(
      @value_contract.stringify_checked(
        @check_environment.protocol_value_type(
          @check_environment.protocol_value_at(checked, i).unwrap(),
        ).unwrap(),
        10000,
        100,
        10,
      ),
      expected,
    )
  }
  let empty = @check_environment.check_catalog_contents(
    catalog_environment([], []),
    caps(),
  ).unwrap()
  let refs = @check_environment.check_catalog_references(
    empty,
    reference_caps(),
  ).unwrap()
  let policies = @check_environment.check_source_data_policies(
    refs,
    policy_limits(),
  ).unwrap()
  assert_true(
    @check_environment.check_protocol_value_contracts(policies, {
      max_envelopes: 0,
      contracts: { max_nodes: 0, max_depth: 0, max_text_bytes: 0, },
    })
    is Ok(v) &&
    @check_environment.protocol_value_usage(v) == (0, 0, 0),
  )
}
