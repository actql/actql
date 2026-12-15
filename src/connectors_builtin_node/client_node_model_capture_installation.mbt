///|
#external
type NodeModelCaptureInstallationValue

///|
extern "js" fn NodeModelCaptureInstallationValue::absent(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeModelCaptureInstallationValue::null_value(
  self : Self,
) -> Bool = "value => value === null"

///|
extern "js" fn NodeModelCaptureInstallationValue::field(
  self : Self,
  key : String,
) -> Self = "(value, key) => value[key]"

///|
extern "js" fn NodeModelCaptureInstallationValue::equal(
  self : Self,
  other : Self,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn NodeModelCaptureInstallationValue::is_array(self : Self) -> Bool = "Array.isArray"

///|
extern "js" fn NodeModelCaptureInstallationValue::is_frozen(
  self : Self,
) -> Bool = "Object.isFrozen"

///|
extern "js" fn NodeModelCaptureInstallationValue::is_function(
  self : Self,
) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn NodeModelCaptureInstallationValue::nonempty_text(
  self : Self,
) -> Bool = "value => typeof value === 'string' && value.length !== 0"

///|
extern "js" fn NodeModelCaptureInstallationValue::nonnegative_bytes(
  self : Self,
) -> Bool = "value => typeof value === 'bigint' && value >= 0n"

///|
extern "js" fn NodeModelCaptureInstallationValue::items(
  self : Self,
) -> FixedArray[Self] = "value => value"

///|
extern "js" fn NodeModelCaptureInstallationValue::contains_index(
  self : Self,
  index : Int32,
) -> Bool = "(value, index) => index in value"

///|
extern "js" fn model_capture_argument_list(
  values : FixedArray[NodeModelCaptureInstallationValue],
) -> NodeModelCaptureInstallationValue = "values => values"

///|
#external
type NodeModelCaptureModule

///|
extern "js" fn model_capture_module(
  construct : NodeModelCaptureInstallationValue,
  args : FixedArray[NodeModelCaptureInstallationValue],
) -> NodeModelCaptureModule = "(construct, args) => ({construct, args})"

///|
extern "js" fn model_capture_unavailable(code : String) -> Unit = "code => { throw Object.assign(new Error(code), {code}); }"

///|
fn validate_native_model_capture(
  native : NodeModelCaptureInstallationValue,
  source_ref : NodeModelCaptureInstallationValue,
  original : NodeModelCaptureInstallationValue,
) -> Bool {
  guard !native.null_value() && native.is_frozen() else { return false }
  guard native.field("sourceRef").equal(source_ref) &&
    original.field("provider").absent() else {
    return false
  }
  for key in ["sourceRef", "schema", "table"] {
    guard native.field(key).nonempty_text() else { return false }
  }
  let contracts = native.field("contracts")
  guard contracts.is_array() && contracts.is_frozen() else { return false }
  let items = contracts.items()
  guard items.length() == 3 else { return false }
  for index in 0..<items.length() {
    if contracts.contains_index(index) && !items[index].nonempty_text() {
      return false
    }
  }
  true
}

///|
#export_name("clientNodeValidateInstalledModelCaptureSource")
pub fn client_node_validate_installed_model_capture_source(
  original : NodeModelCaptureInstallationValue,
  source_ref : NodeModelCaptureInstallationValue,
  native_allowed : Bool,
  provider_required : Bool,
  native_available : () -> Bool,
) -> Unit {
  let unavailable = "InstalledModelSourcePreparationUnavailable"
  guard !original.absent() && !original.null_value() else {
    model_capture_unavailable(unavailable)
    return
  }
  let native = original.field("nativeSource")
  guard original.field("declaration").absent() != native.absent() &&
    !(native.absent() &&
    provider_required &&
    original.field("provider").absent()) &&
    original.field("transferBytes").nonnegative_bytes() &&
    original.field("executionBytes").nonnegative_bytes() else {
    model_capture_unavailable(unavailable)
    return
  }
  if !native.absent() &&
    (
      !native_allowed ||
      !validate_native_model_capture(native, source_ref, original) ||
      !native_available()
    ) {
    model_capture_unavailable(unavailable)
  }
}

///|
pub(all) struct NodeModelCaptureModulePorts {
  native_available : () -> Bool
  native : () -> NodeModelCaptureInstallationValue
  provider : (Bool) -> NodeModelCaptureInstallationValue
  query : () -> NodeModelCaptureInstallationValue
  evidence : () -> NodeModelCaptureInstallationValue
}

///|
#export_name("clientNodeSelectInstalledModelCaptureModule")
pub fn client_node_select_installed_model_capture_module(
  originals : FixedArray[NodeModelCaptureInstallationValue],
  grouped : Bool,
  component : Bool,
  ports : NodeModelCaptureModulePorts,
) -> NodeModelCaptureModule {
  let original = originals[0]
  let native = original.field("nativeSource")
  if !native.absent() {
    if grouped && !(ports.native_available)() {
      model_capture_unavailable("InstalledModelSourcePreparationUnavailable")
    }
    let contracts = native.field("contracts").items()
    let args : FixedArray[NodeModelCaptureInstallationValue] = [
      native.field("sourceRef"),
      native.field("schema"),
      native.field("table"),
      contracts[0],
      contracts[1],
      contracts[2],
      original.field("transferBytes"),
      original.field("executionBytes"),
    ]
    return model_capture_module((ports.native)(), args)
  }
  if grouped {
    let construct = (ports.provider)(true)
    if !construct.is_function() {
      model_capture_unavailable("InstalledModelGroupPreparationUnavailable")
    }
    return model_capture_module(construct, [
      model_capture_argument_list(
        originals.map(source => source.field("declaration")),
      ),
      model_capture_argument_list(
        originals.map(source => source.field("provider")),
      ),
      (ports.query)(),
      (ports.evidence)(),
      model_capture_argument_list(
        originals.map(source => source.field("transferBytes")),
      ),
      model_capture_argument_list(
        originals.map(source => source.field("executionBytes")),
      ),
    ])
  }
  let query = (ports.query)()
  let evidence = (ports.evidence)()
  model_capture_module((ports.provider)(component), [
    original.field("declaration"),
    original.field("provider"),
    query,
    evidence,
    original.field("transferBytes"),
    original.field("executionBytes"),
  ])
}
