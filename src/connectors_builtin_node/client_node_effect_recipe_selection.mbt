///|
#external
pub type JsInstalledEffectCredentialOperation

///|
#external
pub type JsInstalledEffectWritePreview

///|
extern "js" fn JsInstalledEffectCredentialOperation::phase(
  self : Self,
) -> String = "operation => operation.phase"

///|
extern "js" fn JsInstalledEffectCredentialOperation::slot(
  self : Self,
) -> String? = "operation => operation.slot"

///|
extern "js" fn missing_installed_effect_credential_operation() -> JsInstalledEffectCredentialOperation = "() => undefined"

///|
extern "js" fn JsInstalledEffectCredentialOperation::is_missing(
  self : Self,
) -> Bool = "operation => operation === undefined"

///|
extern "js" fn JsInstalledEffectWritePreview::before_state(
  self : Self,
) -> String? = "preview => preview?.before?.state"

///|
extern "js" fn JsInstalledEffectWritePreview::target_guard_state(
  self : Self,
) -> String? = "preview => preview?.target_guard?.state"

///|
/// Select an occurrence of the already admitted recipe. Return the same
/// operation so its response bounds and physical callbacks remain attached.
#export_name("clientSelectInstalledEffectCredentialOperation")
pub fn client_select_installed_effect_credential_operation(
  operations : FixedArray[JsInstalledEffectCredentialOperation],
  phase : String,
  slot : String?,
) -> JsInstalledEffectCredentialOperation {
  for operation in operations {
    if operation.phase() == phase && operation.slot() == slot {
      return operation
    }
  }
  missing_installed_effect_credential_operation()
}

///|
/// A named upsert branch must agree with the admitted Preview's target guard.
#export_name("clientSelectInstalledEffectWriteBranch")
pub fn client_select_installed_effect_write_branch(
  operations : FixedArray[JsInstalledEffectCredentialOperation],
  kind : String,
  preview : JsInstalledEffectWritePreview,
  refuse : () -> JsInstalledEffectCredentialOperation,
) -> JsInstalledEffectCredentialOperation {
  let absent = client_select_installed_effect_credential_operation(
    operations,
    "write",
    Some("absent"),
  )
  guard !absent.is_missing() else { return absent }
  let before = preview.before_state()
  let target_guard = preview.target_guard_state()
  guard kind == "upsert" else { return refuse() }
  match (before, target_guard) {
    (Some("absent"), Some("not_applicable")) => absent
    (Some("present"), Some("version")) => {
      let present = client_select_installed_effect_credential_operation(
        operations,
        "write",
        Some("present"),
      )
      if !present.is_missing() {
        present
      } else {
        refuse()
      }
    }
    _ => refuse()
  }
}
