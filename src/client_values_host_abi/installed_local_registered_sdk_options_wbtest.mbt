///|
extern "js" fn installed_registered_sdk_options_fixture(
  kind : String,
) -> InstalledLocalOptions =
  #| kind => {
  #|   const options = {mode: 'local', installation: {}};
  #|   const registrations = Object.freeze([Object.freeze({})]);
  #|   const transport = {transport() {}};
  #|   if (kind !== 'direct' && kind !== 'callback-only') options.installation.modelSdkRegistrations = registrations;
  #|   if (kind !== 'evidence-only') options.installation.llm = transport;
  #|   if (kind === 'direct') options.installation.llm = {...transport, endpoint: 'https://example.invalid'};
  #|   if (kind === 'legacy-installation') options.installation.modelInstallation = Object.freeze({});
  #|   return options;
  #| }

///|
test "the Local SDK requires a registered transport and rejects direct settings" {
  assert_true(
    client_admit_installed_local_options(
      installed_registered_sdk_options_fixture("registered"),
    )
    is Ok({ registered_sdk: true, .. }),
  )
  for
    (shape, field) in [
      ("direct", "installation.llm"),
      ("callback-only", "installation.llm"),
      ("evidence-only", "installation.modelSdkRegistrations"),
      ("legacy-installation", "installation.modelInstallation"),
    ] {
    assert_true(
      client_admit_installed_local_options(
        installed_registered_sdk_options_fixture(shape),
      )
      is Err((code, selected)) &&
      code == "ClientExecutionProfileUnsupported" &&
      selected == field,
    )
  }
}

///|
test "registered Model options keep the four distinct physical timeouts" {
  let original : Json = {
    "connectMs": 1500,
    "headersMs": 30,
    "bodyMs": 60,
    "callMs": 4000,
  }
  assert_eq(registered_sdk_timeouts(original), Some((1500, 30, 60, 4000)))
  let fractional : Json = {
    "connectMs": 1500,
    "headersMs": 30.5,
    "bodyMs": 60,
    "callMs": 4000,
  }
  assert_eq(registered_sdk_timeouts(fractional), None)
}
