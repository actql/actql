///|
#external
pub type InstalledLocalOptions

///|
extern "js" fn installed_local_option_is_record(
  value : InstalledLocalOptions,
) -> Bool =
  #| value => {
  #|   if (value === null || typeof value !== 'object') return false;
  #|   const prototype = Object.getPrototypeOf(value);
  #|   return prototype === Object.prototype || prototype === null;
  #| }

///|
extern "js" fn installed_local_option_keys(
  value : InstalledLocalOptions,
) -> FixedArray[String] =
  #| value => Reflect.ownKeys(value).flatMap(key => {
  #|   const descriptor = Object.getOwnPropertyDescriptor(value, key);
  #|   if (typeof key !== 'string' || descriptor === undefined || !Object.hasOwn(descriptor, 'value')) return [''];
  #|   return descriptor.value === undefined ? [] : [key];
  #| })

///|
extern "js" fn installed_local_option_own(
  value : InstalledLocalOptions,
  key : String,
) -> InstalledLocalOptions =
  #| (value, key) => Object.getOwnPropertyDescriptor(value, key)?.value

///|
extern "js" fn installed_local_option_is_directory(
  value : InstalledLocalOptions,
) -> Bool = "value => typeof value === 'string' && value.length > 0"

///|
extern "js" fn installed_local_option_is_empty_array(
  value : InstalledLocalOptions,
) -> Bool = "value => Array.isArray(value) && value.length === 0"

///|
extern "js" fn installed_local_option_text(
  value : InstalledLocalOptions,
) -> String = "value => typeof value === 'string' ? value : ''"

///|
fn unsupported_installed_local_option(field : String) -> (String, String) {
  ("ClientExecutionProfileUnsupported", field)
}

///|
pub(all) enum InstalledLocalProfileSelection {
  AdoptedInstallation
  AdoptedMockInstallation
}

///|
/// Require every selected option to have a consumer before opening any Local
/// resources. Grant and capacity preferences must never fall back to defaults.
#export_name("clientAdmitInstalledLocalOptions")
pub fn client_admit_installed_local_options(
  options : InstalledLocalOptions,
) -> Result[InstalledLocalProfileSelection, (String, String)] {
  guard installed_local_option_is_record(options) else {
    return Err(unsupported_installed_local_option("options"))
  }
  let mut profile = AdoptedInstallation
  for key in installed_local_option_keys(options) {
    match key {
      "mode" | "owner" => ()
      "profile" => {
        guard installed_local_option_text(
            installed_local_option_own(options, key),
          ) ==
          "mock" else {
          return Err(unsupported_installed_local_option(key))
        }
        profile = AdoptedMockInstallation
      }
      "runtime" => {
        guard installed_local_option_text(
            installed_local_option_own(options, key),
          ) ==
          "embedded" else {
          return Err(("InvalidConnectionOptions", key))
        }
      }
      "durability" => {
        let durability = installed_local_option_text(
          installed_local_option_own(options, key),
        )
        guard durability == "durable" || durability == "volatile" else {
          return Err(("InvalidConnectionOptions", key))
        }
      }
      "consentRefs" => {
        guard installed_local_option_is_empty_array(
          installed_local_option_own(options, key),
        ) else {
          return Err(unsupported_installed_local_option(key))
        }
      }
      "installation" => {
        let installation = installed_local_option_own(options, key)
        guard installed_local_option_is_record(installation) else {
          return Err(unsupported_installed_local_option(key))
        }
        for field in installed_local_option_keys(installation) {
          guard field == "directory" &&
            installed_local_option_is_directory(
              installed_local_option_own(installation, field),
            ) else {
            return Err(
              unsupported_installed_local_option("installation." + field),
            )
          }
        }
      }
      _ => return Err(unsupported_installed_local_option(key))
    }
  }
  Ok(profile)
}
