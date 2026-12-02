///|
test "SourceView scores retain original schema member and facts ownership" {
  let facts_wire =
    #|{"relation_scores":{"id":{"domain":"Relevance","normalization":"Identity","range":[0,1]}},"relation_keys":{"candidate_keys":[["id"]]},"opaque_extension":true}
  let facts = @json.parse(facts_wire)
  let modes = carrier_modes(record_body(), "relation", facts=Some(facts))
  let schemas = @check_environment.check_carrier_schemas(
    modes,
    carrier_limits(),
  ).unwrap()
  let environment = @check_environment.contract_registry_environment(
    @check_environment.catalog_registry(
      @check_environment.reference_contents(
        @check_environment.data_policy_references(
          @check_environment.value_contract_policies(
            @check_environment.source_view_shape_values(
              @check_environment.read_mode_shapes(modes),
            ),
          ),
        ),
      ),
    ),
  )
  let view_member = @check_environment.member_at(environment, SourceViews, 0).unwrap()
  let view = @check_environment.source_view_carrier(schemas, view_member).unwrap()
  let scores = @check_environment.source_view_relation_scores(view).unwrap()
  assert_true(@check_environment.source_view_relation_keys(view) is Some(_))
  assert_true(
    physical_equal(
      @check_environment.source_relation_scores_schema(scores),
      @check_environment.source_view_carrier_schema(view),
    ),
  )
  assert_eq(
    @decode.object_length(
      @check_environment.source_relation_scores_source(scores),
    ),
    Some(1),
  )
  let original = @check_environment.reference_member(
    @check_environment.source_relation_scores_reference(scores),
  )
  assert_true(
    physical_equal(
      @check_environment.member_environment(original),
      @check_environment.member_environment(view_member),
    ),
  )
  assert_eq(
    @check_environment.member_index(original),
    @check_environment.member_index(view_member),
  )
  let foreign = @check_environment.check_carrier_schemas(
    carrier_modes(record_body(), "relation", facts=Some(facts)),
    carrier_limits(),
  ).unwrap()
  assert_true(
    @check_environment.source_view_carrier(foreign, view_member) is None,
  )
}

///|
test "SourceView score map shares the closed ScoreContract reader" {
  for
    wire in [
      "{\"relation_scores\":null}", "{\"relation_scores\":{\"id\":{}}}", "{\"relation_scores\":{\"id\":{\"domain\":\"\",\"normalization\":\"Identity\",\"range\":[0,1]}}}",
      "{\"relation_scores\":{\"id\":{\"domain\":\"Relevance\",\"normalization\":\"Identity\",\"range\":[1,0]}}}",
      "{\"relation_scores\":{\"id\":{\"domain\":\"Relevance\",\"normalization\":\"Identity\",\"range\":[0,1],\"higher_is_better\":false}}}",
      "{\"relation_scores\":{\"id\":{\"domain\":\"Relevance\",\"normalization\":\"Identity\",\"range\":[0,1],\"extra\":true}}}",
    ] {
    assert_true(
      @check_environment.check_carrier_schemas(
        carrier_modes(record_body(), "relation", facts=Some(@json.parse(wire))),
        carrier_limits(),
      )
      is Err({ kind: InvalidBody, .. }),
    )
  }
}

///|
test "SourceView score names require required nonnull Number fields" {
  let contract : Json = {
    "domain": "Relevance",
    "normalization": "Identity",
    "range": [0, 1],
  }
  for name in ["missing", "other", "at", "v"] {
    let facts : Json = {
      "relation_scores": Json::object(Map([(name, contract)])),
    }
    assert_true(
      @check_environment.check_carrier_schemas(
        carrier_modes(record_body(), "relation", facts=Some(facts)),
        carrier_limits(),
      )
      is Err({ kind: InvalidBody, .. }),
    )
  }
  for name in ["p", "q"] {
    let facts : Json = {
      "relation_scores": Json::object(Map([(name, contract)])),
    }
    assert_true(
      @check_environment.check_carrier_schemas(
        carrier_modes(relation_presence_body(), "relation", facts=Some(facts)),
        carrier_limits(),
      )
      is Err({ kind: InvalidBody, .. }),
    )
  }
}

///|
test "SourceView score admission preserves empty facts and cumulative work" {
  let facts_wire =
    #|{"relation_scores":{}}
  let modes = carrier_modes(
    record_body(),
    "relation",
    facts=Some(@json.parse(facts_wire)),
  )
  let (_, _, work, _) = @check_environment.carrier_schema_usage(
    @check_environment.check_carrier_schemas(modes, carrier_limits()).unwrap(),
  )
  assert_true(
    @check_environment.check_carrier_schemas(modes, {
      ..carrier_limits(),
      max_work: work,
    })
    is Ok(_),
  )
  assert_true(
    @check_environment.check_carrier_schemas(modes, {
      ..carrier_limits(),
      max_work: work - 1,
    })
    is Err({ kind: WorkLimit, .. }),
  )
  assert_true(
    @check_environment.check_carrier_schemas(
      carrier_modes(record_body(), "relation"),
      carrier_limits(),
    )
    is Ok(_),
  )
}
