///|
fn assert_infer_label_refusal_origin(
  result : Result[@program.Program, @query_program.Issue],
  offset : Int32,
) -> Unit raise {
  guard result is Err(InferKeyLabel(DuplicateLabel, Some(at))) else {
    match result {
      Err(issue) =>
        fail(
          "expected the typed located duplicate-label diagnostic: " +
          infer_defaults_issue_tag(issue),
        )
      Ok(_) => fail("expected refusal, not a completed Program")
    }
  }
  assert_eq(@origin.start(at).byte_offset, offset)
  assert_eq(@origin.span(at).source_path, "defaults.sql")
  assert_true(@origin.kind(at) is @origin.Authored)
}

///|
test "case-colliding historical labels refuse at their original INFER" {
  let environment = infer_member_environment()
  let context = infer_input_field_context(environment)
  let prefix = "FROM tickets AS old |> SET id = secret |> ASSERT UNIQUE BY (old.id, id) |> RENAME id AS `ID` |> SET `ID` = 'same' |> AS `current`"
  for script in [false, true] {
    assert_infer_label_refusal_origin(
      compile_infer_defaults(
        prefix +
        " |> INFER `model-task:risk-score.v1` INPUT (text) AS assessment",
        context,
        script,
      ),
      prefix.length() + 4,
    )
  }
}

///|
// Authored Number identity and time fields; the Model and Common checker use
// the existing task context. No physical Source or Model is executed.
fn infer_lineage_watermark_context() -> (
  @check.CheckEnvironment,
  @query_program.Context,
) {
  let environment = infer_member_environment()
  let source = @wire.admit(
    @source.parse_json(
      (
        #|{"values":{"schema":{"id":{"type":"number","nullable":false},"at":{"type":"number","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":7,"at":10,"text":"urgent"},{"id":8,"at":5,"text":"normal"}]},"as":"tickets"}
      ),
      construction_limits().source.source,
    ).unwrap(),
    construction_limits().source.tree,
  ).unwrap()
  (
    environment,
    {
      ..infer_member_context(environment),
      inputs: [
        {
          relation: [{ value: "tickets", quoted: false, }],
          name: "tickets",
          source: GeneratedValues(source),
          visible_fields: ["id", "at", "text"],
          graph_bindings: [],
        },
      ],
    },
  )
}

///|
test "omitted key after flat row watermark agrees with the same explicit prefix" {
  let (environment, context) = infer_lineage_watermark_context()
  let prefix = "FROM tickets |> watermark_rows(time: at, late_policy: 'mark', watermark_ms: 0) |> ASSERT UNIQUE BY (id)"
  let explicit = compile_infer_defaults(
    prefix +
    " |> INFER `model-task:risk-score.v1` ITEM KEY (id) INPUT (text) KEEP (*) AS assessment",
    context,
    true,
  ).unwrap()
  let omitted = compile_infer_defaults(
    prefix + " |> INFER `model-task:risk-score.v1` INPUT (text) AS assessment",
    context,
    true,
  ).unwrap()
  assert_eq(semantic(omitted), semantic(explicit))
  assert_shorthand_checked_identity(
    check_shorthand_identity_program(omitted, environment),
    check_shorthand_identity_program(explicit, environment),
  )
}

///|
test "WITH row watermark retains the actual surviving key label correspondence" {
  let (environment, context) = infer_lineage_watermark_context()
  for
    prefix in [
      "FROM (FROM tickets |> RENAME id AS ticket) |> watermark_rows(time: at, late_policy: 'mark', watermark_ms: 0) |> ASSERT UNIQUE BY (ticket)",
      "WITH marked AS (FROM (FROM tickets |> RENAME id AS ticket) |> watermark_rows(time: at, late_policy: 'mark', watermark_ms: 0)) FROM marked |> ASSERT UNIQUE BY (ticket)",
    ] {
    let explicit = compile_infer_defaults(
      prefix +
      " |> INFER `model-task:risk-score.v1` ITEM KEY (ticket) INPUT (text) KEEP (*) AS assessment",
      context,
      true,
    ).unwrap()
    let omitted = compile_infer_defaults(
      prefix + " |> INFER `model-task:risk-score.v1` INPUT (text) AS assessment",
      context,
      true,
    ).unwrap()
    assert_eq(semantic(omitted), semantic(explicit))
    assert_shorthand_checked_identity(
      check_shorthand_identity_program(omitted, environment),
      check_shorthand_identity_program(explicit, environment),
    )
    let key = infer_defaults_checked_input_key(
      check_shorthand_identity_program(omitted, environment),
    )
    assert_true(
      infer_defaults_object_field(key, "ticket").shape is @contract.Number,
    )
  }
}

///|
test "explicit and omitted INFER keys retain the original exact Signed64 domain" {
  let environment = infer_member_environment()
  let source = @wire.admit(
    @source.parse_json(
      (
        #|{"values":{"schema":{"id":{"type":"int64","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"9007199254740992","text":"first"},{"id":"9007199254740993","text":"second"}]},"as":"tickets"}
      ),
      construction_limits().source.source,
    ).unwrap(),
    construction_limits().source.tree,
  ).unwrap()
  let base = infer_member_context(environment)
  let context = {
    ..base,
    inputs: [
      {
        relation: [{ value: "tickets", quoted: false, }],
        name: "tickets",
        source: GeneratedValues(source),
        visible_fields: ["id", "text"],
        graph_bindings: [],
      },
    ],
  }
  let prefix = "FROM tickets |> ASSERT UNIQUE BY (id) |> INFER `model-task:risk-score.v1`"
  for script in [false, true] {
    let explicit = compile_infer_defaults(
      prefix + " ITEM KEY (id) INPUT (text) AS assessment",
      context,
      script,
    ).unwrap()
    let omitted = compile_infer_defaults(
      prefix + " INPUT (text) AS assessment",
      context,
      script,
    ).unwrap()
    assert_eq(semantic(explicit), semantic(omitted))
    for program in [explicit, omitted] {
      let key = infer_defaults_checked_input_key(
        check_shorthand_identity_program(program, environment),
      )
      assert_true(
        infer_defaults_object_field(key, "id").shape is @contract.Signed64,
      )
    }
  }
}
