///|
extern "js" fn local_options_fixture(source : String) -> InstalledLocalOptions = "source => JSON.parse(source)"

///|
test "installed Local admits its connected options" {
  let options = local_options_fixture(
    (
      #|{"mode":"local","durability":"durable","consentRefs":[],"installation":{"directory":"state","sourceProfilePath":"./sources.json","sourceFreeMaxWork":32000000}}
    ),
  )
  assert_true(
    client_admit_installed_local_options(options)
    is Ok(
      {
        profile: AdoptedInstallation,
        source_profile: Some("./sources.json"),
        source_free_max_work: Some(32000000),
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
extern "js" fn local_authorization_options_fixture(
  kind : String,
) -> InstalledLocalOptions =
  #| (kind) => {
  #|   const authorization = {decide: async () => ({decision: 'reject'})};
  #|   if (kind === 'both') authorization.observe = () => {};
  #|   if (kind === 'invalid') authorization.decide = 'not a function';
  #|   if (kind === 'authority') authorization.answeringAuthorities = ['caller-selected'];
  #|   return {mode: 'local', installation: {authorization}};
  #| }

///|
test "installed Local accepts the Source callback and keeps authority in the Host" {
  for kind in ["decide", "both"] {
    assert_true(
      client_admit_installed_local_options(
        local_authorization_options_fixture(kind),
      )
      is Ok(_),
    )
  }
  for kind in ["invalid", "authority"] {
    assert_true(
      client_admit_installed_local_options(
        local_authorization_options_fixture(kind),
      )
      is Err(
        ("ClientExecutionProfileUnsupported", "installation.authorization"),
      ),
    )
  }
}

///|
test "installed Local rejects settings without a product consumer" {
  for
    (wire, field) in [
      (
        (
          #|{"mode":"local","installation":{"valuesMaxRows":2}}
        ),
        "installation.valuesMaxRows",
      ),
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
          #|{"mode":"local","installation":{"resolveEffectSecret":"not a callback"}}
        ),
        "installation.resolveEffectSecret",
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
  assert_true(
    client_admit_installed_local_options(
      local_options_fixture(
        (
          #|{"mode":"local","installation":[]}
        ),
      ),
    )
    is Err(("InvalidInstalledHostOptions", "installation")),
  )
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
extern "js" fn local_options_change_memory(options : InstalledLocalOptions) =
  #| options => {
  #|   options.installation.requestMemory.retainedBytes = 67108864;
  #|   options.installation.requestMemory.executionBytes = 33554432;
  #| }

///|
extern "js" fn local_options_memory_accessor() -> InstalledLocalOptions =
  #| () => ({mode: 'local', installation: {requestMemory: {
  #|   get retainedBytes() { throw new Error('UnexpectedRequestMemoryAccessor'); },
  #|   executionBytes: 134217728,
  #| }}})

///|
test "installed Local selects the supplied Request memory before Host admission" {
  let original =
    #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":268435456,"executionBytes":134217728}}}
  let options = local_options_fixture(original)
  let selected = client_admit_installed_local_options(options).unwrap()
  local_options_change_memory(options)
  assert_eq(selected.request_limits.retained_bytes, 268435456L)
  assert_eq(selected.request_limits.execution_bytes, 134217728L)
  let reopened = client_admit_installed_local_options(
    local_options_fixture(original),
  ).unwrap()
  assert_eq(
    reopened.request_limits.retained_bytes,
    selected.request_limits.retained_bytes,
  )
  assert_eq(
    reopened.request_limits.execution_bytes,
    selected.request_limits.execution_bytes,
  )
  assert_true(
    client_admit_installed_local_options(local_options_memory_accessor())
    is Err(("InvalidInstalledRequestMemory", "installation.requestMemory")),
  )
  let larger = client_admit_installed_local_options(
    local_options_fixture(
      (
        #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":1073741824,"executionBytes":1073741824}}}
      ),
    ),
  ).unwrap()
  assert_eq(larger.request_limits.retained_bytes, 1073741824L)
  assert_eq(larger.request_limits.execution_bytes, 1073741824L)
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
        #|{"mode":"local","installation":{"requestMemory":{"retainedBytes":9007199254740992,"executionBytes":134217728}}}
      ),
    ] {
    assert_true(
      client_admit_installed_local_options(local_options_fixture(invalid))
      is Err(("InvalidInstalledRequestMemory", "installation.requestMemory")),
    )
  }
}

///|
test "installed Local Project values use file metadata and explicit profiles" {
  let wire =
    #|{"version":"actql-config/0.1","state_dir":"./store","connectors":"./defs/sites.json"}
  let selected = client_admit_installed_local_options(
    local_options_fixture("{\"mode\":\"local\",\"project\":" + wire + "}"),
  ).unwrap()
  let project = selected.project.unwrap()
  guard @installed_host.native_local_select_project_metadata(wire, None)
    is Ok((file, None, false)) else {
    fail("file rejected")
  }
  assert_eq(project.connectors_file(), file.connectors_file())
  assert_eq(project.state_directory(), file.state_directory())
  assert_eq(
    @installed_host.native_local_project_absolute_path(
      "/project",
      project.state_directory(),
    ),
    Some("/project/store"),
  )
  // The CLI sizes the original wire. A large set of ordinary named profiles
  // must not make the selected small profile unavailable through the SDK.
  let entries = Array::makei(1800, i => {
    "\"site-\{i}\":{\"state_dir\":\"./stores/site-\{i}\"}"
  })
  let large = "{\"version\":\"actql-config/0.1\",\"profile\":\"mock\",\"profiles\":{\"mock\":{\"state_dir\":\"./store\",\"mock\":{\"catalog\":\"c\",\"data\":\"d\"}}," +
    entries.join(",") +
    "}}"
  assert_true(large.length() > 65536)
  guard @installed_host.native_local_select_project_metadata(
      large,
      Some("mock"),
    )
    is Ok((from_file, Some("mock"), true)) else {
    fail("large file rejected")
  }
  let from_value = client_admit_installed_local_options(
    local_options_fixture(
      "{\"mode\":\"local\",\"profile\":\"mock\",\"project\":" + large + "}",
    ),
  ).unwrap().project.unwrap()
  assert_eq(from_value.state_directory(), from_file.state_directory())
  assert_eq(from_value.mock_catalog_file(), from_file.mock_catalog_file())
  let explicit = client_admit_installed_local_options(
    local_options_fixture(
      (
        #|{"project":{"version":"actql-config/0.1","profile":"live","profiles":{"live":{"state_dir":"prod"},"mock":{"state_dir":"test","mock":{"catalog":"c","data":"d"}}}},"mode":"local","profile":"mock"}
      ),
    ),
  ).unwrap()
  assert_true(explicit.profile is AdoptedMockInstallation)
  assert_eq(explicit.project.unwrap().state_directory(), "test")
}

///|
extern "js" fn local_project_accessor() -> InstalledLocalOptions =
  #| () => ({mode:'local', project:{version:'actql-config/0.1', get state_dir(){ return 'must-not-read'; }}})

///|
test "installed Local Project rejects authority and non-data properties" {
  for
    options in [
      local_project_accessor(),
      local_options_fixture(
        (
          #|{"mode":"local","project":{"version":"actql-config/0.1","run_policy":"allow"}}
        ),
      ),
      local_options_fixture(
        (
          #|{"mode":"local","project":{"version":"actql-config/0.1","hostCapacityPolicy":{}}}
        ),
      ),
    ] {
    assert_true(
      client_admit_installed_local_options(options)
      is Err(("InvalidProjectConfiguration", "project")),
    )
  }
}
