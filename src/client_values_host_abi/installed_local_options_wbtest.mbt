///|
extern "js" fn local_options_fixture(source : String) -> InstalledLocalOptions = "source => JSON.parse(source)"

///|
test "installed Local admits its connected options" {
  let options = local_options_fixture(
    (
      #|{"mode":"local","durability":"durable","consentRefs":[],"installation":{"directory":"state","sourceProfilePath":"./sources.json"}}
    ),
  )
  assert_true(
    client_admit_installed_local_options(options)
    is Ok(
      {
        profile: AdoptedInstallation,
        source_profile: Some("./sources.json"),
        ..
      },
    ),
  )
  assert_true(
    client_admit_installed_local_options(
      local_options_fixture(
        (
          #|{"mode":"local","profile":"mock"}
        ),
      ),
    )
    is Ok({ profile: AdoptedMockInstallation, .. }),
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
          #|{"mode":"local","installation":{"sourceProfilePath":7}}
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

///|
test "installed Local uses the selected Request memory inside the adopted Host envelope" {
  let options = local_options_fixture(
    (
      #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":268435456,"executionBytes":134217728}}}
    ),
  )
  let selected = client_admit_installed_local_options(options).unwrap()
  assert_eq(selected.request_limits.retained_bytes, 268435456L)
  assert_eq(selected.request_limits.execution_bytes, 134217728L)
  for
    invalid in [
      (
        #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":268435456}}}
      ),
      (
        #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":268435456,"executionBytes":false}}}
      ),
      (
        #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":268435456,"executionBytes":-1}}}
      ),
      (
        #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":536870913,"executionBytes":134217728}}}
      ),
    ] {
    assert_true(
      client_admit_installed_local_options(local_options_fixture(invalid))
      is Err(("InvalidInstalledRequestMemory", "installation.requestMemory")),
    )
  }
}
