///|
fn identity_limits() -> @pipeline_check_context.ProgramIdentityLimits {
  {
    max_work: 10000000,
    max_stages: 2,
    max_hash_bytes: 100000,
    max_hash_nodes: 10000,
    max_depth: 100,
  }
}

///|
test "Program source identities use the retained Program and bound values" {
  let (operations, references, bindings) = program_sources_fixture()
  let sources = @pipeline_check_context.bind_program_sources(
    operations, references, bindings, 10000000,
  ).unwrap()
  let v = @pipeline_check_context.identify_program_sources(
    sources,
    identity_limits(),
  ).unwrap()
  let preparation = @pipeline_check_context.operation_profiles_preparation(
    operations,
  )
  let capacity = @pipeline_check_context.source_producer_capacity(
    @pipeline_check_context.preparation_sources(preparation),
  )
  let rows = @pipeline_check_context.source_policy_rows(
    @pipeline_check_context.source_capacity_context(capacity),
  )
  let owned_requests = @pipeline_check_context.source_rows_requests(rows)
  for stage in 0..<@pipeline_check_context.program_identity_stage_count(v) {
    assert_true(
      @pipeline_check_context.program_identity_stage_requests(v, stage) is None,
    )
    assert_true(
      @pipeline_check_context.source_request_stage(owned_requests, stage)
      is None,
    )
  }
  for
    invalid in [
      -2147483648,
      -1,
      @pipeline_check_context.program_identity_stage_count(v),
      2147483647,
    ] {
    assert_true(
      @pipeline_check_context.program_identity_stage_requests(v, invalid)
      is None,
    )
  }
  // Fixed preimages: {version:"actql-parameter-values/0.1",values:{n:1,p:"é😀"}}
  // and the same envelope with p:"abc". Expected SHA-256 comes from the
  // independent Node canonical encoder, not this assembly's product output.
  assert_eq(
    @pipeline_check_context.program_identity_parameter_values_cid(v),
    "sha256:1a45020e7c1f85fcf07fd628eab887e48a4e830123d7f992eae6588254934875",
  )
  assert_true(
    physical_equal(@pipeline_check_context.program_identity_sources(v), sources),
  )
  let definition = @pipeline_check_context.program_identity_definition(v)
  assert_eq(@pipeline_check_context.program_identity_stage_count(v), 2)
  for invalid in [-2147483648, -1, 2, 2147483647] {
    assert_true(
      @pipeline_check_context.program_identity_stage_at(v, invalid) is None,
    )
  }
  let semantics = @program_refs.program_definition_semantics(definition)
  assert_true(
    @pipeline_check_context.program_identity_definition_cid(v) !=
    @program_refs.program_semantics_cid(semantics, 100000, 10000, 100),
  )
  let usage = @program_refs.parameter_usage(
    @pipeline_check_context.program_reference_values(references),
  )
  assert_true(
    physical_equal(@program_refs.program_semantics_usage(semantics), usage),
  )
  assert_eq(
    @pipeline_check_context.program_identity_definition_cid(v),
    @program_refs.program_definition_cid(definition, 10000, 1000, 100),
  )
  let (work, bytes, nodes) = @pipeline_check_context.program_identity_usage(v)
  assert_eq(
    work,
    @pipeline_check_context.program_sources_work(sources) +
    @program_refs.program_semantics_work(semantics) -
    @program_refs.usage_work(usage) +
    1 +
    @pipeline_check_context.program_identity_stage_count(v),
  )
  let limits = {
    ..identity_limits(),
    max_work: work,
    max_hash_bytes: bytes,
    max_hash_nodes: nodes,
  }
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, limits) is Ok(_),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_work: work - 1,
    })
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_hash_bytes: bytes - 1,
    })
    is Err(Hash(ParameterValues, _)),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_hash_nodes: nodes - 1,
    })
    is Err(Hash(ParameterValues, _)),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_stages: 1,
    })
    is Err(SourceSemantics(@program_refs.BudgetExceeded)),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_depth: 0,
    })
    is Err(SourceSemantics(@program_refs.StageHash(0, @encode.OutputLimit))),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_work: @pipeline_check_context.program_sources_work(sources),
    })
    is Err(BudgetExceeded),
  )
  for
    invalid in [
      { ..limits, max_work: -1, },
      { ..limits, max_stages: -1, },
      { ..limits, max_hash_bytes: -1, },
      { ..limits, max_hash_nodes: -1, },
      { ..limits, max_depth: -1, },
    ] {
    assert_true(
      @pipeline_check_context.identify_program_sources(sources, invalid)
      is Err(InvalidLimits),
    )
  }
  let (stage_bytes, _) = @program_refs.program_semantics_hash_usage(semantics)
  let (root_bytes, _) = @program_refs.program_definition_hash_usage(definition)
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_hash_bytes: stage_bytes,
    })
    is Err(Hash(ProgramSemantics, _)),
  )
  assert_true(
    @pipeline_check_context.identify_program_sources(sources, {
      ..limits,
      max_hash_bytes: stage_bytes + root_bytes,
    })
    is Err(Hash(Definition, _)),
  )
  let root_writer = @encode.hashing_writer(10000, 1000, 100)
  @program_refs.emit_program_definition(definition, root_writer)
  let (_, root_output_bytes, _) = @encode.finish_hash_usage(root_writer)
  let mut used_bytes = stage_bytes + root_bytes + root_output_bytes
  for i in 0..<@pipeline_check_context.program_identity_stage_count(v) {
    let stage = @pipeline_check_context.program_identity_stage_at(v, i).unwrap()
    let local_definition = @pipeline_check_context.stage_identity_definition(
      stage,
    )
    assert_eq(
      @program_refs.stage_definition_hash_usage(local_definition),
      (0, 0),
    )
    assert_true(
      physical_equal(
        @program_refs.stage_semantics_usage(
          @program_refs.stage_definition_semantics(local_definition),
        ),
        usage,
      ),
    )
    assert_true(
      physical_equal(
        @pipeline_check_context.stage_identity_parameter_values(stage),
        @program_refs.stage_parameter_values(
          @pipeline_check_context.program_reference_values(references),
          i,
        ).unwrap(),
      ),
    )
    assert_eq(
      @pipeline_check_context.stage_identity_parameter_values_cid(stage),
      @pipeline_check_context.program_identity_parameter_values_cid(v),
    )
    assert_eq(
      @pipeline_check_context.stage_identity_definition_cid(stage),
      @program_refs.stage_definition_cid(local_definition, 10000, 1000, 100),
    )
    assert_eq(
      @pipeline_check_context.stage_identity_local_body_cid(stage),
      @program_refs.stage_semantics_cid(
        @program_refs.stage_definition_semantics(local_definition),
        10000,
        1000,
        100,
      ),
    )
    assert_not_eq(
      @pipeline_check_context.stage_identity_local_body_cid(stage),
      @pipeline_check_context.stage_identity_definition_cid(stage),
    )
    assert_not_eq(
      @pipeline_check_context.stage_identity_local_body_cid(stage),
      @pipeline_check_context.program_identity_definition_cid(v),
    )
    assert_true(
      @pipeline_check_context.identify_program_sources(sources, {
        ..limits,
        max_hash_bytes: used_bytes,
      })
      is Err(Hash(StageDefinition(index), _)) &&
      index == i,
    )
    let stage_writer = @encode.hashing_writer(10000, 1000, 100)
    @program_refs.emit_stage_definition(local_definition, stage_writer)
    let (_, local_bytes, _) = @encode.finish_hash_usage(stage_writer)
    used_bytes += local_bytes
    assert_true(
      @pipeline_check_context.identify_program_sources(sources, {
        ..limits,
        max_hash_bytes: used_bytes,
      })
      is Err(Hash(StageParameterValues(index), _)) &&
      index == i,
    )
    let values_writer = @encode.hashing_writer(10000, 1000, 100)
    @references.emit_used_values(
      @pipeline_check_context.stage_identity_parameter_values(stage),
      values_writer,
    )
    let (_, value_bytes, _) = @encode.finish_hash_usage(values_writer)
    used_bytes += value_bytes
    assert_true(
      @pipeline_check_context.identify_program_sources(sources, {
        ..limits,
        max_hash_bytes: used_bytes,
      })
      is Err(Hash(StageParameterDeclarations(index), _)) &&
      index == i,
    )
    let declarations_writer = @encode.hashing_writer(10000, 1000, 100)
    @program_refs.emit_stage_parameter_declarations(
      @program_refs.stage_definition_semantics(local_definition),
      declarations_writer,
    )
    let (declarations_hash, declarations_bytes, _) = @encode.finish_hash_usage(
      declarations_writer,
    )
    assert_eq(
      @pipeline_check_context.stage_identity_parameter_declarations_cid(stage),
      "sha256:" + declarations_hash,
    )
    used_bytes += declarations_bytes
  }
  let (other_ops, other_refs, other_bindings) = program_sources_fixture(
    supplied=Some(cursor("{\"p\":\"abc\",\"n\":1}")),
  )
  let other_sources = @pipeline_check_context.bind_program_sources(
    other_ops, other_refs, other_bindings, 10000000,
  ).unwrap()
  let other = @pipeline_check_context.identify_program_sources(
    other_sources,
    identity_limits(),
  ).unwrap()
  assert_eq(
    @pipeline_check_context.program_identity_parameter_values_cid(other),
    "sha256:805409a8322f1f14a16edc67471a0c2fe798411e61a84f734a5c8417472a9c62",
  )
  assert_false(
    physical_equal(
      @pipeline_check_context.program_identity_sources(other),
      sources,
    ),
  )
  assert_eq(
    @pipeline_check_context.program_identity_definition_cid(other),
    @pipeline_check_context.program_identity_definition_cid(v),
  )
  assert_true(
    @pipeline_check_context.program_identity_parameter_values_cid(other) !=
    @pipeline_check_context.program_identity_parameter_values_cid(v),
  )
}

