///|
extern "js" fn local_options_fixture(source : String) -> InstalledLocalOptions = "source => JSON.parse(source)"

///|
test "installed Local admits its connected options" {
  let options = local_options_fixture(
    (
      #|{"mode":"local","durability":"durable","consentRefs":[],"installation":{"directory":"state"}}
    ),
  )
  assert_true(
    client_admit_installed_local_options(options) is Ok(AdoptedInstallation),
  )
  assert_true(
    client_admit_installed_local_options(
      local_options_fixture(
        (
          #|{"mode":"local","profile":"mock"}
        ),
      ),
    )
    is Ok(AdoptedMockInstallation),
  )
}

///|
test "installed Local rejects settings without a product consumer" {
  for
    (wire, field) in [
      (
        (
          #|{"mode":"local","installation":{"authorization":{}}}
        ),
        "installation.authorization",
      ),
      (
        (
          #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":8,"executionBytes":9}}}
        ),
        "installation.requestMemory",
      ),
      (
        (
          #|{"mode":"local","installation":{"sourceProfilePath":"source.json"}}
        ),
        "installation.sourceProfilePath",
      ),
      (
        (
          #|{"mode":"local","profile":"uninstalled-profile"}
        ),
        "profile",
      ),
      (
        (
          #|{"mode":"local","consentRefs":["selected-consent-ref"]}
        ),
        "consentRefs",
      ),
      (
        (
          #|{"mode":"local","consentRefs":{"length":0}}
        ),
        "consentRefs",
      ),
      (
        (
          #|{"mode":"local","installation":{"directory":19}}
        ),
        "installation.directory",
      ),
    ] {
    assert_true(
      client_admit_installed_local_options(local_options_fixture(wire))
      is Err((code, selected)) &&
      code == "ClientExecutionProfileUnsupported" &&
      selected == field,
    )
  }
}

///|
test "installed Local validates connection settings before opening the Host" {
  for
    (wire, field) in [
      (
        (
          #|{"mode":"local","runtime":"external"}
        ),
        "runtime",
      ),
      (
        (
          #|{"mode":"local","durability":"unknown"}
        ),
        "durability",
      ),
      (
        (
          #|{"mode":"local","durability":null}
        ),
        "durability",
      ),
    ] {
    assert_true(
      client_admit_installed_local_options(local_options_fixture(wire))
      is Err((code, selected)) &&
      code == "InvalidConnectionOptions" &&
      selected == field,
    )
  }
  assert_true(
    client_admit_installed_local_options(
      local_options_fixture(
        (
          #|{"mode":"local","runtime":"embedded","durability":"volatile"}
        ),
      ),
    )
    is Ok(_),
  )
}
