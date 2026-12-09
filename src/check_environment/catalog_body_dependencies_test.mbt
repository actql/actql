///|
fn assert_carrier_dependencies(
  schemas : @check_environment.CarrierSchemas,
  kind : String,
) -> Unit raise {
  let schema = @check_environment.carrier_schema_at(schemas, 0).unwrap()
  let envelope = @check_environment.carrier_schema_envelope(schema)
  let dependencies = @check_environment.check_catalog_body_dependencies(
    schemas, envelope,
  ).unwrap()
  assert_true(
    physical_equal(
      @check_environment.catalog_body_contract(dependencies),
      envelope,
    ),
  )
  guard @check_environment.catalog_body_admission(dependencies)
    is CarrierBody(retained) else {
    abort("carrier admission")
  }
  assert_true(physical_equal(retained, schema))
  let n = if kind == "graph" { 4 } else { 2 }
  assert_eq(@check_environment.catalog_body_dependency_count(dependencies), n)
  let grammar = @check_environment.catalog_body_dependency_at(dependencies, 0).unwrap()
  assert_eq(grammar.role, GoverningGrammar)
  assert_eq(
    grammar.cid,
    "sha256:63d97cb983c6adfcd62b4ecead16e2506c31209bf347b0644ae3423bc88f70ca",
  )
  let value = @check_environment.catalog_body_dependency_at(dependencies, 1).unwrap()
  assert_eq(value.role, ValueGrammar)
  assert_eq(
    value.cid,
    "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1",
  )
  if kind == "graph" {
    let identity = @check_environment.catalog_body_dependency_at(
      dependencies, 2,
    ).unwrap()
    let value = @check_environment.catalog_body_dependency_at(dependencies, 3).unwrap()
    assert_eq(identity.role, GraphIdentityLaw)
    assert_eq(value.role, GraphValueLaw)
    assert_eq(identity.cid, value.cid)
    assert_eq(
      identity.cid,
      "sha256:6a6da6032f71b2b5e629ece1155c98e9dc92fd16e7b204a5f4925e2d74453e34",
    )
  }
  for i in [-2147483648, -1, n, 2147483647] {
    assert_true(
      @check_environment.catalog_body_dependency_at(dependencies, i) is None,
    )
  }
}

///|
test "Catalog dependency dispatch retains admitted owners and rejects uninterpreted bodies" {
  for kind in ["relation", "events", "vectors"] {
    let schemas = @check_environment.check_carrier_schemas(
      carrier_modes(role_body(kind), kind),
      carrier_limits(),
    ).unwrap()
    assert_carrier_dependencies(schemas, kind)
    let modes = @check_environment.carrier_schema_modes(schemas)
    let values = @check_environment.source_view_shape_values(
      @check_environment.read_mode_shapes(modes),
    )
    let policies = @check_environment.value_contract_policies(values)
    let registry = @check_environment.catalog_registry(
      @check_environment.reference_contents(
        @check_environment.data_policy_references(policies),
      ),
    )
    let foreign = @check_environment.check_carrier_schemas(
      carrier_modes(role_body(kind), kind),
      carrier_limits(),
    ).unwrap()
    let mut accepted = 0
    let mut unsupported = 0
    for i in 0..<@check_environment.contract_registry_usage(registry).2 {
      let envelope = @check_environment.contract_at(registry, i).unwrap()
      assert_true(
        @check_environment.check_catalog_body_dependencies(foreign, envelope)
        is Err(ForeignEnvironment),
      )
      match
        @check_environment.check_catalog_body_dependencies(schemas, envelope) {
        Err(issue) => {
          assert_eq(
            issue,
            UnsupportedBodyGrammar(@check_environment.contract_role(envelope)),
          )
          unsupported += 1
        }
        Ok(dependencies) => {
          accepted += 1
          for
            j in 0..<@check_environment.catalog_body_dependency_count(
              dependencies,
            ) {
            let dependency = @check_environment.catalog_body_dependency_at(
              dependencies, j,
            ).unwrap()
            let grammar = @check_environment.catalog_dependency_grammar(
              dependency,
            ).unwrap()
            assert_eq(
              @check_environment.catalog_grammar_cid(grammar),
              dependency.cid,
            )
          }
          assert_true(
            physical_equal(
              @check_environment.catalog_body_contract(dependencies),
              envelope,
            ),
          )
          match @check_environment.catalog_body_admission(dependencies) {
            LookupFactsBody(_)
            | ListingFactsBody(_, _)
            | ContentFactsBody(_, _)
            | RelationKeysFactsBody(_, _, _, _)
            | RelationScoresFactsBody(_, _, _, _, _)
            | PushdownBody(_) =>
              abort("lookup admission is a separate owned branch")
            ValueBody(value) => {
              assert_true(
                physical_equal(
                  @check_environment.body_dependency_contract(value),
                  envelope,
                ),
              )
              assert_eq(
                @check_environment.catalog_body_dependency_count(dependencies),
                1,
              )
              assert_eq(
                @check_environment.catalog_body_dependency_at(dependencies, 0).unwrap().cid,
                @check_environment.body_dependency_at(value, 0).unwrap(),
              )
            }
            CarrierBody(schema) =>
              assert_true(
                physical_equal(
                  @check_environment.carrier_schema_envelope(schema),
                  envelope,
                ),
              )
            DataPolicyBody(policy) => {
              assert_true(
                physical_equal(
                  @check_environment.data_policy_envelope(policy),
                  envelope,
                ),
              )
              assert_eq(
                @check_environment.catalog_body_dependency_count(dependencies),
                1,
              )
              assert_eq(
                @check_environment.catalog_body_dependency_at(dependencies, 0).unwrap().cid,
                "sha256:63d97cb983c6adfcd62b4ecead16e2506c31209bf347b0644ae3423bc88f70ca",
              )
            }
          }
          assert_true(
            @check_environment.catalog_body_dependency_at(dependencies, -1)
            is None,
          )
          assert_true(
            @check_environment.catalog_body_dependency_at(
              dependencies,
              @check_environment.catalog_body_dependency_count(dependencies),
            )
            is None,
          )
        }
      }
    }
    assert_eq((accepted, unsupported), (10, 7))
  }
}
