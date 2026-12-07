///|
pub(all) struct ProfileBundle[A, C, E] {
  bundle : CapabilityBundle[A, C, E]
  acquisition_profile : String?
  effect_profile : String?
}

///|
pub(all) enum ProfileBundleIssue {
  Registration(CapabilityRegistrationIssue)
  DuplicateProfile
  UnboundAcquisitionProfile
  UnboundEffectProfile
}

///|
pub struct InstalledCapabilityProfiles[I] {
  implementations : CapabilityImplementations[I]
  profiles : Map[String, CapabilityRegistration]
}

///|
pub type InstalledAcquisitionProfiles[A] = InstalledCapabilityProfiles[A]

///|
pub type InstalledEffectProfiles[E] = InstalledCapabilityProfiles[E]

///|
fn[A, C, E] install_profiled_bundles(
  declarations : Array[ProfileBundle[A, C, E]],
  max_entries : Int32,
  max_name_units : Int32,
  profile_of : (ProfileBundle[A, C, E]) -> String?,
  provides : (CapabilityBundle[A, C, E]) -> Bool,
  unbound : ProfileBundleIssue,
) -> Result[
  (InstalledBundles[A, C, E], Map[String, CapabilityRegistration]),
  ProfileBundleIssue,
] {
  let indices : Map[String, Int32] = Map([])
  // Validate all profile declarations before the bootstrap factories can run.
  for index, declaration in declarations {
    let bound = provides(declaration.bundle)
    match profile_of(declaration) {
      Some(version) if bound && !version.is_empty() => {
        if indices.contains(version) {
          return Err(DuplicateProfile)
        }
        indices[version] = index
      }
      None if !bound => ()
      _ => return Err(unbound)
    }
  }
  let installed = match
    install_bundles(
      declarations.map(declaration => declaration.bundle),
      max_entries,
      max_name_units,
    ) {
    Ok(installed) => installed
    Err(issue) => return Err(Registration(issue))
  }
  let registry = installed_bundle_registry(installed)
  let profiles = Map([])
  for version, index in indices {
    guard capability_registration_at(registry, index) is Some(registration) else {
      return Err(unbound)
    }
    profiles[version] = registration
  }
  Ok((installed, profiles))
}

///|
/// Profile versions select one named role. A version does not grant authority
/// or replace the registration under which its implementation was installed.
pub fn[A, C, E] install_acquisition_profiles(
  declarations : Array[ProfileBundle[A, C, E]],
  max_entries : Int32,
  max_name_units : Int32,
) -> Result[InstalledAcquisitionProfiles[A], ProfileBundleIssue] {
  install_profiled_bundles(
    declarations,
    max_entries,
    max_name_units,
    declaration => declaration.acquisition_profile,
    bundle => bundle.acquisition is Some(_),
    UnboundAcquisitionProfile,
  ).map(pair => {
    implementations: installed_acquisition_implementations(pair.0),
    profiles: pair.1,
  })
}

///|
pub fn[A, C, E] install_effect_profiles(
  declarations : Array[ProfileBundle[A, C, E]],
  max_entries : Int32,
  max_name_units : Int32,
) -> Result[InstalledEffectProfiles[E], ProfileBundleIssue] {
  install_profiled_bundles(
    declarations,
    max_entries,
    max_name_units,
    declaration => declaration.effect_profile,
    bundle => bundle.effect is Some(_),
    UnboundEffectProfile,
  ).map(pair => {
    implementations: installed_effect_implementations(pair.0),
    profiles: pair.1,
  })
}

///|
pub fn[I] InstalledCapabilityProfiles::select(
  self : Self[I],
  version : String,
) -> I? {
  self.profiles
  .get(version)
  .bind(registration => {
    capability_implementation(self.implementations, registration)
  })
}
