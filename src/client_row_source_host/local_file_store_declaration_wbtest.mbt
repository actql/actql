///|
test "Local File STORE retains the original Unicode collection and Command preimages" {
  let limits = { ..declaration_limits, max_bytes: 1682, }
  let command = local_file_store_command("destination", limits)
  assert_eq(ref_cid(command.input), command.input_cid)
  assert_eq(ref_cid(command.output), command.output_cid)
  let catalog = "sha256:97249313c83d56bbbed5c5366ed12d1ea57e9b7ffeaac26e34ab94f19f2174c8"
  let manifest = "sha256:bf8c09904709e4ec3b2fc8de1bfc6c99ef01afe991d5884ded2413409cc3a9ea"
  let original = local_file_store_declaration(
    "destination", "/original/空/🍀", catalog, manifest, command, limits,
  )
  assert_eq(
    local_file_source_identity(original.command_wire),
    "sha256:13c54f153be4f1ff5893908c748ae8d1aad9639d0cfa5df0a60a91e963661d8b",
  )
  assert_eq(
    local_file_source_identity(original.mapping_wire),
    "sha256:22cacc6fa9825ec9db18f7c2cec35a0bd263d4ce2864220aa38c586c48412ab0",
  )
  assert_eq(
    local_file_source_identity(original.identity_wire),
    "sha256:794b62794dc07a2f2e2b18a9026cfb2971ab5263dad6e9815e1bcdf7d9861571",
  )
  assert_eq(original.target.root, "/original/空/🍀")
  assert_eq(original.target.target_ref, "connector://destination/files")
  assert_eq(
    original.target.resource_identity_cid,
    local_file_source_identity(original.identity_wire),
  )
  assert_eq(original.target.command_cid, command.cid)
  guard @json.parse(original.mapping_wire) is Object(fields) else {
    fail("the original STORE Mapping must be an object")
  }
  guard fields.get("mapping_contract_cid") is Some(String(mapping_cid)) &&
    fields.get("resource_identity_cid") is Some(String(resource_identity_cid)) else {
    fail("the original STORE Mapping must bind both typed CIDs")
  }
  assert_eq(mapping_cid, original.target.mapping_cid)
  assert_eq(resource_identity_cid, original.target.resource_identity_cid)
  assert_eq(original.mapping_wire.length(), 1682)
  let smaller = { ..limits, max_bytes: limits.max_bytes - 1, }
  try
    local_file_store_declaration(
      "destination", "/original/空/🍀", catalog, manifest, command, smaller,
    )
  catch {
    _ => ()
  } noraise {
    _ => fail("STORE mapping writer accepted one byte below the exact original")
  }
}

///|
test "Local File issues the completed Catalog and keeps its STORE after read profile binding" {
  let selected : LocalFileSourceDeclarationLimits = {
    max_files: 8,
    max_entries: 16,
    max_pages: 8,
    max_attempts: 8,
    max_listing_bytes: 16777216,
    max_duration_ms: 30000,
    max_path_bytes: 256,
    max_page_bytes: 65536,
  }
  let (original, _, _) = issue_local_file_source_declaration(
    "destination", "/original/空/🍀", true, selected,
  ).unwrap()
  assert_eq(
    original.catalog_cid,
    "sha256:97249313c83d56bbbed5c5366ed12d1ea57e9b7ffeaac26e34ab94f19f2174c8",
  )
  guard local_file_store_declaration_wires(original)
    is Some((command, mapping, identity)) else {
    fail("the original Local File declaration must carry its STORE")
  }
  assert_eq(
    local_file_source_identity(command),
    "sha256:13c54f153be4f1ff5893908c748ae8d1aad9639d0cfa5df0a60a91e963661d8b",
  )
  assert_eq(
    local_file_source_identity(mapping),
    "sha256:22cacc6fa9825ec9db18f7c2cec35a0bd263d4ce2864220aa38c586c48412ab0",
  )
  assert_eq(
    local_file_source_identity(identity),
    "sha256:794b62794dc07a2f2e2b18a9026cfb2971ab5263dad6e9815e1bcdf7d9861571",
  )
  let source = "connector://destination/contents#records"
  let profiled = bind_installed_row_read_profile(original, source).unwrap()
  assert_true(
    physical_equal(original.local_file_store, profiled.local_file_store),
  )
  assert_true(
    physical_equal(
      local_file_store_target_identity(original).unwrap(),
      local_file_store_target_identity(profiled).unwrap(),
    ),
  )
  assert_eq(profiled.catalog, original.catalog)
  assert_eq(profiled.contracts, original.contracts)
  for declaration in [original, profiled] {
    let (byte_bound, _, _, _) = local_file_declaration_export_geometry(
      declaration, command,
    )
    let raw = local_file_declaration_export(declaration).unwrap()
    assert_true(@utf8.encode(raw).length() <= byte_bound)
    let quote = local_file_declaration_export_capacity(declaration).unwrap()
    assert_true(
      @execution.execution_capacity_execution_bytes(quote) >=
      @execution.execution_capacity_retained_bytes(quote),
    )
    guard @json.parse(raw) is Object(fields) else {
      fail("the Local export must keep its complete object")
    }
    assert_eq(fields.get("catalog"), Some(original.catalog.to_json()))
    assert_eq(fields.get("contracts"), Some(original.contracts.to_json()))
    assert_eq(fields.get("command_bodies"), Some([command].to_json()))
    let (schemas, capabilities) = row_declaration_evidence_members(declaration)
    assert_eq(fields.get("evidence_schemas"), Some(schemas.to_json()))
    assert_eq(fields.get("evidence_capabilities"), Some(capabilities.to_json()))
    assert_true(
      fields.get("views") is Some(Array(views)) && views.length() == 2,
    )
  }
}
