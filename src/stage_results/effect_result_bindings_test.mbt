///|
fn effect_binding_inputs(
  effects : String,
  reference_nullable~ : Bool? = None,
  amount_nullable~ : Bool = false,
  amount_type~ : @contract.Contract? = None,
  header_work~ : Int32 = 32,
) -> (@stage_results.Checked, @syntax.EffectHeaders) {
  let fields = if reference_nullable is Some(_) {
    "[\"amount\",\"ref\"]"
  } else {
    "[\"amount\"]"
  }
  let operations = prepared(
    "{\"from\":\"rows\",\"fields\":" + fields + "}",
    effects=",\"effects\":" + effects,
    reference_nullable~,
    amount_nullable~,
    amount_type~,
  )
  let checked = @stage_results.check(operations, limits()).unwrap()
  let program = @parameters.program(@parameters.operations_source(operations))
  let headers = @syntax.collect_effect_headers(program, 8, header_work).unwrap()
  (checked, headers)
}

///|
test "Effect Result bindings retain exact Stage definitions and budget" {
  let effects = "{\"update\":{\"update\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.update.v1\",\"from\":{\"result\":\"r\"},\"id\":\"amount\",\"set\":{\"value\":{\"field\":\"amount\"}}}}," +
    "\"upsert\":{\"upsert\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.upsert.v1\",\"from\":{\"result\":\"r\"},\"key\":\"amount\",\"set\":{\"value\":{\"literal\":1}}}}}"
  let (checked, headers) = effect_binding_inputs(effects)
  let bindings = @stage_results.bind_effect_results(headers, checked, 12).unwrap()
  assert_eq(@stage_results.effect_result_binding_count(bindings), 4)
  assert_eq(@stage_results.effect_result_bindings_work(bindings), 12)
  assert_true(
    physical_equal(
      @stage_results.effect_result_bindings_owner(bindings),
      checked,
    ),
  )
  assert_true(
    physical_equal(
      @stage_results.effect_result_bindings_headers(bindings),
      headers,
    ),
  )
  for index in 0..<4 {
    let binding = @stage_results.effect_result_binding_at(bindings, index).unwrap()
    let header = @stage_results.effect_result_binding_header(binding)
    let stage = @stage_results.stage_at(
      checked,
      @syntax.effect_header_stage(header),
    ).unwrap()
    let expected = @results.lookup(stage, "r").unwrap()
    assert_true(
      physical_equal(
        @stage_results.effect_result_binding_result(binding).unwrap(),
        expected,
      ),
    )
  }
  let update = @stage_results.effect_result_binding_at(bindings, 0).unwrap()
  assert_eq(@stage_results.effect_result_field_binding_count(update), 2)
  let selector = @stage_results.effect_result_field_binding_at(update, 0).unwrap()
  assert_eq(
    @stage_results.effect_result_field_binding_role(selector),
    EffectSelector,
  )
  assert_eq(
    @schema.field_reference_name(
      @stage_results.effect_result_field_binding_field(selector),
    ),
    "amount",
  )
  assert_eq(
    @stage_results.effect_result_field_binding_role(
      @stage_results.effect_result_field_binding_at(update, 1).unwrap(),
    ),
    EffectValue("value"),
  )
  let upsert = @stage_results.effect_result_binding_at(bindings, 1).unwrap()
  assert_eq(@stage_results.effect_result_field_binding_count(upsert), 1)
  assert_eq(
    @stage_results.effect_result_field_binding_role(
      @stage_results.effect_result_field_binding_at(upsert, 0).unwrap(),
    ),
    EffectUpsertKey,
  )
  assert_true(@stage_results.effect_result_binding_at(bindings, -1) is None)
  assert_true(@stage_results.effect_result_binding_at(bindings, 4) is None)
  assert_eq(
    @stage_results.effect_result_binding_issue_kind(
      @stage_results.bind_effect_results(headers, checked, 11).unwrap_err(),
    ),
    WorkLimit,
  )
  assert_eq(
    @stage_results.effect_result_binding_issue_kind(
      @stage_results.bind_effect_results(headers, checked, -1).unwrap_err(),
    ),
    InvalidLimits,
  )
  let (foreign, _) = effect_binding_inputs(effects)
  assert_eq(
    @stage_results.effect_result_binding_issue_kind(
      @stage_results.bind_effect_results(headers, foreign, 12).unwrap_err(),
    ),
    ForeignProgram,
  )
}

