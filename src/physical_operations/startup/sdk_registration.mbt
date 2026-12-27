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
