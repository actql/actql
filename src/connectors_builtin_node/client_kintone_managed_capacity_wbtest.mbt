///|
test "Kintone metadata identity is funded in original initialization before caching" {
  let base = @client_local_host.installed_source_child_grant_construction_capacity().unwrap()
  let short = client_program_kintone_metadata_identity_capacity(
    base, 128, 7, 2, 25,
  ).unwrap()
  let longer = client_program_kintone_metadata_identity_capacity(
    base, 129, 7, 2, 25,
  ).unwrap()
  // One extra authored unit has at most six escaped units, four simultaneous
  // UTF16 copies and three UTF8 bytes per output unit: 6*(4*2+3)=66.
  assert_eq(
    @execution.execution_capacity_retained_bytes(longer) -
    @execution.execution_capacity_retained_bytes(short),
    66L,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(longer) -
    @execution.execution_capacity_execution_bytes(short),
    66L,
  )
  assert_true(
    client_program_kintone_metadata_identity_capacity(base, -1, 7, 2, 25)
    is None,
  )
}