///|
test "Effect Result bindings reject absent selector and value fields" {
  for (selector, values) in [("missing", "amount"), ("amount", "missing")] {
    let effects = "{\"update\":{\"update\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.update.v1\",\"from\":{\"result\":\"r\"},\"id\":\"" +
      selector +
      "\",\"set\":{\"value\":{\"field\":\"" +
      values +
      "\"}}}}}"
    let (checked, headers) = effect_binding_inputs(effects)
    let issue = @stage_results.bind_effect_results(headers, checked, 10).unwrap_err()
    assert_eq(
      @stage_results.effect_result_binding_issue_kind(issue),
      MissingField,
    )
    assert_eq(@stage_results.effect_result_binding_issue_stage(issue), 0)
    assert_eq(
      @stage_results.effect_result_binding_issue_effect(issue),
      "update",
    )
    assert_eq(
      @stage_results.effect_result_binding_issue_field(issue),
      Some("missing"),
    )
  }
}

///|
test "Effect Result bindings reject absent command ResourceRef field" {
  let effects = "{\"command\":{\"command\":{\"target\":{\"field\":\"missing\"},\"contract\":\"command:crm.invoke.v1\",\"from\":{\"result\":\"r\"},\"input\":{}}}}"
  let (checked, headers) = effect_binding_inputs(effects)
  assert_eq(
    @stage_results.effect_result_binding_issue_kind(
      @stage_results.bind_effect_results(headers, checked, 4).unwrap_err(),
    ),
    MissingField,
  )
}

///|
test "Effect Result bindings retain command target and input field types" {
  let effects = "{\"command\":{\"command\":{\"target\":{\"field\":\"ref\"},\"contract\":\"command:crm.invoke.v1\",\"from\":{\"result\":\"r\"},\"input\":{\"value\":{\"field\":\"amount\"}}}}}"
  let (checked, headers) = effect_binding_inputs(
    effects,
    reference_nullable=Some(false),
  )
  let bindings = @stage_results.bind_effect_results(headers, checked, 6).unwrap()
  let first = @stage_results.effect_result_binding_at(bindings, 0).unwrap()
  assert_eq(@stage_results.effect_result_field_binding_count(first), 2)
  assert_eq(
    @stage_results.effect_result_field_binding_role(
      @stage_results.effect_result_field_binding_at(first, 0).unwrap(),
    ),
    EffectCommandTarget,
  )
  assert_eq(
    @stage_results.effect_result_field_binding_role(
      @stage_results.effect_result_field_binding_at(first, 1).unwrap(),
    ),
    EffectValue("value"),
  )
  let target = @stage_results.effect_result_field_binding_at(first, 0).unwrap()
  assert_eq(
    @contract.nonnull_resource_ref_kind(
      @schema.field_contract(
        @stage_results.effect_result_field_binding_field(target),
      ),
    ),
    Some("crm/account"),
  )
}

///|
test "Effect Result bindings reject numeric or nullable command targets" {
  for (field, nullable) in [("amount", false), ("ref", true)] {
    let effects = "{\"command\":{\"command\":{\"target\":{\"field\":\"" +
      field +
      "\"},\"contract\":\"command:crm.invoke.v1\",\"from\":{\"result\":\"r\"},\"input\":{}}}}"
    let (checked, headers) = effect_binding_inputs(
      effects,
      reference_nullable=Some(nullable),
    )
    let issue = @stage_results.bind_effect_results(headers, checked, 6).unwrap_err()
    assert_eq(
      @stage_results.effect_result_binding_issue_kind(issue),
      InvalidCommandTarget,
    )
    assert_eq(
      @stage_results.effect_result_binding_issue_field(issue),
      Some(field),
    )
  }
}

