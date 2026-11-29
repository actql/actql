///|
test "File STORE destination funds retained roots and one opening peak" {
  let root = "/physical/file-store/destination"
  let diagnostics = 256
  let nested = "child/input-000.jsonl"
  for
    (relative, roots, named_bytes) in [
      (nested, 2L, root.length() + 1 + nested.length()),
      ("input-000.jsonl", 1L, root.length()),
    ] {
    let (root_retained, root_peak) = local_project_file_directory_root_extent_for_bytes(
      named_bytes, diagnostics,
    ).unwrap()
    let controls = @execution.preparation_representation_cost({
      record_headers: 10L + 3L * roots,
      reference_slots: 15L + 6L * roots,
      scalar_words: 8L + 5L * roots,
      owned_utf16_units: 2L * relative.length().to_int64(),
      owned_wire_bytes: 0L,
    }).unwrap()
    guard local_project_file_store_destination_capacity(
        root, relative, diagnostics,
      )
      is Some((capacity, scratch)) else {
      fail("destination quote refused " + relative)
    }
    let retained = controls + roots * root_retained
    let opening = controls + root_peak + (roots - 1L) * root_retained
    assert_eq(@execution.execution_capacity_retained_bytes(capacity), retained)
    assert_eq(
      @execution.execution_capacity_execution_bytes(capacity),
      Int64::max(retained, opening),
    )
    assert_true(scratch > 0L)
  }
}

///|
test "File STORE destination keeps its path, depth and diagnostic bounds" {
  let root = "r".repeat(4096)
  let relative = "x".repeat(4096)
  let deepest = "a/".repeat(127) + "input-000.jsonl"
  assert_true(
    local_project_file_store_destination_capacity(root, relative, 256)
    is Some(_),
  )
  assert_true(
    local_project_file_store_destination_capacity(root, deepest, 256) is Some(_),
  )
  assert_true(
    local_project_file_store_destination_capacity(root + "r", relative, 256)
    is None,
  )
  assert_true(
    local_project_file_store_destination_capacity(root, relative + "x", 256)
    is None,
  )
  assert_true(
    local_project_file_store_destination_capacity(root, "a/" + deepest, 256)
    is None,
  )
  assert_true(
    local_project_file_store_destination_capacity(root, relative, 0) is None,
  )
}
