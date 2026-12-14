///|
#external
type JsValue

///|
extern "js" fn observed_text(value : JsValue) -> String =
  #|(value) => typeof value === "string" ? value : ""

///|
// Number is the Node launcher's original binary64 conversion primitive.
extern "js" fn observed_decimal(digits : String) -> Double =
  #|(digits) => Number(digits)

///|
#export_name("nativeLauncherPlatform")
pub fn native_launcher_platform(
  os : String,
  arch : String,
  glibc : JsValue,
) -> String {
  @startup.launcher_platform_name(os, arch, observed_text(glibc))
}

///|
#export_name("nativeLibraryAbiKey")
pub fn native_library_abi_key(platform : String) -> String {
  @startup.library_abi_key(platform)
}

///|
#export_name("validNativeAbiVersion")
pub fn valid_native_abi_version(version : JsValue) -> Bool {
  @startup.valid_abi_version(observed_text(version))
}

///|
#export_name("firstUnsupportedNativeLibraryAbi")
pub fn first_unsupported_native_library_abi(
  actual : JsValue,
  library_count : Int32,
  required_at : (Int32) -> JsValue,
) -> Int32 {
  @startup.first_unsupported_library_abi(
    observed_text(actual),
    library_count,
    index => observed_text(required_at(index)),
    observed_decimal,
  )
}

///|
#export_name("nativeExecutableAbiAvailable")
pub fn native_executable_abi_available(
  platform : String,
  actual : JsValue,
  required : JsValue,
) -> Bool {
  @startup.installed_executable_abi_available(
    platform,
    observed_text(actual),
    observed_text(required),
    observed_decimal,
  )
}

///|
#export_name("nativeRuntimeHttpLibraryName")
pub fn native_runtime_http_library_name(
  platform : String,
  model : Bool,
) -> String {
  @startup.runtime_http_library_name(platform, model)
}

///|
#export_name("nativeRuntimeSystemDependency")
pub fn native_runtime_system_dependency(
  platform : String,
  name : String,
  http : Bool,
) -> Bool {
  @startup.runtime_system_dependency(platform, name, http)
}
