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
extern "js" fn installed_registered_sdk_policy_fixture() -> InstalledRegisteredSdkAttempt =
  #| () => ({
  #|   async invoke(_, timeout, authorize) {
  #|     const {connectMs, headersMs, bodyMs, callMs} = timeout;
  #|     if (connectMs !== 1500 || headersMs !== 4000 || bodyMs !== 4000 || callMs !== 4000) {
  #|       throw Error('The physical port must receive the adopted Run policy');
  #|     }
  #|     if (!authorize()) return {start: 'authorization_refused'};
  #|     return {start: 'entered', raw: {status: 200, headers: [], body: new Uint8Array([42]), transportComplete: true}};
  #|   },
  #|   cleanup() { return false; },
  #| })

///|
async test "registered SDK physical call uses the adopted Run deadlines" {
  let observed = installed_registered_sdk_observation(
    installed_registered_sdk_policy_fixture(),
    "original-use",
    { connect_timeout_ms: Some(1500), operation_timeout_ms: 4000, },
    Some(b""),
    () => true,
  )
  assert_true(
    observed.start is HttpEntered &&
    observed.transport_eof &&
    observed.stop_pending is None,
  )
  assert_true(
    observed.receipt
    is Some({ use_cid: "original-use", response: { status: 200, .. }, }),
  )
}

///|
extern "js" fn installed_sdk_settled_response_fixture(
  present : Bool,
) -> InstalledSdkReportedWire =
  #| present => present ? {provider: 'fixture-sdk', decoded: {
  #|   finishReason: {unified: 'stop'}, content: [{type: 'text', text: '{}'}],
  #|   usage: {inputTokens: {total: 12}}, response: {modelId: 'sdk-default'},
  #| }} : undefined

///|
test "saved SDK decode lends one text and omits normalized default facts" {
  let report = read_installed_sdk_report(
    installed_sdk_settled_response_fixture(true),
  )
  assert_eq(
    report,
    Some(
      (Some("{}"), "stop", None, None, None, None, None, Some(true), None, None),
    ),
  )
  assert_eq(
    read_installed_sdk_report(installed_sdk_settled_response_fixture(false)),
    None,
  )
}
