///|
test "Local declaration refuses each exact construction phase before moving to the next" {
  let limits : LocalFileSourceDeclarationLimits = {
    max_files: 1000,
    max_entries: 10000,
    max_pages: 64,
    max_attempts: 64,
    max_listing_bytes: 16777216,
    max_duration_ms: 30000,
    max_path_bytes: 4096,
    max_page_bytes: 1048576,
  }
  let root = "/fixture/café"
  let name = "destination"
  let peaks : Array[Int64] = []
  let original = issue_local_file_source_declaration(
    name,
    root,
    false,
    limits,
    before_construction=Some(peak => {
      peaks.push(peak)
      Ok(())
    }),
  ).unwrap()
  assert_eq(peaks.length(), 2)
  assert_true(peaks[0] > 0L && peaks[1] > 0L)
  // The issued declaration keeps the same exact carrier facts and Catalog.
  let (uncharged, scope, version) = issue_local_file_source_declaration(
    name, root, false, limits,
  ).unwrap()
  assert_eq(original.0.catalog, uncharged.catalog)
  assert_eq(original.1, scope)
  assert_eq(original.2, version)
  for refused_phase in 0..<peaks.length() {
    let mut called = 0
    let refused = issue_local_file_source_declaration(
      name,
      root,
      false,
      limits,
      before_construction=Some(peak => {
        let allowance = peaks[called] -
          (if called == refused_phase { 1L } else { 0L })
        called += 1
        if peak <= allowance {
          Ok(())
        } else {
          Err(ForeignDeclaration)
        }
      }),
    )
    assert_true(refused is Err(ForeignDeclaration))
    assert_eq(called, refused_phase + 1)
  }

  let csv = project_local_csv_relation_view(
    "small",
    ["id", "name"],
    [true, false],
    ["id"],
  ).unwrap()
  let combined_peaks : Array[Int64] = []
  let combined = issue_local_file_source_declaration(
    name,
    root,
    false,
    limits,
    csv_views=[csv],
    before_construction=Some(peak => {
      combined_peaks.push(peak)
      Ok(())
    }),
  ).unwrap()
  assert_eq(combined_peaks.length(), 2)
  assert_true(combined_peaks[0] > peaks[0] && combined_peaks[1] > peaks[1])
  assert_eq(combined.1, original.1)
  assert_eq(combined.2, original.2)
  assert_eq(combined.0.views.length(), 3)
  let caller_views = [csv]
  assert_eq(
    local_file_source_specification_construction_capacity(
      name,
      root,
      limits,
      caller_views.length(),
    ).unwrap(),
    combined_peaks[0],
  )
  let prepared = prepare_local_file_source_declaration(
    name, root, false, limits, caller_views,
  ).unwrap()
  assert_eq(prepared.construction_capacity().unwrap(), combined_peaks[1])
  // The second callback must measure the same held views used by the issuer,
  // even if a caller retaining the original input vector replaces its slot.
  caller_views[0] = { ..csv, resource: "different", }
  assert_eq(prepared.construction_capacity().unwrap(), combined_peaks[1])
  let split = prepared.issue().unwrap()
  assert_eq(split.0.catalog, combined.0.catalog)
  assert_eq(split.0.catalog_cid, combined.0.catalog_cid)
  assert_eq(split.0.contracts, combined.0.contracts)
  assert_eq(split.0.view_bodies, combined.0.view_bodies)
  assert_eq(
    local_file_store_declaration_wires(split.0),
    local_file_store_declaration_wires(combined.0),
  )
  assert_eq(split.1, combined.1)
  assert_eq(split.2, combined.2)
  for retained in original.0.views {
    let preserved = combined.0.views
      .iter()
      .find_first(view => view.resource == retained.resource)
      .unwrap()
    assert_eq(preserved.view_cid, retained.view_cid)
    assert_eq(preserved.source_ref, retained.source_ref)
  }
  let record = combined.0.views
    .iter()
    .find_first(view => view.resource == "small")
    .unwrap()
  assert_eq(record.fields.length(), 2)
  assert_eq(record.source_ref, "connector://destination/small#records")
  assert_true(combined.0.catalog_cid != original.0.catalog_cid)
  let (command, mapping, identity) = local_file_store_declaration_wires(
    combined.0,
  ).unwrap()
  let (original_command, original_mapping, original_identity) = local_file_store_declaration_wires(
    original.0,
  ).unwrap()
  assert_eq(command, original_command)
  assert_eq(identity, original_identity)
  assert_true(mapping != original_mapping)
  let current_binding = @json.parse(mapping)
  let previous_binding = @json.parse(original_mapping)
  assert_true(
    current_binding is Object(fields) &&
    fields.get("store_command") is Some(Object(config)) &&
    config.get("catalog_cid") == Some(Json::string(combined.0.catalog_cid)),
  )
  assert_true(
    previous_binding is Object(fields) &&
    fields.get("store_command") is Some(Object(config)) &&
    config.get("catalog_cid") == Some(Json::string(original.0.catalog_cid)),
  )
  for refused_phase in 0..<combined_peaks.length() {
    let mut called = 0
    let mut original_peaks = true
    let refused = issue_local_file_source_declaration(
      name,
      root,
      false,
      limits,
      csv_views=[csv],
      before_construction=Some(peak => {
        original_peaks = original_peaks && peak == combined_peaks[called]
        called += 1
        if called == refused_phase + 1 {
          Err(ForeignDeclaration)
        } else {
          Ok(())
        }
      }),
    )
    assert_true(refused is Err(ForeignDeclaration))
    assert_true(original_peaks)
    assert_eq(called, refused_phase + 1)
  }
  assert_true(
    issue_local_file_source_declaration(name, root, false, limits, csv_views=[
      csv, csv,
    ])
    is Err(_),
  )
  assert_true(
    issue_local_file_source_declaration(name, root, false, limits, csv_views=[
      { ..csv, resource: "files", },
    ])
    is Err(InvalidSpecification),
  )
}