///|
test "Effect Result bindings cover match, upsert, and command inputs" {
  let cases = [
    "{\"update\":{\"update\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.update.v1\",\"from\":{\"result\":\"r\"},\"match\":{\"target_field\":\"Id\",\"result_field\":\"missing\"},\"set\":{\"value\":{\"literal\":1}}}}}",
    "{\"upsert\":{\"upsert\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.upsert.v1\",\"from\":{\"result\":\"r\"},\"key\":\"missing\",\"set\":{\"value\":{\"literal\":1}}}}}",
    "{\"command\":{\"command\":{\"target\":{\"field\":\"ref\"},\"contract\":\"command:crm.invoke.v1\",\"from\":{\"result\":\"r\"},\"input\":{\"value\":{\"field\":\"missing\"}}}}}",
  ]
  for effects in cases {
    let (checked, headers) = effect_binding_inputs(
      effects,
      reference_nullable=Some(false),
    )
    let issue = @stage_results.bind_effect_results(headers, checked, 8).unwrap_err()
    assert_eq(
      @stage_results.effect_result_binding_issue_kind(issue),
      MissingField,
    )
    assert_eq(
      @stage_results.effect_result_binding_issue_field(issue),
      Some("missing"),
    )
  }
}

///|
test "Effect tuple binding retains each target component and the same repeated Result field" {
  for
    (operation, selector, extra) in [
      ("delete", "match_tuple", ""),
      ("upsert", "key_tuple", ",\"set\":{\"value\":{\"literal\":1}}"),
    ] {
    let effects = "{\"effect\":{\"" +
      operation +
      "\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.record.v1\",\"from\":{\"result\":\"r\"},\"" +
      selector +
      "\":[{\"target_field\":\"a\",\"result_field\":\"amount\"},{\"target_field\":\"b\",\"result_field\":\"amount\"}]" +
      extra +
      "}}}"
    let (checked, headers) = effect_binding_inputs(effects, header_work=64)
    let bindings = @stage_results.bind_effect_results(headers, checked, 12).unwrap()
    let effect = @stage_results.effect_result_binding_at(bindings, 0).unwrap()
    let first = @stage_results.effect_result_field_binding_at(effect, 0).unwrap()
    let second = @stage_results.effect_result_field_binding_at(effect, 1).unwrap()
    assert_eq(
      @stage_results.effect_result_field_binding_role(first),
      EffectTupleSelector("a"),
    )
    assert_eq(
      @stage_results.effect_result_field_binding_role(second),
      EffectTupleSelector("b"),
    )
    let result = @stage_results.effect_result_binding_result(effect).unwrap()
    let original = @schema.lookup_reference(
      @results.output_schema(result),
      "amount",
    ).unwrap()
    for component in [first, second] {
      let field = @stage_results.effect_result_field_binding_field(component)
      assert_eq(@schema.field_reference_name(field), "amount")
      assert_true(
        physical_equal(
          @schema.field_contract(field),
          @schema.field_contract(original),
        ),
      )
    }
    let (bad, bad_headers) = effect_binding_inputs(
      effects.replace(
        old="\"result_field\":\"amount\"",
        new="\"result_field\":\"other\"",
      ),
      header_work=64,
    )
    let issue = @stage_results.bind_effect_results(bad_headers, bad, 12).unwrap_err()
    assert_eq(
      @stage_results.effect_result_binding_issue_field(issue),
      Some("other"),
    )
  }
}

///|
test "literal create has no Result owner and cannot gain field authority" {
  let effects = "{\"create\":{\"create\":{\"target\":\"crm\",\"mapping\":\"mapping:crm.create.v1\",\"payload\":{}}}}"
  let (checked, headers) = effect_binding_inputs(effects)
  let bindings = @stage_results.bind_effect_results(headers, checked, 2).unwrap()
  assert_eq(@stage_results.effect_result_binding_count(bindings), 2)
  assert_true(
    @stage_results.effect_result_binding_result(
      @stage_results.effect_result_binding_at(bindings, 0).unwrap(),
    )
    is None,
  )
  assert_eq(
    @stage_results.effect_result_field_binding_count(
      @stage_results.effect_result_binding_at(bindings, 0).unwrap(),
    ),
    0,
  )
}
