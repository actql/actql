///|
#export_name("clientAdmitInstalledEffectRecipe")
pub fn client_admit_installed_effect_recipe(
  recipe : @effect_recipe.JsEffectRecipeValue,
  maximum : @effect_recipe.JsEffectRecipeValue,
  entry_limit : Double,
  response_limit : Double,
  host : @effect_recipe.JsEffectRecipeHost,
) -> @effect_recipe.JsEffectRecipeValue {
  @effect_recipe.admit(recipe, maximum, entry_limit, response_limit, host)
}
