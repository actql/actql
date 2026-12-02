///|
fn assert_stage_definition(
  empty : Bool,
  index : Int32,
  id : String,
  semantics_cid : String,
  expected : String,
  expected_cid : String,
) -> Unit raise {
  let (requests, stages) = fixture(used_bindings=true, empty~)
  let usage = @program_references.check_declaration_usage(
    @program_references.prepare(requests, stages, caps()).unwrap(),
    max_work=8000000,
  ).unwrap()
  let semantics = @program_references.stage_semantics_at(usage, index).unwrap()
  let (renamed_requests, renamed_stages) = fixture(
    used_bindings=true,
    empty~,
    annotations=true,
  )
  let renamed_usage = @program_references.check_declaration_usage(
    @program_references.prepare(renamed_requests, renamed_stages, caps()).unwrap(),
    max_work=8000000,
  ).unwrap()
  let renamed = @program_references.prepare_stage_definition(
    @program_references.stage_semantics_at(renamed_usage, index).unwrap(),
    10000,
    1000,
    100,
  )
  assert_eq(@program_references.stage_definition_id(renamed), "renamed-" + id)
  assert_eq(
    @program_references.stage_definition_semantics_cid(renamed),
    semantics_cid,
  )
  assert_not_eq(
    @program_references.stage_definition_cid(renamed, 10000, 1000, 100),
    expected_cid,
  )
  let renamed_writer = @encode.writer(10000, 1000, 100)
  @program_references.emit_stage_definition(renamed, renamed_writer)
  assert_eq(
    @encode.finish(renamed_writer),
    expected.replace(
      old="\"id\":\"" + id + "\"",
      new="\"id\":\"renamed-" + id + "\"",
    ),
  )
  let v = @program_references.prepare_stage_definition(
    semantics, 10000, 1000, 100,
  )
  assert_true(
    physical_equal(@program_references.stage_definition_semantics(v), semantics),
  )
  assert_eq(@program_references.stage_definition_id(v), id)
  assert_eq(
    @program_references.stage_definition_semantics_cid(v),
    semantics_cid,
  )
  let (bytes, nodes) = @program_references.stage_definition_hash_usage(v)
  assert_eq(
    @program_references.stage_definition_hash_usage(
      @program_references.prepare_stage_definition(semantics, bytes, nodes, 100),
    ),
    (bytes, nodes),
  )
  for
    (b, n, d) in [
      (bytes - 1, nodes, 100),
      (bytes, nodes - 1, 100),
      (bytes, nodes, 0),
    ] {
    try @program_references.prepare_stage_definition(semantics, b, n, d) catch {
      @encode.OutputLimit => ()
      e => raise e
    } noraise {
      _ => fail("partial stage preparation escaped")
    }
  }
  let writer = @encode.writer(10000, 1000, 100)
  @program_references.emit_stage_definition(v, writer)
  assert_eq(@encode.finish(writer), expected)
  let measure = @encode.measuring_writer(10000, 1000, 100)
  @program_references.emit_stage_definition(v, measure)
  let size = @encode.finish_measurement(measure)
  assert_eq(
    @program_references.stage_definition_cid(v, size, 4, 1),
    expected_cid,
  )
  for (b, n, d) in [(size - 1, 4, 1), (size, 3, 1), (size, 4, 0)] {
    try @program_references.stage_definition_cid(v, b, n, d) catch {
      @encode.OutputLimit => ()
      e => raise e
    } noraise {
      _ => fail("expected definition output limit")
    }
  }
  let failed = @encode.hashing_writer(size - 1, 4, 1)
  try @program_references.emit_stage_definition(v, failed) catch {
    @encode.OutputLimit => ()
    e => raise e
  } noraise {
    _ => fail("expected output limit")
  }
  try @encode.finish_hash(failed) catch {
    @encode.ClosedWriter => ()
    e => raise e
  } noraise {
    _ => fail("partial stage digest escaped")
  }
  // Parent identity is not a local definition member.
  let (other_requests, other_stages) = fixture(
    used_bindings=true,
    empty~,
    root_id="another-parent",
  )
  let other = @program_references.check_declaration_usage(
    @program_references.prepare(other_requests, other_stages, caps()).unwrap(),
    max_work=8000000,
  ).unwrap()
  let other_stage = @program_references.stage_semantics_at(other, index).unwrap()
  assert_false(physical_equal(other_stage, semantics))
  assert_eq(
    @program_references.stage_definition_cid(
      @program_references.prepare_stage_definition(
        other_stage, 10000, 1000, 100,
      ),
      size,
      4,
      1,
    ),
    expected_cid,
  )
}
