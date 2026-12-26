///|
#export_name("hostObservationProfile")
pub fn host_observation_profile(
  resources : FixedArray[String],
) -> @policy.HostObservationProfile {
  @policy.host_observation_profile(resources)
}
