///|
// Canonical material only. Exact authority and successful retained measurements
// are checked by the issuer, not inferred from any of these strings/documents.
fn build_native_records(
  authority : DuckDBNativeAuthority,
  measurement : DuckDBNativeMeasurement,
  limits : @planning.QueryMaterialLimits,
) -> Result[DuckDBNativeRecords, DuckDBEvidenceIssue] {
  let receipts = measurement.receipts
  let role = @duckdb.NativeResult
  let (rows_cid, bytes, _, rows) = @duckdb.native_receipt_digest(receipts, role)
  @planning.build_native_query_record_artifacts(
    authority.issuer.requirement,
    { rows_cid, bytes, rows, },
    @duckdb.native_receipt_field_count(receipts, role),
    index => @duckdb.native_receipt_field(receipts, role, index).unwrap(),
    authority.issuer.name,
    authority.number,
    limits,
  )
  .map(artifacts => { authority, measurement, artifacts, })
  .map_err(issue => {
    match issue {
      @planning.InvalidLimits => InvalidLimits
      @planning.InvalidRetainedLayout => InvalidRetainedLayout
      @planning.FieldLimit => FieldLimit
      @planning.WorkLimit => WorkLimit
      @planning.ForeignMaterial => ForeignRecords
      @planning.Encoding(cause) => Encoding(cause)
    }
  })
}
