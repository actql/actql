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

///|
#export_name("admit_startup_sdk_installation")
pub fn admit_startup_sdk_installation(
  count : Int32,
  bundled : String,
  read : (Int32) -> @startup.StartupSdkRegistration,
  routes : (Int32, Int32) -> Int32,
  same_images : (Int32, Int32) -> Bool,
  inspect_images : (Int32) -> Bool,
) -> Bool {
  @startup.admit_startup_sdk_installation(
    count, bundled, read, routes, same_images, inspect_images,
  )
}
