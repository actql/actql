///|
test "original two-stage repeated imports retain producer identity within their construction envelopes" {
  let source = local_program_source(true, untyped=true)
  let limits = local_program_limits()
  let environment = @local.prepare_environment(
    source,
    local_environment_fixture(),
    {
      max_work: limits.max_work,
      max_nodes: limits.max_nodes,
      max_text_bytes: limits.max_text_bytes,
      max_depth: limits.max_depth,
    },
  ).unwrap()
  let read = @stage_results.begin_local_program_read(
    source,
    limits,
    environment=Some(environment),
  ).unwrap()
  let peaks : Array[@shape.CollectionConstructionExtent] = []
  for _ in 0..<200 {
    let before = @stage_results.local_program_read_phase(read)
    if before == Complete {
      break
    }
    let quote = @stage_results.local_program_read_step_construction(read)
    if before == Imports {
      peaks.push(quote.unwrap().peak)
    }
    let next = @stage_results.advance_local_program_read(read)
    assert_false(next == Failed)
    if quote is Some(q) {
      let held = @stage_results.local_program_read_step_retained_extent(
        read, before,
      ).unwrap()
      assert_true(q.peak.record_headers >= held.extent.record_headers)
      assert_true(q.peak.reference_slots >= held.extent.reference_slots)
      assert_true(q.peak.scalar_words >= held.extent.scalar_words)
    }
  }
  assert_eq(peaks.length(), 2)
  assert_true(peaks[1].record_headers > peaks[0].record_headers)
  let (result, _) = @stage_results.take_local_program_read(read)
    .unwrap()
    .unwrap()
  guard result is Publication(wiring) else { fail("publication expected") }
  let producer = @stage_results.wiring_stage_at(wiring, 0).unwrap()
  let imported = @stage_results.attached_imports(
    @stage_results.wiring_imports_at(wiring, 1).unwrap(),
  )
  assert_eq(@stage_results.import_count(imported), 2)
  for i in 0..<2 {
    assert_true(
      physical_equal(
        @stage_results.input_stage(
          @stage_results.import_at(imported, i).unwrap(),
        ),
        producer,
      ),
    )
  }
}
