///|
/// Preserve the original installed Salesforce declaration while selecting the
/// existing provider-neutral Row Source lifecycle. No raw projection wire or
/// replacement Catalog is accepted at this bridge.
#export_name("clientProgramSalesforceRowDeclaration")
pub fn client_program_salesforce_row_declaration(
  declaration : @salesforce_host.InstalledSalesforceDeclaration,
) -> Result[
  @client_row_source_host.RowDeclaration,
  @salesforce_host.InstalledSalesforceIssue,
] {
  @salesforce_host.installed_salesforce_row_declaration(declaration)
}

///|
#export_name("clientProgramSalesforceMockObservationMatches")
pub fn client_program_salesforce_mock_observation_matches(
  observation : @salesforce_catalog.CatalogObservation,
  expected : String,
) -> Bool {
  @salesforce_catalog.catalog_observation_identity(observation) == expected
}

///|
/// Private Node bridge for the same whole-input acquisition. The Query bridge
/// retains its separate typed requirement and exact prefilter semantics.
#export_name("clientProgramRecheckSalesforceInputProjection")
pub fn client_program_recheck_salesforce_input_projection(
  declaration : @salesforce_host.InstalledSalesforceDeclaration,
  acquisition : @client_row_source_host.RowInputAcquisition,
  current : @salesforce_catalog.CatalogObservation,
  max_soql_bytes : Int32,
) -> Result[
  @salesforce_catalog.ReadProjection,
  @salesforce_host.InstalledSalesforceIssue,
] {
  @salesforce_host.recheck_installed_salesforce_input_projection(
    declaration, acquisition, current, max_soql_bytes,
  )
}
