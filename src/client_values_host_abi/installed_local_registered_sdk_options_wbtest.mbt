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
test "registered Model package evidence preserves the authored timeout values" {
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

///|
extern "js" fn installed_registered_sdk_policy_fixture() -> InstalledRegisteredSdkAttempt =
  #| () => ({
  #|   async invoke(_, timeout, authorize) {
  #|     const {connectMs, headersMs, bodyMs, callMs} = timeout;
  #|     if (connectMs !== 1500 || headersMs !== 4000 || bodyMs !== 4000 || callMs !== 4000) {
  #|       throw Error('The physical port must receive the adopted Run policy');
  #|     }
  #|     return {entered: authorize(), raw: {status: 200, headers: [], body: new Uint8Array([42]), transportComplete: true}};
  #|   },
  #|   cleanup() { return false; },
  #| })

///|
async test "registered SDK physical call uses the adopted Run deadlines" {
  let observed = installed_registered_sdk_observation(
    installed_registered_sdk_policy_fixture(),
    "original-use",
    { connect_timeout_ms: 1500, operation_timeout_ms: 4000, },
    b"",
    () => true,
  )
  assert_true(
    observed.entered && observed.transport_eof && observed.stop_pending is None,
  )
  assert_true(
    observed.receipt
    is Some({ use_cid: "original-use", response: { status: 200, .. }, }),
  )
}
