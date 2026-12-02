///|
test "body dependencies require admitted grammar and preserve exact envelope owners" {
  let checked = @check_environment.check_protocol_value_contracts(
    value_policies(value_bodies("{\"type\":\"number\",\"nullable\":false}")),
    protocol_value_limits(),
  ).unwrap()
  let registry = @check_environment.catalog_registry(
    @check_environment.reference_contents(
      @check_environment.data_policy_references(
        @check_environment.value_contract_policies(checked),
      ),
    ),
  )
  let (_, _, count) = @check_environment.contract_registry_usage(registry)
  let mut admitted = 0
  let mut unsupported = 0
  for i in 0..<count {
    let envelope = @check_environment.contract_at(registry, i).unwrap()
    match @check_environment.check_body_dependencies(checked, envelope) {
      Ok(dependencies) => {
        admitted += 1
        assert_true(
          physical_equal(
            @check_environment.body_dependency_contract(dependencies),
            envelope,
          ),
        )
        assert_true(
          physical_equal(
            @check_environment.body_dependency_value(dependencies),
            @check_environment.protocol_value_for(checked, envelope).unwrap(),
          ),
        )
        assert_eq(@check_environment.body_dependency_count(dependencies), 1)
        assert_eq(
          @check_environment.body_dependency_at(dependencies, 0),
          Some(
            "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1",
          ),
        )
        for index in [-2147483648, -1, 1, 2147483647] {
          assert_true(
            @check_environment.body_dependency_at(dependencies, index) is None,
          )
        }
      }
      Err(error) => {
        unsupported += 1
        assert_eq(
          error,
          UnsupportedBodyGrammar(@check_environment.contract_role(envelope)),
        )
      }
    }
  }
  assert_eq((admitted, unsupported), (8, 9))
  let other = @check_environment.check_protocol_value_contracts(
    value_policies(value_bodies("{\"type\":\"number\",\"nullable\":false}")),
    protocol_value_limits(),
  ).unwrap()
  for i in 0..<count {
    // Environment mismatch precedes grammar dispatch, even for unsupported kinds.
    assert_true(
      @check_environment.check_body_dependencies(
        other,
        @check_environment.contract_at(registry, i).unwrap(),
      )
      is Err(ForeignEnvironment),
    )
  }
}

///|
test "typed business names and Ref identifiers are not discovered as contract references" {
  let bodies = value_bodies(
    (
      #|{"type":"object","nullable":false,"additional_properties":false,"fields":{"literal":{"type":"resource_ref","nullable":false,"resource_kind":"sha256:0000000000000000000000000000000000000000000000000000000000000000"},"$param":{"type":"string","nullable":false}}}
    ),
  )
  let checked = @check_environment.check_protocol_value_contracts(
    value_policies(bodies),
    protocol_value_limits(),
  ).unwrap()
  for i in 0..<8 {
    let value = @check_environment.protocol_value_at(checked, i).unwrap()
    let dependencies = @check_environment.check_body_dependencies(
      checked,
      @check_environment.protocol_value_envelope(value),
    ).unwrap()
    assert_eq(@check_environment.body_dependency_count(dependencies), 1)
    assert_true(@check_environment.body_dependency_at(dependencies, 1) is None)
  }
}
