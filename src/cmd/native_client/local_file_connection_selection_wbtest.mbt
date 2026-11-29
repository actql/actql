///|
test "CLI selects Project File connections only from the adopted installation members" {
  let original = local_host_settings(local_reviewer_cli_configuration)
  assert_true(original.file_connections_file is None)
  let base = local_reviewer_cli_configuration.replace_all(
    old="[\"reviewer.json\"]",
    new="[\"reviewer.json\",\"file-connections.json\",\"source.json\"]",
  )
  let wire = base.replace_all(
    old="\"installation_files\":",
    new="\"file_connections_file\":\"file-connections.json\",\"source_file\":\"source.json\",\"installation_files\":",
  )
  let settings = local_host_settings(wire)
  assert_eq(settings.file_connections_file, Some("file-connections.json"))
  assert_eq(settings.source_file, Some("source.json"))
  assert_eq(settings.installation_files.length(), 3)
  assert_eq(settings.principal, original.principal)
  assert_eq(settings.connection, original.connection)
  assert_eq(settings.snapshot_bytes, original.snapshot_bytes)
}

///|
test "CLI refuses reusing the original File connections selection in another installation role" {
  for
    role in [
      "source_file", "run_file", "read_file", "reviewer_file", "run_policy_profile_file",
    ] {
    let wire = local_reviewer_cli_configuration.replace_all(
      old="\"installation_files\":",
      new="\"file_connections_file\":\"reviewer.json\",\"" +
        role +
        "\":\"reviewer.json\",\"installation_files\":",
    )
    assert_true(
      try {
        local_host_settings(wire) |> ignore
        false
      } catch {
        ClientStop(message) =>
          message == "LocalFileConnectionsOriginalNotSelected"
      },
    )
  }
  let foreign = local_reviewer_cli_configuration.replace_all(
    old="\"installation_files\":",
    new="\"file_connections_file\":\"unselected.json\",\"installation_files\":",
  )
  assert_true(
    try {
      local_host_settings(foreign) |> ignore
      false
    } catch {
      ClientStop(message) =>
        message == "LocalFileConnectionsOriginalNotSelected"
    },
  )
}

///|
test "CLI File configuration cannot select the same original as either Model installation" {
  let cids = "sha256:" + "d".repeat(64)
  let base = local_reviewer_cli_configuration.replace_all(
    old="[\"reviewer.json\"]",
    new="[\"reviewer.json\",\"second.json\",\"revision.json\",\"contract.json\",\"response.json\"]",
  )
  let first = "{\"task_id\":\"first\",\"provider_id\":\"original\",\"credential_installation\":\"reviewer.json\",\"installation_revision\":\"revision.json\",\"configuration_contract\":\"contract.json\",\"response_profile\":\"response.json\",\"response_profile_cid\":\"" +
    cids +
    "\"}"
  let second = first
    .replace_all(old="\"first\"", new="\"second\"")
    .replace_all(old="\"reviewer.json\"", new="\"second.json\"")
  let models = base.replace_all(
    old="\"installation_files\":",
    new="\"model_http_installations\":[" +
      first +
      "," +
      second +
      "],\"installation_files\":",
  )
  assert_eq(
    local_host_settings(models).model_http_installations.unwrap().length(),
    2,
  )
  for name in ["reviewer.json", "second.json"] {
    let wire = models.replace_all(
      old="\"installation_files\":",
      new="\"file_connections_file\":\"" + name + "\",\"installation_files\":",
    )
    assert_true(
      try {
        local_host_settings(wire) |> ignore
        false
      } catch {
        ClientStop(message) =>
          message == "LocalFileConnectionsOriginalNotSelected"
      },
    )
  }
}
