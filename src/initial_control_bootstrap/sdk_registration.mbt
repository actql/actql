///|
#export_name("validate_startup_registered_sdk_routes")
pub fn validate_startup_registered_sdk_routes(
  default_selector : String,
  routes : FixedArray[@startup.StartupRegisteredSdkRoute],
) -> Bool {
  @startup.validate_startup_registered_sdk_routes(default_selector, routes)
}
