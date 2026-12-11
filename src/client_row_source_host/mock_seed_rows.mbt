///|
/// The driver supplies the connection and resource from its bound Source.
/// The selected rows keep the original JSON tokens and are admitted by the
/// same RowRun that validates a provider page against its declared schema.
pub fn project_mock_seed_rows(
  snapshot : Bytes,
  connection : String,
  resource : String,
  limits : RowPageLimits,
) -> Result[RowSourceProjectedJsonPage, RowSourceJsonPageIssue] {
  if connection.is_empty() || resource.is_empty() {
    return Err(InvalidItems)
  }
  project_row_source_typed_json_page(
    snapshot,
    [connection, resource],
    false,
    [],
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
    limits.max_rows,
    0,
  )
}
