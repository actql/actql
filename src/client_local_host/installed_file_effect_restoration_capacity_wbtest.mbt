///|
test "protected File101 restoration fits the existing installed capacity" {
  // Independent census of the retained 101-row fixture. Keep one extra
  // node in both source counts for a key seen before its colon.
  let captured : @source.JsonSourceGeometry = {
    input_bytes: 1707871,
    input_utf16_units: 1707871,
    objects: 4794,
    arrays: 419,
    fields: 31830,
    quoted_tokens: 56253,
    quoted_raw_utf16_units: 1509926,
    longest_quoted_raw_utf16: 0,
    atoms: 0,
    longest_atom_utf16: 0,
    depth_upper: 11,
    node_upper: 34516,
  }
  let preview : @source.JsonSourceGeometry = {
    input_bytes: 259738,
    input_utf16_units: 259738,
    objects: 1014,
    arrays: 10,
    fields: 5100,
    quoted_tokens: 9174,
    quoted_raw_utf16_units: 229224,
    longest_quoted_raw_utf16: 0,
    atoms: 0,
    longest_atom_utf16: 0,
    depth_upper: 10,
    node_upper: 5307,
  }
  let material = @execution.execution_capacity(283111186L, 378825790L).unwrap()
  let limits = client_local_preparation_initial_limits(
    client_local_resource_policy(),
  ).unwrap()
  let legacy = @execution.add_execution_capacity(
    material,
    @execution.add_execution_capacity(
      installed_effect_contract_response_construction_capacity(
        captured.input_bytes,
        captured.node_upper,
        captured.depth_upper,
      ).unwrap(),
      installed_effect_contract_response_construction_capacity(
        preview.input_bytes,
        preview.node_upper,
        preview.depth_upper,
      ).unwrap(),
    ).unwrap(),
  ).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(legacy) >
    limits.execution_bytes,
  )
  let projected = installed_file_effect_restoration_capacity(
    material, captured, preview,
  ).unwrap()
  let capture = installed_file_effect_restoration_body_capacity(captured, false).unwrap()
  let review = installed_file_effect_restoration_body_capacity(preview, true).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(projected)
  let execution = @execution.execution_capacity_execution_bytes(projected)
  assert_eq(
    retained,
    @execution.execution_capacity_retained_bytes(material) +
    @execution.execution_capacity_retained_bytes(capture) +
    @execution.execution_capacity_retained_bytes(review),
  )
  for phase in [material, capture, review] {
    assert_true(
      execution >=
      retained +
      @execution.execution_capacity_execution_bytes(phase) -
      @execution.execution_capacity_retained_bytes(phase),
    )
  }
  assert_true(retained <= limits.retained_bytes)
  assert_true(
    execution <= limits.execution_bytes,
    msg="total " +
      execution.to_string() +
      " capture R/E " +
      @execution.execution_capacity_retained_bytes(capture).to_string() +
      "/" +
      @execution.execution_capacity_execution_bytes(capture).to_string() +
      " preview R/E " +
      @execution.execution_capacity_retained_bytes(review).to_string() +
      "/" +
      @execution.execution_capacity_execution_bytes(review).to_string(),
  )
  assert_true(
    installed_file_effect_restoration_capacity(
      material,
      { ..captured, fields: captured.node_upper, },
      preview,
    )
    is None,
  )
}
