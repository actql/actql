///|
/// Checkout fixtures compare authored bytes with the portable Catalog issuer.
/// Only independent DATA leaves this test package. No Host or Row handle can
/// be returned, installed or used to authorize an acquisition.
#export_name("fixtureCatalogData")
pub fn fixture_catalog_data(
  connector_id : String,
  registration : String,
  revision : String,
  views : String,
  expected : String?,
) -> Result[String, @rows.RowHostIssue] {
  @rows.restore_relation_row_declaration(
    connector_id, registration, revision, views, expected,
  ).map(@rows.row_declaration_original_json)
}
