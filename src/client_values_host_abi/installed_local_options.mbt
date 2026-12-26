///|
/// Snapshot plain Project data without invoking accessors or toJSON hooks.
/// Project keys and locator semantics belong to the shared Project reader.
extern "js" fn installed_project_wire(value : InstalledLocalOptions) -> String =
  #| value => {
  #|   const copies = new WeakMap();
  #|   function copy(item) {
  #|     if (typeof item === 'string') return item;
  #|     if (item === null || typeof item !== 'object') throw 0;
  #|     if (copies.has(item)) return copies.get(item);
  #|     const proto = Object.getPrototypeOf(item);
  #|     if (proto !== null && proto !== Object.prototype) throw 0;
  #|     const result = Object.create(null);
  #|     copies.set(item, result);
  #|     for (const key of Reflect.ownKeys(item)) {
  #|       const d = Object.getOwnPropertyDescriptor(item, key);
  #|       if (typeof key !== 'string' || !d?.enumerable || !Object.hasOwn(d, 'value')) throw 0;
  #|       result[key] = copy(d.value);
  #|     }
  #|     return result;
  #|   }
  #|   try { return JSON.stringify(copy(value)); } catch { return ''; }
  #| }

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
extern "js" fn installed_local_option_is_callback(
  value : InstalledLocalOptions,
) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn installed_local_option_is_empty_array(
  value : InstalledLocalOptions,
) -> Bool = "value => Array.isArray(value) && value.length === 0"

///|
extern "js" fn installed_local_sdk_registrations_shape(
  value : InstalledLocalOptions,
) -> Bool = "value => Array.isArray(value) && Object.isFrozen(value) && value.length > 0 && value.length <= 64"

///|
extern "js" fn installed_local_registered_transport_shape(
  value : InstalledLocalOptions,
) -> Bool =
  #| value => {
  #|   if (value === null || typeof value !== 'object') return false;
  #|   const prototype = Object.getPrototypeOf(value);
  #|   if (prototype !== Object.prototype && prototype !== null) return false;
  #|   const keys = Reflect.ownKeys(value);
  #|   return keys.length === 1 && keys[0] === 'transport' &&
  #|     typeof Object.getOwnPropertyDescriptor(value, 'transport')?.value === 'function';
  #| }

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
extern "js" fn installed_local_option_integer(
  value : InstalledLocalOptions,
) -> Double = "value => Number.isSafeInteger(value) && !Object.is(value, -0) ? value : NaN"

///|
fn installed_local_option_memory(
  value : InstalledLocalOptions,
) -> (Int64, Int64)? {
  guard installed_local_option_is_record(value) &&
    installed_local_option_keys(value).length() == 2 else {
    return None
  }
  let retained = installed_local_option_integer(
    installed_local_option_own(value, "retainedBytes"),
  )
  let execution = installed_local_option_integer(
    installed_local_option_own(value, "executionBytes"),
  )
  if retained.is_nan() || execution.is_nan() {
    None
  } else {
    Some((retained.to_int64(), execution.to_int64()))
  }
}

///|
fn installed_local_option_capacity_policy(
  value : InstalledLocalOptions,
) -> Json? {
  guard installed_local_option_is_record(value) else { return None }
  let keys = installed_local_option_keys(value)
  guard keys.length() > 0 && keys.length() <= 32 else { return None }
  let fields : Map[String, Json] = Map([])
  for key in keys {
    if key.is_empty() || key.length() > 80 {
      return None
    }
    let field = installed_local_option_own(value, key)
    if key == "version" {
      let version = installed_local_option_text(field)
      if version != "actql-capacity-host-policy/0.1" {
        return None
      }
      fields[key] = Json::string(version)
    } else {
      let ceiling = installed_local_option_integer(field)
      if ceiling.is_nan() {
        return None
      }
      fields[key] = Json::number(ceiling)
    }
  }
  Some(Json::object(fields))
}

///|
pub(all) struct InstalledLocalOptionsSelection {
  project : @host.ClientProjectConfiguration?
  profile : InstalledLocalProfileSelection
  source_profile : String?
  capacity_policy : Json?
  request_limits : @resources.LedgerLimits
  source_free_max_work : Int32?
  registered_sdk : Bool
  verify_request : InstalledLocalOptions?
  evaluation : InstalledEvaluation?
}

///|
fn installed_local_authorization_shape(value : InstalledLocalOptions) -> Bool {
  if !installed_local_option_is_record(value) {
    return false
  }
  let keys = installed_local_option_keys(value)
  !keys.is_empty() &&
  keys.all(key => {
    (key == "observe" || key == "decide") &&
    installed_local_option_is_callback(installed_local_option_own(value, key))
  })
}

///|
fn installed_local_rest_connectors_shape(value : InstalledLocalOptions) -> Bool {
  guard installed_local_option_is_record(value) else { return false }
  let keys = installed_local_option_keys(value)
  !keys.is_empty() &&
  keys.all(key => {
    let selected = installed_local_option_own(value, key)
    match key {
      "projectDirectory" => installed_local_option_is_directory(selected)
      "decodePage" =>
        installed_local_option_is_record(selected) &&
        installed_local_option_keys(selected).all(connection => {
          !connection.is_empty() &&
          installed_local_option_is_callback(
            installed_local_option_own(selected, connection),
          )
        })
      _ => false
    }
  })
}

