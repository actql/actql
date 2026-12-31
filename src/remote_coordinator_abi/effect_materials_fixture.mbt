///|
/// The Resident fixture borrows its already admitted Effect and Run to issue
/// the envelope that the real Site receives. Only the test bundle exports it.
#export_name("residentFixtureIssuePreparedEffectRunMaterials")
pub fn resident_fixture_issue_prepared_effect_run_materials(
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
) -> Result[String, @host.ClientEffectRunMaterialsIssue] {
  @host.issue_prepared_client_effect_run_materials(allowed, definition, before_body=(
    _,
    _,
    _,
    _,
  ) => true)
}
