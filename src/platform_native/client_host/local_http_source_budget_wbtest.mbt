///|
test "installed HTTP Source budgets come from the adopted profile" {
  let cases = [
    (
      @http_sources.PageAndRequestLimits,
      "",
      ",\"maxRows\":3,\"maxPages\":2,\"maxRequests\":5,\"perPage\":4",
      (3, 2, 5, 3, 16384L, 100),
    ),
    (
      @http_sources.CollectionWithDetails,
      "",
      ",\"maxRows\":3",
      (3, 1, 1, 3, 8192L, 100),
    ),
    (
      @http_sources.CollectionWithDetails,
      ",\"resource\":\"threads\"",
      ",\"maxThreads\":3,\"maxPages\":2,\"maxTotalResponseBytes\":49152",
      (3, 2, 5, 1, 49152L, 100),
    ),
    (
      @http_sources.TypedPagesWithMetadata,
      "",
      ",\"maxRows\":3,\"maxPages\":2,\"maxRequests\":5,\"perPage\":2,\"maxColumns\":102",
      (3, 2, 5, 2, 40960L, 102),
    ),
    (
      @http_sources.TypedPagesWithMetadata,
      "",
      ",\"maxRows\":3,\"maxPages\":2,\"maxRequests\":300000,\"perPage\":2,\"maxColumns\":8,\"maxRequestBytes\":4096",
      (3, 2, 300000, 2, 2457600000L, 8),
    ),
    (
      @http_sources.PageAndTotalLimits,
      "",
      ",\"maxTotalRows\":9,\"maxRows\":3,\"pageSize\":2,\"maxPages\":4,\"maxTotalResponseBytes\":32768",
      (9, 4, 4, 2, 32768L, 100),
    ),
  ]
  for (layout, selector, extra, expected) in cases {
    let wire =
      $| {"limits":{"maxResponseBytes":8192,"maxNodes":2000,"maxDepth":20\{extra}}\{selector}}
    let profile = native_local_operator_settings_cursor(None, wire)
    let limits = @decode.lookup_original_field(profile, "limits").unwrap()
    let actual = admit_native_local_http_source_budget(profile, limits, layout).unwrap()
    assert_eq(
      (
        actual.bounds.max_rows,
        actual.bounds.max_pages,
        actual.bounds.max_responses,
        actual.bounds.page.max_rows,
        actual.bounds.transfer_bytes,
        actual.input.wire.max_columns,
      ),
      expected,
      msg=extra,
    )
  }
}
