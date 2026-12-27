///|
#export_name("startup_registered_sdk_route_budget")
pub fn startup_registered_sdk_route_budget(
  registrations : Int32,
  used_routes : Int32,
) -> Int32 {
  @startup.startup_registered_sdk_route_budget(registrations, used_routes)
}

///|
#export_name("validate_startup_registered_sdk_routes")
pub fn validate_startup_registered_sdk_routes(
  default_selector : String,
  routes : FixedArray[@startup.StartupRegisteredSdkRoute],
) -> Bool {
  @startup.validate_startup_registered_sdk_routes(default_selector, routes)
}