///|
test "stage identities retain local used values without sibling parameter dependencies" {
  let (operations, references, bindings) = program_sources_fixture(
    steps=Some("[{\"derive\":{\"p_copy\":\"$p\"}}]"),
    second_steps=Some("[{\"derive\":{\"n_copy\":\"$n\"}}]"),
  )
  let sources = @pipeline_check_context.bind_program_sources(
    operations, references, bindings, 10000000,
  ).unwrap()
  let v = @pipeline_check_context.identify_program_sources(
    sources,
    identity_limits(),
  ).unwrap()
  let a = @pipeline_check_context.program_identity_stage_at(v, 0).unwrap()
  let b = @pipeline_check_context.program_identity_stage_at(v, 1).unwrap()
  // Independently hashed declaration maps, including defaults but no values.
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_declarations_cid(a),
    "sha256:891828526d44e474c5e0b7db0ae69451eb5c96959e6cc43352003b93bf64c055",
  )
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_declarations_cid(b),
    "sha256:41352232db73a0a51a4056de2ab75fb181dd78e762d24c5beb3cf61c10b8c886",
  )
  // Independent canonical UTF-8/SHA-256 expectations for {values:{p:...}}
  // and {values:{n:1}}, with version actql-parameter-values/0.1.
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_values_cid(a),
    "sha256:f30e703574e88d1b41253227c7aea846fa3d751c653c08d7bbd228d029015889",
  )
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_values_cid(b),
    "sha256:1263254b6fb0c45a9562bd42a4e24a4704d43c52cfaaa27ea9887a95e44919e1",
  )
  assert_eq(
    @references.used_value_count(
      @pipeline_check_context.stage_identity_parameter_values(a),
    ),
    1,
  )
  assert_eq(
    @references.used_value_count(
      @pipeline_check_context.stage_identity_parameter_values(b),
    ),
    1,
  )
  let (ops2, refs2, bindings2) = program_sources_fixture(
    steps=Some("[{\"derive\":{\"p_copy\":\"$p\"}}]"),
    second_steps=Some("[{\"derive\":{\"n_copy\":\"$n\"}}]"),
    supplied=Some(cursor("{\"p\":\"abc\",\"n\":1}")),
  )
  let other = @pipeline_check_context.identify_program_sources(
    @pipeline_check_context.bind_program_sources(
      ops2, refs2, bindings2, 10000000,
    ).unwrap(),
    identity_limits(),
  ).unwrap()
  let other_a = @pipeline_check_context.program_identity_stage_at(other, 0).unwrap()
  let other_b = @pipeline_check_context.program_identity_stage_at(other, 1).unwrap()
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_declarations_cid(other_a),
    @pipeline_check_context.stage_identity_parameter_declarations_cid(a),
  )
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_declarations_cid(other_b),
    @pipeline_check_context.stage_identity_parameter_declarations_cid(b),
  )
  assert_eq(
    @pipeline_check_context.stage_identity_local_body_cid(other_a),
    @pipeline_check_context.stage_identity_local_body_cid(a),
  )
  assert_eq(
    @pipeline_check_context.stage_identity_local_body_cid(other_b),
    @pipeline_check_context.stage_identity_local_body_cid(b),
  )
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_values_cid(other_a),
    "sha256:9f0cd5274cf564d1a1569af59814570fad90a6fc9d73835a5b367ca4d0c92c59",
  )
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_values_cid(other_b),
    @pipeline_check_context.stage_identity_parameter_values_cid(b),
  )
  assert_eq(
    @pipeline_check_context.stage_identity_definition_cid(other_a),
    @pipeline_check_context.stage_identity_definition_cid(a),
  )
  assert_eq(
    @pipeline_check_context.stage_identity_definition_cid(other_b),
    @pipeline_check_context.stage_identity_definition_cid(b),
  )
  assert_false(
    physical_equal(
      @pipeline_check_context.stage_identity_parameter_values(other_b),
      @pipeline_check_context.stage_identity_parameter_values(b),
    ),
  )
  let (empty_ops, empty_refs, empty_bindings) = program_sources_fixture(
    second_steps=Some("[]"),
  )
  let empty = @pipeline_check_context.identify_program_sources(
    @pipeline_check_context.bind_program_sources(
      empty_ops, empty_refs, empty_bindings, 10000000,
    ).unwrap(),
    identity_limits(),
  ).unwrap()
  let empty_stage = @pipeline_check_context.program_identity_stage_at(empty, 1).unwrap()
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_declarations_cid(
      empty_stage,
    ),
    "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a",
  )
  assert_eq(
    @references.used_value_count(
      @pipeline_check_context.stage_identity_parameter_values(empty_stage),
    ),
    0,
  )
  assert_eq(
    @pipeline_check_context.stage_identity_parameter_values_cid(empty_stage),
    "sha256:c183484727a250f184812053fce437f9b9c90ca889a7a7505a9f9791d84a7b52",
  )
}
