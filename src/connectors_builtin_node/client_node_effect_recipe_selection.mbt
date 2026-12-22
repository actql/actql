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

///|
extern "js" fn JsInstalledEffectCredentialOperation::operation_index(
  self : Self,
) -> Int32 = "operation => operation.operationIndex"

///|
extern "js" fn JsInstalledEffectCredentialOperation::per_row(
  self : Self,
) -> Bool = "operation => operation.perRow ?? true"

///|
extern "js" fn JsInstalledEffectCredentialOperation::has_response_extent(
  self : Self,
) -> Bool = "operation => operation.responseExtent !== undefined"

///|
extern "js" fn registered_catalog_recipe_construction_index(
  recipe : @effect_recipe.JsEffectRecipeValue,
  property : String,
) -> Int32? = "(recipe, property) => recipe[property]?.operationIndex"

///|
extern "js" fn registered_catalog_recipe_operation(
  recipe : @effect_recipe.JsEffectRecipeValue,
  index : Int32,
  per_row : Bool,
) -> String? =
  #| (recipe, index, perRow) =>
  #|   (perRow ? recipe.rowOperations : recipe.memberOperations)[index]?.operation

///|
extern "js" fn registered_catalog_recipe_has_recovery_input(
  recipe : @effect_recipe.JsEffectRecipeValue,
) -> Bool = "recipe => recipe.recoveryConstruction?.inputExtent !== undefined"

///|
extern "js" fn registered_catalog_recipe_has_physical_write(
  recipe : @effect_recipe.JsEffectRecipeValue,
) -> Bool = "recipe => recipe.physicalWrite !== undefined"

///|
extern "js" fn registered_catalog_recipe_credentials(
  recipe : @effect_recipe.JsEffectRecipeValue,
) -> FixedArray[JsInstalledEffectCredentialOperation]? = "recipe => recipe.credentialOperations"

///|
/// Match the installed constructor, read and write occurrences to distinct
/// slots in the already admitted recipe. The physical callbacks stay attached
/// to those original slots.
#export_name("clientCheckRegisteredCatalogEffectRecipe")
pub fn client_check_registered_catalog_effect_recipe(
  recipe : @effect_recipe.JsEffectRecipeValue,
  write : String,
  describe : String?,
  target : String?,
  target_slot : String?,
) -> Bool {
  guard describe != target &&
    describe != Some(write) &&
    target != Some(write) &&
    registered_catalog_recipe_has_recovery_input(recipe) &&
    !registered_catalog_recipe_has_physical_write(recipe) &&
    registered_catalog_recipe_construction_index(recipe, "captureConstruction")
    is Some(capture) &&
    registered_catalog_recipe_construction_index(recipe, "recoveryConstruction")
    is Some(recovery) &&
    registered_catalog_recipe_construction_index(recipe, "requestConstruction")
    is Some(request) &&
    capture != recovery &&
    registered_catalog_recipe_operation(recipe, capture, false) == Some(write) &&
    registered_catalog_recipe_operation(recipe, recovery, false) == Some(write) &&
    registered_catalog_recipe_operation(recipe, request, true) == Some(write) &&
    registered_catalog_recipe_credentials(recipe) is Some(credentials) else {
    return false
  }
  let phases = [("write", true, write, None)]
  if describe is Some(operation) {
    phases.push(("capture-describe", false, operation, None))
    phases.push(("resume-describe", false, operation, None))
  } else if !client_select_installed_effect_credential_operation(
      credentials,
      "capture-describe",
      None,
    ).is_missing() ||
    !client_select_installed_effect_credential_operation(
      credentials,
      "resume-describe",
      None,
    ).is_missing() {
    return false
  }
  if target is Some(operation) {
    phases.push(("capture-target", true, operation, target_slot))
    phases.push(("resume-target", true, operation, target_slot))
  } else if !client_select_installed_effect_credential_operation(
      credentials,
      "capture-target",
      None,
    ).is_missing() ||
    !client_select_installed_effect_credential_operation(
      credentials,
      "resume-target",
      None,
    ).is_missing() {
    return false
  }
  let seen = []
  for (phase, per_row, operation, name) in phases {
    let slot = client_select_installed_effect_credential_operation(
      credentials, phase, name,
    )
    guard !slot.is_missing() &&
      slot.per_row() == per_row &&
      registered_catalog_recipe_operation(
        recipe,
        slot.operation_index(),
        per_row,
      ) ==
      Some(operation) &&
      (phase == "write" || slot.has_response_extent()) else {
      return false
    }
    let occurrence = (per_row, slot.operation_index())
    if seen.contains(occurrence) {
      return false
    }
    seen.push(occurrence)
  }
  true
}
