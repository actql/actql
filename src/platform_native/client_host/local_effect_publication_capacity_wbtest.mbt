///|
test "Native completed canonical dependencies retain data without accumulating parser scratch" {
  let wire = "{\"a\":[1,{\"key\":\"value\"}],\"text\":\"original\"}"
  let cid = "sha256:" + @sha.text_hex(wire).unwrap()
  let body = @publication.admit_hashed_effect_dependency_body(
    "schema_evidence", cid, wire, 16384, 1024, 20,
  ).unwrap()
  // The actual returned dependency keeps the original immutable text. Its
  // admission/identity rules are unchanged; a foreign identity still refuses.
  assert_eq(@publication.captured_effect_dependency_body_json(body), wire)
  assert_true(
    @publication.admit_hashed_effect_dependency_body(
      "schema_evidence",
      "sha256:" + "0".repeat(64),
      wire,
      16384,
      1024,
      20,
    )
    is Err(_),
  )
  let old = @local.installed_effect_normalized_dependency_capacity(
    16384, 1024, 20,
  ).unwrap()
  let returned = @local.installed_effect_canonical_body_capacity(
    16384, 1024, 20,
  ).unwrap()
  // Failure and callback-time backing keep the complete original peak. Only
  // nonescaping parser/index/Unicode families stop accumulating as outputs.
  assert_true(
    @execution.execution_capacity_execution_bytes(returned) >=
    @execution.execution_capacity_execution_bytes(old),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(returned) <
    @execution.execution_capacity_retained_bytes(old),
  )
  assert_true(
    @local.installed_effect_canonical_body_capacity(0, 1024, 20) is None,
  )
  assert_true(
    @local.installed_effect_canonical_body_capacity(16384, 0, 20) is None,
  )
  assert_true(
    @local.installed_effect_canonical_body_capacity(16384, 1024, 0) is None,
  )
}

///|
test "an original Relation body keeps its retained size but does not normalize the entire wire as one key" {
  let bytes = 3340919
  let nodes = 24003
  let depth = 3
  let raw = @local.installed_effect_canonical_body_capacity(bytes, nodes, depth).unwrap()
  // Six thousand scalar rows with the original id/payload/tag schema.
  let exact = @local.installed_effect_canonical_body_capacity_with_key_extent(
    bytes, nodes, depth, 72009, 7,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(exact),
    @execution.execution_capacity_retained_bytes(raw),
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(exact) <
    @execution.execution_capacity_execution_bytes(raw),
  )
  assert_true(
    @local.installed_effect_canonical_body_capacity_with_key_extent(
      bytes,
      nodes,
      depth,
      bytes + 1,
      bytes,
    )
    is None,
  )
}
