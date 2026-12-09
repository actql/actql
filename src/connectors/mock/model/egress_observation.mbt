///|
/// Observe the live typed-answer implementation at the checked Task's region.
/// The common admission combines this observation with the upstream Source policies.
pub fn observe_model_egress(
  profile : @environment.ModelMockProfile,
  region : String,
) -> @host.ClientInferEgressObservation? {
  if !@environment.model_mock_profile_current(profile) {
    return None
  }
  Some({
    classification: @environment.Public,
    region,
    provider_retention: false,
    training_use: false,
  })
}
