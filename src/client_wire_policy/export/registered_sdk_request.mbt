///|
#export_name("registeredSdkRequestMatches")
pub fn registered_sdk_request_matches(
  provider : String,
  options : @registered_wire.SdkRequestValue,
  route : @registered_wire.SdkRequestValue,
  provider_options : @registered_wire.SdkRequestValue,
  compare_wire : (@registered_wire.SdkRequestValue) -> Bool,
  same_value : (
    @registered_wire.SdkRequestValue,
    @registered_wire.SdkRequestValue,
  ) -> Bool,
) -> Bool {
  @registered_wire.registered_sdk_request_matches(
    provider, options, route, provider_options, compare_wire, same_value,
  )
}

///|
#export_name("registeredSdkFactoryRouteMatches")
pub fn registered_sdk_factory_route_matches(
  provider : String,
  model_id : String,
  route : @registered_wire.SdkRequestValue,
) -> Bool {
  @registered_wire.registered_sdk_factory_route_matches(
    provider, model_id, route,
  )
}
