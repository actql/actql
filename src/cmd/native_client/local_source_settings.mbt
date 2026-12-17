///|
fn local_prepare_source_installation(
  name : String,
  text : String,
) -> @local_host.NativeLocalSourceInstallation raise ClientStop {
  let failure = Ref(None)
  @local_host.admit_native_local_source_installation(
    name,
    text,
    funding?=local_operator_settings_funding(failure),
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
  }
}
