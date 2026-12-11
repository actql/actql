///|
extern "js" fn capture_heap_used_after_gc() -> Double =
  #|() => {
  #|  const v8 = process.getBuiltinModule("node:v8");
  #|  let gc = globalThis.gc;
  #|  if (gc === undefined) {
  #|    v8.setFlagsFromString("--expose_gc");
  #|    gc = process.getBuiltinModule("node:vm").runInNewContext("gc");
  #|    v8.setFlagsFromString("--no-expose_gc");
  #|  }
  #|  gc();
  #|  return process.memoryUsage().heapUsed;
  #|}

///|
test "100000-row stored capture reservation covers both live trees under the Local byte limit" {
  let row_count = 100000
  let fixture = commit_read_fixture(row_count~)
  let rows = stored_publication_test_rows(fixture)
  let capture = fixture.originals[4]
  let capture_cid = @run_publication.publication_contract_identity(capture)
  let wire = @run_publication.publication_contract_json(capture)
  let body = @utf8.encode(wire)
  let limits : @source.ParseLimits = {
    max_input_bytes: body.length(),
    max_nodes: body.length(),
    max_depth: 32,
  }
  // A reference-only Capture has a small fixed tree. Hold independent pairs
  // and average their retained bytes so V8's GC noise is not larger than the
  // footprint that the exact reservation must cover.
  let copies = 64
  let pairs = Array(capacity=copies)
  let baseline = capture_heap_used_after_gc()
  for _ in 0..<copies {
    let source_tree = @source.parse_json_bytes_preserving(body, limits).unwrap()
    let canonical_tree = @json.from_source(
      source_tree,
      limits.max_nodes,
      limits.max_depth,
      body.length(),
      data_keys=true,
    )
    pairs.push((source_tree, canonical_tree))
  }
  let coheld = (capture_heap_used_after_gc() - baseline) / copies.to_double()
  // Both observed trees must still be reachable at the sample.
  for (source_tree, canonical_tree) in pairs {
    assert_true(source_tree.value is @source.Object(_))
    assert_true(@json.object_field(canonical_tree, "effect_context") is Some(_))
  }

  let mut reserved = 0L
  let local_bytes = 512L * 1024L * 1024L
  let owner = stored_publication_test_load(
    fixture,
    cid => Ok(rows.get(cid)),
    () => Ok(()),
    read_captured_run=Some((cid, remaining) => {
      guard cid == capture_cid && remaining == body.length() else {
        return Err(80)
      }
      Ok(Some(body))
    }),
    fund_capture=Some(
      (
        body.length(),
        inventory => {
          // Independent tariff vector for the exact inventory sent to the
          // production funding callback. The budget includes both byte branches.
          reserved = 16L * inventory.record_headers +
            8L * inventory.reference_slots +
            8L * inventory.scalar_words +
            2L * inventory.owned_utf16_units +
            inventory.owned_wire_bytes
          reserved < local_bytes
        },
      ),
    ),
  ).unwrap()
  owner.cancel()
  fixture.preparation.cancel()
  assert_true(coheld > 0.0)
  assert_true(reserved > 0L && reserved < local_bytes)
  assert_true(reserved.to_double() >= coheld)
  println(
    "stored_capture_rows=\{row_count} reserved_bytes=\{reserved} coheld_heap_bytes=\{coheld} limit_bytes=\{local_bytes}",
  )
}
