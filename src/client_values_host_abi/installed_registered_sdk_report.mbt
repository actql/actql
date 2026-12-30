///|
#external
priv type InstalledSdkReportedWire

///|
extern "js" fn sdk_report_field(
  value : InstalledSdkReportedWire,
  name : String,
) -> InstalledSdkReportedWire =
  #|(value, name) => value?.[name]

///|
extern "js" fn sdk_report_array_item(
  value : InstalledSdkReportedWire,
) -> InstalledSdkReportedWire =
  #|(value) => Array.isArray(value) && value.length === 1 ? value[0] : undefined

///|
fn sdk_report_single(
  value : InstalledSdkReportedWire,
) -> InstalledSdkReportedWire? {
  let item = sdk_report_array_item(value)
  if sdk_report_absent(item) {
    None
  } else {
    Some(item)
  }
}

///|
extern "js" fn sdk_report_text(value : InstalledSdkReportedWire) -> String? =
  #|(value) => typeof value === "string" ? value : undefined

///|
extern "js" fn sdk_report_tokens(value : InstalledSdkReportedWire) -> Int64? =
  #|(value) => typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? BigInt(value) : undefined

///|
extern "js" fn sdk_report_absent(value : InstalledSdkReportedWire) -> Bool =
  #|(value) => value === undefined

///|
extern "js" fn sdk_report_nullish(value : InstalledSdkReportedWire) -> Bool =
  #|(value) => value == null

///|
extern "js" fn sdk_report_object(value : InstalledSdkReportedWire) -> Bool =
  #|(value) => value !== null && typeof value === "object"

///|
fn read_installed_sdk_report(
  settled : InstalledSdkReportedWire,
) -> @model.ModelSavedSdkReport? {
  guard sdk_report_text(sdk_report_field(settled, "provider")) is Some(provider) else {
    return None
  }
  let decoded = sdk_report_field(settled, "decoded")
  guard sdk_report_object(decoded) else { return None }
  Some(
    @model.project_registered_sdk_report(provider, decoded, {
      field: sdk_report_field,
      single: sdk_report_single,
      text: sdk_report_text,
      tokens: sdk_report_tokens,
      absent: sdk_report_absent,
      nullish: sdk_report_nullish,
      object: sdk_report_object,
    }),
  )
}
