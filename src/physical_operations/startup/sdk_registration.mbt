///|
/// Startup registration facts from a frozen route. Task binding is checked
/// separately against the adopted Project and its current Account.
pub(all) struct StartupRegisteredSdkRoute {
  selector : String
  operation : String
  adapter : String
  model : String
}

///|
pub fn registered_sdk_name_valid(name : String) -> Bool {
  name.length() >= 1 && name.length() <= 256
}

///|
pub fn insert_registered_sdk_name(
  names : Map[String, Bool],
  name : String,
) -> Bool {
  guard registered_sdk_name_valid(name) && !names.contains(name) else {
    return false
  }
  names[name] = true
  true
}

///|
fn registered_sdk_support_value_valid(value : String) -> Bool {
  match value {
    "supported" | "experimental" | "unsupported" | "unavailable" => true
    _ => false
  }
}

///|
const MaxStartupSdkRoutes = 64

///|
/// Bound the entire installation before the Host walks frozen route DATA.
/// Reused selections consume the same space as newly inspected selections.
pub fn startup_registered_sdk_route_budget(
  registrations : Int32,
  used_routes : Int32,
) -> Int32 {
  guard registrations > 0 &&
    registrations <= 64 &&
    used_routes >= 0 &&
    used_routes < MaxStartupSdkRoutes else {
    return 0
  }
  MaxStartupSdkRoutes - used_routes
}

///|
pub fn validate_startup_registered_sdk_routes(
  default_selector : String,
  routes : FixedArray[StartupRegisteredSdkRoute],
) -> Bool {
  guard routes.length() <= startup_registered_sdk_route_budget(1, 0) else {
    return false
  }
  let selectors : Map[String, Bool] = Map([])
  for route in routes {
    guard insert_registered_sdk_name(selectors, route.selector) &&
      route.operation == "structured_generate" &&
      registered_sdk_support_value_valid(route.adapter) &&
      registered_sdk_support_value_valid(route.model) else {
      return false
    }
  }
  selectors.contains(default_selector)
}

///|
pub(all) struct StartupSdkRegistration {
  provider : String
  adapter : String
  images : Bool
}

///|
/// Validate each registration before borrowing the next frozen descriptor.
/// Closure identity belongs to the loader. Only the first occurrence of an
/// external adapter spends the image and dependency budgets.
pub fn admit_startup_sdk_installation(
  count : Int32,
  bundled : String,
  read : (Int32) -> StartupSdkRegistration,
  routes : (Int32, Int32) -> Int32,
  same_images : (Int32, Int32) -> Bool,
  inspect_images : (Int32) -> Bool,
) -> Bool {
  guard startup_registered_sdk_route_budget(count, 0) > 0 else { return false }
  let providers : Map[String, Bool] = Map([])
  let closures : Map[String, Int32] = Map([])
  let mut used = 0
  for index in 0..<count {
    let registration = read(index)
    guard insert_registered_sdk_name(providers, registration.provider) else {
      return false
    }
    let remaining = startup_registered_sdk_route_budget(count, used)
    guard remaining > 0 else { return false }
    let selected = routes(index, remaining)
    guard selected > 0 && selected <= remaining else { return false }
    used += selected
    let adapter = registration.adapter
    if adapter == bundled {
      guard !registration.images else { return false }
    } else {
      guard registration.images else { return false }
      match closures.get(adapter) {
        None => {
          guard inspect_images(index) else { return false }
          closures[adapter] = index
        }
        Some(first) => {
          guard same_images(first, index) else { return false }
        }
      }
    }
  }
  true
}

///|
pub(all) struct StartupLockedDependency {
  name : String
  target : Int32
}

///|
pub(all) struct StartupLockedPackage {
  name : String
  version : String
  required : FixedArray[String]
  optional : (String) -> Bool
  optional_peer : (String) -> Bool
  dependencies : FixedArray[StartupLockedDependency]
}

///|
pub(all) struct StartupLockSlot {
  name : String?
  version : () -> String
}

///|
/// Check the admitted external image graph against the slots in its captured
/// npm lock. Node supplies package facts from the installed manifests.
pub fn validate_startup_sdk_lock(
  lock_version : Int32,
  package_count : Int32,
  package_facts : (Int32) -> StartupLockedPackage,
  has_slot : (String) -> Bool,
  read_slot : (String) -> StartupLockSlot,
) -> Bool {
  guard lock_version == 3 && package_count > 0 else { return false }
  let checked : Map[String, Int32] = Map([])
  fn verify(index : Int32, slot : String) -> Bool {
    if checked.get(slot) is Some(prior) {
      return prior == index
    }
    guard index >= 0 &&
      index < package_count &&
      checked.length() < package_count else {
      return false
    }
    checked[slot] = index
    let selected = package_facts(index)
    let record = read_slot(slot)
    guard record.name.map_or(slot != "", name => name == selected.name) &&
      (record.version)() == selected.version else {
      return false
    }
    let names : Set[String] = Set([])
    let required : Set[String] = Set([])
    for name in selected.required {
      guard (selected.optional)(name) ||
        (selected.optional_peer)(name) ||
        selected.dependencies.iter().any(edge => edge.name == name) else {
        return false
      }
      required.insert(name)
    }
    for edge in selected.dependencies {
      guard !names.contains(edge.name) &&
        (required.contains(edge.name) || (selected.optional)(edge.name)) else {
        return false
      }
      names.insert(edge.name)
      guard startup_sdk_dependency_slot(slot, edge.name, has_slot)
        is Some(target) &&
        verify(edge.target, target) else {
        return false
      }
    }
    true
  }
  verify(0, "")
}

///|
fn startup_sdk_dependency_slot(
  importer : String,
  dependency : String,
  has_slot : (String) -> Bool,
) -> String? {
  for parent = importer {
    let target = if parent == "" {
      "node_modules/" + dependency
    } else {
      parent + "/node_modules/" + dependency
    }
    if has_slot(target) {
      break Some(target)
    }
    if parent == "" {
      break None
    }
    continue parent
      .rev_find("/node_modules/")
      .map_or("", offset => parent[:offset].to_owned())
  }
}
