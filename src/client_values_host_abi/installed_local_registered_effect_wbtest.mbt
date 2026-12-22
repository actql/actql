///|
extern "js" fn saved_effect_projection_fixture(
  version : String?,
  state : String?,
  current : Bool?,
) -> InstalledSavedEffectProjection = "(versionCid, state, targetCurrent) => ({ versionCid, state, targetCurrent })"

///|
test "registered saved row checks the provider version against issued evidence" {
  let expected = Some("issued-version")
  let current = saved_effect_projection_fixture(expected, Some("present"), None)
  let changed = saved_effect_projection_fixture(
    Some("new-version"),
    Some("present"),
    None,
  )
  let absent = saved_effect_projection_fixture(None, Some("absent"), None)
  let unavailable = saved_effect_projection_fixture(None, None, None)
  let create = saved_effect_projection_fixture(None, None, Some(true))
  assert_eq(current.matches_saved_target(expected, false), Some(true))
  assert_eq(changed.matches_saved_target(expected, false), Some(false))
  assert_eq(absent.matches_saved_target(expected, false), Some(false))
  assert_eq(unavailable.matches_saved_target(expected, false), None)
  assert_eq(create.matches_saved_target(expected, false), None)
  assert_eq(create.matches_saved_target(None, false), Some(true))
  assert_eq(unavailable.matches_saved_target(None, false), Some(false))
  assert_eq(absent.matches_saved_target(None, true), Some(true))
  assert_eq(current.matches_saved_target(None, true), Some(false))
  assert_eq(unavailable.matches_saved_target(None, true), None)
  assert_eq(create.matches_saved_target(None, true), None)
}
