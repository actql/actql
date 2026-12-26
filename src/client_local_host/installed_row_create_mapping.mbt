///|
pub using @row_source_host {
  type RowMapping,
  type RowMappingSource,
  row_declaration_evidence_members,
}

///|
/// Quote and prepare the original create-from-result Mapping with the same
/// installed representation and row contracts as the common Source Host.
pub fn prepare_installed_row_create_mapping(
  declaration : RowDeclaration,
  writes : String,
  resource : String,
  sources : Array[RowMappingSource],
  fund : (Int64, Int64) -> Bool,
) -> Result[RowMapping, InstalledHttpSourceInstallationIssue] {
  let source_wire = Json::array(
    sources.map(source => {
      "target": Json(source.target),
      "field": Json(source.field),
      "null_behavior": Json(source.null_behavior),
    }),
  ).stringify()
  guard @row_source_host.row_update_mapping_construction_capacity(
      declaration, writes, resource, source_wire,
    )
    is Some(quote) &&
    fund(quote.retained_bytes, quote.execution_bytes) else {
    return Err(Limits)
  }
  @row_source_host.prepare_row_mapping(declaration, writes, resource, sources).map_err(_ => {
      Profile
    },
  )
}
