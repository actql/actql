///|
test "adopted GCS Sites reuse the provisional declaration workspace" {
  let scope : GcsSourceScope = {
    connector: "storage",
    project: "fixture-project",
    bucket: "actql-fixture",
    prefix: "test/e\u0301/",
    media_type: "application/pdf",
  }
  let limits : GcsSourceReadLimits = {
    listing_items: 3,
    examined_items: 9,
    pages: 4,
    attempts: 4,
    listing_bytes: 32768,
    duration_ms: Some(10000L),
    path_bytes: 1024,
    page_bytes: 8192,
  }
  let read_limit = 384L * 1048576L
  let live = Ref(0L)
  let peak = Ref(0L)
  let fund = (retained, execution) => {
    if live.val + retained > read_limit || live.val + execution > read_limit {
      return false
    }
    peak.val = Int64::max(peak.val, live.val + execution)
    live.val += retained
    true
  }
  let selected = gcs_restore_declared_read_catalog(scope, limits, true, fund).unwrap()
  assert_eq(
    selected.catalog_cid,
    "sha256:d16a7f74af76e51f2bed4b5e624d5429d66a4d88632b015808b3d8dc0e64ee86",
  )
  let retention = live.val
  let execution = peak.val
  let reserve = (retained, work) => {
    gcs_restore_declared_read_catalog(scope, limits, true, (r, e) => {
      r <= retained && e <= work
    })
  }
  assert_eq(
    reserve(retention, execution).unwrap().catalog_cid,
    selected.catalog_cid,
  )
  assert_true(reserve(retention - 1L, execution) is None)
  assert_true(reserve(retention, execution - 1L) is None)
  for index in 1..<129 {
    guard gcs_restore_declared_read_catalog(
        { ..scope, connector: "storage-\{index}", },
        limits,
        true,
        fund,
      )
      is Some(_) else {
      fail("The original Read ran out of workspace at Site \{index}")
    }
  }
  assert_true(
    gcs_restore_declared_read_catalog(scope, limits, true, (_, execution) => {
      execution <= 1L
    })
    is None,
  )
  assert_true(
    gcs_restore_declared_read_catalog(scope, limits, true, (retained, _) => {
      retained == 0L
    })
    is None,
  )
}
