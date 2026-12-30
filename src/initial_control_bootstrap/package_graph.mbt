///|
#export_name("startup_package_edge_index")
pub fn startup_package_edge_index(
  count : Int32,
  edge : @startup.StartupPackageEdge,
  package_name : (Int32) -> String,
) -> Int32 {
  @startup.startup_package_edge_index(count, edge, package_name)
}

///|
#export_name("validate_startup_package_coverage")
pub fn validate_startup_package_coverage(
  count : Int32,
  captured : (Int32) -> Bool,
  package_name : (Int32) -> String,
  dependencies : (Int32) -> FixedArray[@startup.StartupPackageEdge],
  unloaded_sdk : @startup.StartupPackageEdge?,
  public_node : FixedArray[@startup.StartupPackageEdge]?,
) -> Bool {
  @startup.validate_startup_package_coverage(
    count, captured, package_name, dependencies, unloaded_sdk, public_node,
  )
}

///|
#export_name("startup_same_package_image")
pub fn startup_same_package_image(
  original : @startup.StartupPackageImage,
  selected : @startup.StartupPackageImage,
) -> Bool {
  @startup.startup_same_package_image(original, selected)
}
