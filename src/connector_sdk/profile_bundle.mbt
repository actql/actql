///|
pub(all) struct ProfileBundle[A, C, E] {
  bundle : CapabilityBundle[A, C, E]
  acquisition_profile : String?
}

///|
pub(all) enum ProfileBundleIssue {
  Registration(CapabilityRegistrationIssue)
  DuplicateProfile
  UnboundAcquisitionProfile
}

///|
pub struct InstalledAcquisitionProfiles[A] {
  implementations : CapabilityImplementations[A]
  profiles : Map[String, CapabilityRegistration]
}

///|
/// Profile versions name the acquisition role of an installed bundle. They
/// do not stand in for the bundle's registration or authorize an invocation.
pub fn[A, C, E] install_acquisition_profiles(
  declarations : Array[ProfileBundle[A, C, E]],
  max_entries : Int32,
  max_name_units : Int32,
) -> Result[InstalledAcquisitionProfiles[A], ProfileBundleIssue] {
  let indices : Map[String, Int32] = Map([])
  // Validate all profile declarations before the bootstrap factories can run.
  for index, declaration in declarations {
    match declaration.acquisition_profile {
      Some(version) if declaration.bundle.acquisition is Some(_) &&
        !version.is_empty() => {
        if indices.contains(version) {
          return Err(DuplicateProfile)
        }
        indices[version] = index
      }
      None if declaration.bundle.acquisition is None => ()
      _ => return Err(UnboundAcquisitionProfile)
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
      return Err(UnboundAcquisitionProfile)
    }
    profiles[version] = registration
  }
  Ok({
    implementations: installed_acquisition_implementations(installed),
    profiles,
  })
}

///|
pub fn[A] InstalledAcquisitionProfiles::select(
  self : Self[A],
  version : String,
) -> A? {
  self.profiles
  .get(version)
  .bind(registration => {
    capability_implementation(self.implementations, registration)
  })
}