///|
/// Require every selected option to have a consumer before opening any Local
/// resources. Grant and capacity preferences must never fall back to defaults.
#export_name("clientAdmitInstalledLocalOptions")
pub fn client_admit_installed_local_options_with_host(
  options : InstalledLocalOptions,
  is_proxy : (InstalledLocalOptions) -> Bool,
) -> Result[InstalledLocalOptionsSelection, (String, String)] {
  guard installed_local_option_is_record(options) else {
    return Err(unsupported_installed_local_option("options"))
  }
  let mut project_wire = None
  let mut profile = AdoptedInstallation
  let mut memory = None
  let mut source_profile = None
  let mut capacity_policy = None
  let mut source_free_max_work = None
  let mut sdk_registrations = false
  let mut evaluation = None
  let mut verify_request = None
  let mut registered_transport = false
  for key in installed_local_option_keys(options) {
    match key {
      "mode" | "owner" => ()
      "project" =>
        project_wire = Some(
          installed_project_wire(installed_local_option_own(options, key)),
        )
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
          return Err(("InvalidInstalledHostOptions", key))
        }
        for field in installed_local_option_keys(installation) {
          let value = installed_local_option_own(installation, field)
          match field {
            "directory" if installed_local_option_is_directory(value) => ()
            "observation" if installed_local_option_is_record(value) => ()
            "resolveSourceSecret" | "resolveEffectSecret" if installed_local_option_is_callback(
                value,
              ) => ()
            "inferEvidence" => {
              guard installed_evaluation(value, is_proxy) is Some(selected) else {
                return Err(
                  (
                    "InvalidInferEvidenceConfiguration", "installation.inferEvidence",
                  ),
                )
              }
              evaluation = Some(selected)
            }
            "verifyRequestValuePolicy" if installed_local_option_is_callback(
                value,
              ) => verify_request = Some(value)
            "sourceProfilePath" if installed_local_option_is_directory(value) =>
              source_profile = Some(installed_local_option_text(value))
            "modelSdkRegistrations" if installed_local_sdk_registrations_shape(
                value,
              ) => sdk_registrations = true
            "llm" if installed_local_registered_transport_shape(value) =>
              registered_transport = true
            "authorization" if installed_local_authorization_shape(value) => ()
            "restConnectors" if installed_local_rest_connectors_shape(value) =>
              ()
            "hostCapacityPolicy" => {
              guard installed_local_option_capacity_policy(value)
                is Some(policy) else {
                return Err(
                  (
                    "InvalidInstalledHostCapacityPolicy", "installation.hostCapacityPolicy",
                  ),
                )
              }
              capacity_policy = Some(policy)
            }
            "sourceFreeMaxWork" => {
              let work = installed_local_option_integer(value)
              guard work > 0.0 && work <= 2147483647.0 else {
                return Err(
                  (
                    "InvalidLocalSourceFreeWorkLimit", "installation.sourceFreeMaxWork",
                  ),
                )
              }
              source_free_max_work = Some(work.to_int())
            }
            "requestMemory" => {
              guard installed_local_option_memory(value) is Some(pair) else {
                return Err(
                  (
                    "InvalidInstalledRequestMemory", "installation.requestMemory",
                  ),
                )
              }
              memory = Some(pair)
            }
            _ =>
              return Err(
                unsupported_installed_local_option("installation." + field),
              )
          }
        }
      }
      _ => return Err(unsupported_installed_local_option(key))
    }
  }
  let project = match project_wire {
    None => None
    Some(wire) => {
      let requested = if profile is AdoptedMockInstallation {
        Some("mock")
      } else {
        None
      }
      guard @installed_host.native_local_select_project_metadata(
          wire, requested,
        )
        is Ok((metadata, selected, _)) else {
        return Err(("InvalidProjectConfiguration", "project"))
      }
      if selected == Some("mock") {
        profile = AdoptedMockInstallation
      } else if selected is Some(_) ||
        metadata.mock_catalog_file() is Some(_) ||
        metadata.mock_data_file() is Some(_) ||
        metadata.mock_answer_count() != 0 {
        return Err(unsupported_installed_local_option("project"))
      }
      if metadata.lock_file() is Some(_) {
        return Err(unsupported_installed_local_option("project"))
      }
      Some(metadata)
    }
  }
  if registered_transport && !sdk_registrations {
    return Err(unsupported_installed_local_option("installation.llm"))
  }
  if sdk_registrations && !registered_transport {
    return Err(
      unsupported_installed_local_option("installation.modelSdkRegistrations"),
    )
  }
  guard @client.client_local_preparation_initial_limits(
      @client.client_local_resource_policy(),
      retained_bytes=memory.map(pair => pair.0),
      execution_bytes=memory.map(pair => pair.1),
    )
    is Some(request_limits) else {
    return Err(("InvalidInstalledRequestMemory", "installation.requestMemory"))
  }
  Ok({
    project,
    profile,
    source_profile,
    capacity_policy,
    request_limits,
    source_free_max_work,
    registered_sdk: sdk_registrations,
    verify_request,
    evaluation,
  })
}
