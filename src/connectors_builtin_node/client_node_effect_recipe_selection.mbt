///|
#external
pub type JsInstalledEffectWritePreview

///|
extern "js" fn missing_installed_effect_credential_operation() -> @effect_recipe.JsEffectRecipeValue = "() => undefined"

///|
extern "js" fn JsInstalledEffectWritePreview::before_state(
  self : Self,
) -> String? = "preview => preview?.before?.state"

///|
extern "js" fn JsInstalledEffectWritePreview::target_guard_state(
  self : Self,
) -> String? = "preview => preview?.target_guard?.state"

///|
#export_name("clientSelectInstalledEffectCredentialOperation")
pub fn client_select_installed_effect_credential_operation(
  recipe : @effect_recipe.AdmittedEffectRecipe,
  phase : String,
  slot : String?,
) -> @effect_recipe.JsEffectRecipeValue {
  guard @effect_recipe.effect_credential_phase(phase) is Some(phase) &&
    recipe.credential(phase, slot) is Some(occurrence) else {
    return missing_installed_effect_credential_operation()
  }
  occurrence
}

///|
/// A named upsert branch must agree with the admitted Preview's target guard.
#export_name("clientSelectInstalledEffectWriteBranch")
pub fn client_select_installed_effect_write_branch(
  recipe : @effect_recipe.AdmittedEffectRecipe,
  kind : String,
  preview : JsInstalledEffectWritePreview,
  refuse : () -> @effect_recipe.JsEffectRecipeValue,
) -> @effect_recipe.JsEffectRecipeValue {
  guard recipe.credential(Write, Some("absent")) is Some(absent) else {
    return missing_installed_effect_credential_operation()
  }
  guard kind == "upsert" else { return refuse() }
  match (preview.before_state(), preview.target_guard_state()) {
    (Some("absent"), Some("not_applicable")) => absent
    (Some("present"), Some("version")) =>
      recipe.credential(Write, Some("present")).unwrap_or_else(refuse)
    _ => refuse()
  }
}

///|
extern "js" fn project_registered_effect_read(
  slot : String?,
  resource : String?,
  operation : String,
  checks_target : Bool,
  credential : @effect_recipe.JsEffectRecipeValue,
) -> @effect_recipe.JsEffectRecipeValue =
  #|(slot, resource, operation, checksTarget, credential) =>
  #|  Object.freeze({slot, resource, operation, checksTarget, credential})

///|
extern "js" fn project_registered_effect_reads(
  members : FixedArray[@effect_recipe.JsEffectRecipeValue],
  rows : FixedArray[@effect_recipe.JsEffectRecipeValue],
) -> @effect_recipe.JsEffectRecipeValue =
  #|(members, rows) => Object.freeze({members: Object.freeze(members), rows: Object.freeze(rows)})

///|
#export_name("clientBorrowRegisteredCatalogEffectReads")
pub fn client_borrow_registered_catalog_effect_reads(
  recipe : @effect_recipe.AdmittedEffectRecipe,
  write : String,
  describe : String?,
  target : String?,
  target_slot : String?,
) -> @effect_recipe.JsEffectRecipeValue {
  guard recipe.registered_catalog_reads(write, describe, target, target_slot)
    is Some(reads) else {
    return missing_installed_effect_credential_operation()
  }
  let project = (read : @effect_recipe.RegisteredCatalogRead) => {
    project_registered_effect_read(
      read.slot,
      read.resource,
      read.operation,
      read.checks_target,
      read.credential,
    )
  }
  project_registered_effect_reads(
    reads.members.map(project),
    reads.rows.map(project),
  )
}
