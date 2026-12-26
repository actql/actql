///|
test "GCS member lookup reserves exact control and identifier geometry before selection" {
  let seen = []
  let reserve : GcsEffectOriginalFunding = (r, e) => {
    seen.push((r, e))
    e <= 10566L
  }
  // Two members with three connector units require 308 headers, 412 slots,
  // 228 words and 259 owned UTF-16 units. The returned fields are borrowed.
  assert_true(gcs_effect_fund_catalog_selection(Some(reserve), 2, 3))
  assert_false(gcs_effect_fund_catalog_selection(Some(reserve), 2, 4))
  assert_eq(seen, [(0L, 10566L), (0L, 10592L)])
}

///|
test "GCS registry funding retains its output floor and declines invalid dimensions before reservation" {
  let seen = []
  let reserve : GcsEffectOriginalFunding = (r, e) => {
    seen.push((r, e))
    e <= 82L
  }
  let output : @environment.RegistryConstructionExtent = {
    record_headers: 1L,
    reference_slots: 3L,
    scalar_words: 2L,
    owned_utf16_units: 5L,
    owned_wire_bytes: 8L,
  }
  for (wire, allowed) in [(0L, true), (16L, true), (17L, false), (-1L, false)] {
    assert_eq(
      gcs_effect_fund_environment_phase(
        Some(reserve),
        Some(output),
        Some({ ..output, owned_wire_bytes: wire, }),
      ),
      allowed,
    )
  }
  assert_false(
    gcs_effect_fund_environment_phase(Some(reserve), None, Some(output)),
  )
  assert_eq(seen, [(74L, 74L), (74L, 82L), (74L, 83L)])
}

///|
test "GCS DELETE borrows the selector and keeps restoration at the target peak" {
  let quote = phase => {
    object_delete_construction_capacity(phase, 64, 12, 5, 16, 17, 128).unwrap()
  }
  // A document and its 36-node envelope must fit the same writer.
  assert_true(
    object_delete_construction_capacity(
      "target", 2147483647, 2147483647, 1, 2, 1, 1,
    )
    is None,
  )
  let request = quote("request")
  assert_eq(@execution.execution_capacity_retained_bytes(request), 398L)
  assert_eq(@execution.execution_capacity_execution_bytes(request), 1804L)
  let target = quote("target")
  let restore = quote("restore")
  // Conditional envelope and 16 metadata entries, 388 owned text units.
  assert_eq(@execution.execution_capacity_retained_bytes(target), 6792L)
  assert_eq(@execution.execution_capacity_retained_bytes(restore), 6792L)
  assert_eq(
    @execution.execution_capacity_execution_bytes(target),
    @execution.execution_capacity_execution_bytes(restore),
  )
  assert_true(
    object_delete_construction_capacity("target", 64, 12, 5, 17, 17, 128)
    is None,
  )
  assert_true(
    object_delete_construction_capacity("restore", -1, 12, 5, 16, 17, 128)
    is None,
  )
}
