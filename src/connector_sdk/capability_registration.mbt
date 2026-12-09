///|
/// Host-selected module capabilities, not source permission or semantic proof.
/// One module can provide Acquisition, fixed-input Compute, and Effect
/// independently. Registration is not authority to use an external resource.
pub(all) struct CapabilityDescription {
  name : String
  acquisition : Bool
  fixed_compute : Bool
  effect : Bool
}

///|
pub(all) enum CapabilityRegistrationIssue {
  InvalidLimits
  EntryLimit
  NameLimit
  EmptyName(Int32)
  NoCapabilities(Int32)
  DuplicateName(Int32)
}

///|
struct CapabilityRegistry {
  owner : CapabilityRegistryOwner
  entries : Array[CapabilityRegistration]
}

///|
priv struct CapabilityRegistryOwner {
  mut live : Bool
}

///|
struct CapabilityRegistration {
  owner : CapabilityRegistryOwner
  position : Int32
  description : CapabilityDescription
}

///|
/// Pure, bounded Host setup. Entries and descriptions are snapshotted. The name
/// is the Host-assigned stable registration key used to resolve equal physical
/// costs; it is not a canonical Plan, value, or acquisition identity.
pub fn prepare_capability_registry(
  descriptions : Array[CapabilityDescription],
  max_entries : Int32,
  max_name_units : Int32,
) -> Result[CapabilityRegistry, CapabilityRegistrationIssue] {
  if max_entries < 0 || max_name_units < 0 {
    return Err(InvalidLimits)
  }
  if descriptions.length() > max_entries {
    return Err(EntryLimit)
  }
  let registry : CapabilityRegistry = { owner: { live: true, }, entries: [], }
  let names : Map[String, Bool] = Map([])
  let mut remaining = max_name_units
  for index, description in descriptions {
    if description.name.is_empty() {
      return Err(EmptyName(index))
    }
    if description.name.length() > remaining {
      return Err(NameLimit)
    }
    remaining -= description.name.length()
    if !description.acquisition &&
      !description.fixed_compute &&
      !description.effect {
      return Err(NoCapabilities(index))
    }
    if names.contains(description.name) {
      return Err(DuplicateName(index))
    }
    names[description.name] = true
    registry.entries.push({
      owner: registry.owner,
      position: index,
      description,
    })
  }
  Ok(registry)
}

///|
pub fn capability_registration_at(
  registry : CapabilityRegistry,
  index : Int32,
) -> CapabilityRegistration? {
  if registry.owner.live {
    registry.entries.get(index)
  } else {
    None
  }
}

///|
/// Borrow the exact live registration for this registry's stable key.
pub fn capability_registration_for_key(
  registry : CapabilityRegistry,
  key : String,
) -> CapabilityRegistration? {
  if !registry.owner.live {
    return None
  }
  for registration in registry.entries {
    if capability_registration_selection_key(registration) == key {
      return Some(registration)
    }
  }
  None
}

///|
pub fn capability_description(
  value : CapabilityRegistration,
) -> CapabilityDescription {
  value.description
}

///|
/// Stable Host-assigned key for registration-order-independent physical choice.
/// It never grants authority and must not be used as a semantic or content ID.
pub fn capability_registration_selection_key(
  value : CapabilityRegistration,
) -> String {
  value.description.name
}

///|
pub fn capability_registration_available(
  value : CapabilityRegistration,
) -> Bool {
  value.owner.live
}

///|
pub fn capability_registration_matches(
  value : CapabilityRegistration,
  registry : CapabilityRegistry,
) -> Bool {
  registry.owner.live && physical_equal(value.owner, registry.owner)
}

///|
/// Disable future proposals/dispatch recovery without touching completed outputs.
pub fn close_capability_registry(registry : CapabilityRegistry) -> Unit {
  registry.owner.live = false
}
