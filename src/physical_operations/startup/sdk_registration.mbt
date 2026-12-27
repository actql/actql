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
pub fn insert_registered_sdk_selector(
  selectors : Map[String, Bool],
  selector : String,
) -> Bool {
  guard selector.length() >= 1 &&
    selector.length() <= 256 &&
    !selectors.contains(selector) else {
    return false
  }
  selectors[selector] = true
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
    guard insert_registered_sdk_selector(selectors, route.selector) &&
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
    let id = registration.provider
    guard id.length() > 0 && id.length() <= 256 && !providers.contains(id) else {
      return false
    }
    providers[id] = true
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
