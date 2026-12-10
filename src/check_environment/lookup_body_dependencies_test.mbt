///|
test "lookup component admission does not silently interpret fact extensions" {
  let component =
    #|"lookup_capacity":{"version":"actql-lookup-capacity/0.1","completeness":"hard_limit_only","max_rows_per_key":2,"max_pages_per_request":3,"max_response_bytes_per_page":4}
  for text in ["{}", "{" + component + "}"] {
    for extension in [false, true] {
      let text = if extension {
        "{\"extension\":{\"cid\":\"sha256:0000000000000000000000000000000000000000000000000000000000000000\"}" +
        (if text == "{}" { "}" } else { "," + component + "}" })
      } else {
        text
      }
      let contents = reference_fixture(
        bodies=Map([("carrier_facts", @json.parse(text))]),
      )
      let refs = @check_environment.check_catalog_references(
        contents,
        reference_caps(),
      ).unwrap()
      let admitted = @check_environment.check_lookup_capacities(refs, {
        max_work: 100000,
        max_facts: 10,
      }).unwrap()
      let facts = @check_environment.lookup_facts_at(admitted, 0).unwrap()
      let envelope = @check_environment.lookup_facts_envelope(facts)
      let result = @check_environment.check_lookup_body_dependencies(
        admitted, envelope,
      )
      if extension {
        // Valid extensible facts are not a malformed lookup component. Their
        // remaining semantics simply have not been admitted by this interpreter.
        assert_true(result is Err(UnsupportedBodyGrammar("carrier_facts")))
      } else {
        let dependencies = result.unwrap()
        assert_true(
          physical_equal(
            @check_environment.catalog_body_contract(dependencies),
            envelope,
          ),
        )
        guard @check_environment.catalog_body_admission(dependencies)
          is LookupFactsBody(retained) else {
          abort("retained lookup facts")
        }
        assert_true(physical_equal(retained, facts))
        assert_eq(
          @check_environment.catalog_body_dependency_count(dependencies),
          1,
        )
        let dependency = @check_environment.catalog_body_dependency_at(
          dependencies, 0,
        ).unwrap()
        assert_eq(dependency.role, GoverningGrammar)
        assert_eq(
          dependency.cid,
          "sha256:4fb7888bc7458ace889c607798a2296b9e63e5ed4e5f647bb3cef06ca9bda7d5",
        )
        for index in [-2147483648, -1, 1, 2147483647] {
          assert_true(
            @check_environment.catalog_body_dependency_at(dependencies, index)
            is None,
          )
        }
      }
      let foreign_refs = @check_environment.check_catalog_references(
        reference_fixture(bodies=Map([("carrier_facts", @json.parse(text))])),
        reference_caps(),
      ).unwrap()
      let foreign = @check_environment.check_lookup_capacities(foreign_refs, {
        max_work: 100000,
        max_facts: 10,
      }).unwrap()
      assert_true(
        @check_environment.check_lookup_body_dependencies(foreign, envelope)
        is Err(ForeignEnvironment),
      )
      let registry = @check_environment.catalog_registry(
        @check_environment.reference_contents(refs),
      )
      for i in 0..<@check_environment.contract_registry_usage(registry).2 {
        let other = @check_environment.contract_at(registry, i).unwrap()
        if @check_environment.contract_role(other) != "carrier_facts" {
          guard @check_environment.check_lookup_body_dependencies(
              admitted, other,
            )
            is Err(issue) else {
            fail("wrong body kind admitted")
          }
          assert_eq(
            issue,
            UnsupportedBodyGrammar(@check_environment.contract_role(other)),
          )
          assert_true(
            @check_environment.check_lookup_body_dependencies(foreign, other)
            is Err(ForeignEnvironment),
          )
        }
      }
    }
  }
}
