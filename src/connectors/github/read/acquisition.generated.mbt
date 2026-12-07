// Generated from the connector-bundle.json Source declaration.

///|
pub const ACQUISITION_PROFILE : String = "actql-installed-github-source/0.1"

///|
pub const ACQUISITION_REVISION : String = "github/0.1"

///|
pub let acquisition_response_headers : Array[String] = [
  "link", "retry-after", "x-ratelimit-limit", "x-ratelimit-remaining", "x-ratelimit-reset",
  "x-ratelimit-resource",
]

///|
pub fn[A] acquisition_bundle(
  prepare : (@connector.CapabilityRegistry, @connector.CapabilityRegistration) -> A,
) -> @connector.ProfileBundle[A, Unit, Unit] {
  {
    bundle: {
      name: "github",
      acquisition: Some(prepare),
      fixed_compute: None,
      effect: None,
    },
    acquisition_profile: Some(ACQUISITION_PROFILE),
    effect_profile: None,
  }
}
