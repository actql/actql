///|
// A finite explicitly selected installation original, not metadata evidence,
// a secret, an issuer decision or a permission inferred from a CLI flag.
priv struct NativeLocalSalesforcePreparationSelection {
  connection_revision : String
  connector_registration : String
  connector_revision : String
  environment : String
  namespace_id : String
  org_id : String
  resource_origin : String
}

///|
// Reuse the bounded value-preserving Local setting decoder. The public
// identity of this file never authorizes its installation or protected I/O.
fn admit_local_salesforce_preparation_selection(
  text : String,
) -> Result[
  NativeLocalSalesforcePreparationSelection,
  NativeLocalSalesforcePreparationIssue,
] {
  try {
    let node = match
      @source.parse_json_bytes_preserving(@utf8.encode(text), {
        max_input_bytes: 8192,
        max_nodes: 32,
        max_depth: 4,
      }) {
      Ok(value) => value
      Err(_) => return Err(InvalidSelection)
    }
    let cursor = local_issuer_decoded(
      @decode.admit(node, {
        max_nodes: 32,
        max_depth: 4,
        max_string_bytes: 2048,
        max_total_string_bytes: 4096,
      }),
    )
    let root = local_issuer_decoded(
      @decode.closed_object(cursor, ["version", "native"]),
    )
    if local_issuer_text(root, "version", 32) != "actql-config/0.1" {
      return Err(InvalidSelection)
    }
    let native = local_issuer_decoded(
      @decode.closed_object(local_issuer_field(root, "native"), ["salesforce"]),
    )
    let fields = local_issuer_decoded(
      @decode.closed_object(local_issuer_field(native, "salesforce"), [
        "connection_revision", "connector_registration", "connector_revision", "environment",
        "namespace_id", "org_id", "resource_origin",
      ]),
    )
    let selection : NativeLocalSalesforcePreparationSelection = {
      connection_revision: local_issuer_text(fields, "connection_revision", 512),
      connector_registration: local_issuer_text(
        fields, "connector_registration", 512,
      ),
      connector_revision: local_issuer_text(fields, "connector_revision", 512),
      environment: local_issuer_text(fields, "environment", 512),
      namespace_id: local_issuer_text(fields, "namespace_id", 512),
      org_id: local_issuer_text(fields, "org_id", 18),
      resource_origin: local_issuer_text(fields, "resource_origin", 2048),
    }
    if selection.connector_registration != "salesforce" ||
      @catalog.salesforce_implementation(selection.connector_revision) is None ||
      !selection.resource_origin.has_prefix("https://") ||
      selection.resource_origin.length() <= 8 ||
      selection.resource_origin[8:].contains("/") ||
      selection.resource_origin.contains("@") ||
      selection.resource_origin.contains(" ") ||
      selection.resource_origin.contains("\r") ||
      selection.resource_origin.contains("\n") ||
      selection.resource_origin.contains("\t") ||
      selection.resource_origin.contains("?") ||
      selection.resource_origin.contains("#") {
      return Err(InvalidSelection)
    }
    Ok(selection)
  } catch {
    LocalCredentialIssuerStop(_) => Err(InvalidSelection)
  }
}

///|
// Resolve only an initial explicitly selected file, with its current physical
// generation, content and journal custody. Re-reading an identical replacement
// or discovering another file cannot create a new installation selection.
#cfg(target="native")
fn NativeLocalHostConnection::selected_salesforce_preparation(
  self : NativeLocalHostConnection,
  file_name : String,
) -> Result[
  (NativeLocalSelectedFile, NativeLocalSalesforcePreparationSelection),
  NativeLocalSalesforcePreparationIssue,
] {
  guard self.session.settings.files
    .iter()
    .find_first(file => file.name == file_name)
    is Some(file) else {
    return Err(ForeignInstallation)
  }
  let selected = match self.selected_configuration(file_name) {
    Ok(value) => value
    Err(issue) => return Err(Adoption(issue))
  }
  if selected != file.body {
    return Err(ForeignInstallation)
  }
  let text = @utf8.decode(selected) catch { _ => return Err(InvalidSelection) }
  admit_local_salesforce_preparation_selection(text).map(selection => {
    (file, selection)
  })
}

///|
#cfg(target="native")
fn native_local_preparation_read_authorized(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
  resource : String,
) -> Bool {
  host.authority_scope_cid(principal, connection, crypto) is Ok(current) &&
  current == scope &&
  host.authorize({
    principal,
    connection,
    resource: "run",
    operation: "submit",
  })
  is Ok(@authorization.Allow(_)) &&
  host.authorize({ principal, connection, resource, operation: "read", })
  is Ok(@authorization.Allow(_))
}

///|
let local_preparation_provider_wire : String =
  #|{"version":"actql-config/0.1","native":{"salesforce":{"connection_revision":"connection-original","connector_registration":"salesforce","connector_revision":"salesforce/0.1","environment":"local","namespace_id":"namespace-original","org_id":"00D000000000001EAA","resource_origin":"https://example.invalid"}}}

///|
// These matching Native definitions are compile-only until a separately
// selected physical fixture executes them. Selection is not a Work token.
test "Native preparation Provider selection preserves values without granting I/O" {
  let selected = admit_local_salesforce_preparation_selection(
    local_preparation_provider_wire.replace_all(
      old="\"namespace_id\":\"namespace-original\"",
      new="\"namespace_id\":\"e\\u0301\\r\\n\"",
    ),
  ).unwrap()
  assert_eq(selected.namespace_id, "e\u0301\r\n")
  assert_eq(selected.org_id, "00D000000000001EAA")
  assert_eq(selected.connection_revision, "connection-original")
  assert_eq(selected.environment, "local")
  assert_eq(selected.connector_registration, "salesforce")
  assert_eq(selected.connector_revision, "salesforce/0.1")
  assert_eq(selected.resource_origin, "https://example.invalid")
  for
    (old, replacement) in [
      ("\"environment\":\"local\",", ""),
      ("\"namespace_id\":\"namespace-original\"", "\"namespace_id\":null"),
      ("connection-original", ""),
      ("salesforce/0.1", "salesforce/unsupported"),
      (
        "\"connector_registration\":\"salesforce\"", "\"connector_registration\":\"other\"",
      ),
      ("https://example.invalid", "http://example.invalid"),
      ("https://example.invalid", "https://user@example.invalid"),
      ("https://example.invalid", "https://example.invalid/path"),
      ("https://example.invalid", "https://example.invalid?query"),
      ("https://example.invalid", "https://example.invalid#fragment"),
      ("https://example.invalid", "https://example.invalid\\r\\n"),
      ("https://example.invalid", "https://example.invalid\\t"),
      ("https://example.invalid", "https://"),
      (
        "\"environment\":\"local\"", "\"environment\":\"local\",\"secret_path\":\"token\"",
      ),
      (
        "\"environment\":\"local\"", "\"environment\":\"local\",\"site_key\":\"invented\"",
      ),
      ("namespace-original", "n".repeat(513)),
    ] {
    assert_true(
      admit_local_salesforce_preparation_selection(
        local_preparation_provider_wire.replace_all(old~, new=replacement),
      )
      is Err(InvalidSelection),
    )
  }
}

///|
#cfg(target="native")
fn local_preparation_account(submit : Bool, target_read : Bool) -> Bytes {
  let entries : Array[String] = []
  if submit {
    entries.push(
      (
        #|{"entry_id":"submit","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["submit"]},"exclusions":[]}
      ),
    )
  }
  if target_read {
    entries.push(
      (
        #|{"entry_id":"target-read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["connector://crm/main/r#v"]},"operation":{"any_of":["read"]},"exclusions":[]}
      ),
    )
  }
  @utf8.encode(
    "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[" +
    entries.join(",") +
    "]}",
  )
}

///|
#cfg(target="native")
test "Native preparation target read requires both current Run and checked target authority" {
  let crypto = epoch_test_crypto()
  for
    (submit, target_read, expected) in [
      (false, false, false),
      (true, false, false),
      (false, true, false),
      (true, true, true),
    ] {
    let host = policy_host_fixture(
      "preparation-read-" + submit.to_string() + "-" + target_read.to_string(),
      account_body=local_preparation_account(submit, target_read),
    )
    let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
    assert_eq(
      native_local_preparation_read_authorized(
        host, crypto, "operator", "cli", scope, "connector://crm/main/r#v",
      ),
      expected,
    )
    // Read is neither issuer authority nor mutation apply/Reviewer approval.
    for
      (resource, operation) in [
        ("credential/credential-authority-a", "issue"),
        ("connector://crm/main/r#v", "update"),
        ("run", "approve"),
      ] {
      assert_true(
        host.authorize({
          principal: "operator",
          connection: "cli",
          resource,
          operation,
        })
        is Ok(@authorization.Deny(_)),
      )
    }
    host.close().unwrap()
  }
}

///|
#cfg(target="native")
test "Native preparation current read refuses foreign scope caller target and lost adoption" {
  let host = policy_host_fixture(
    "preparation-current-read",
    account_body=local_preparation_account(true, true),
  )
  let crypto = epoch_test_crypto()
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  assert_true(
    native_local_preparation_read_authorized(
      host, crypto, "operator", "cli", scope, "connector://crm/main/r#v",
    ),
  )
  for
    (principal, connection, current_scope, resource) in [
      ("other", "cli", scope, "connector://crm/main/r#v"),
      ("operator", "other", scope, "connector://crm/main/r#v"),
      (
        "operator",
        "cli",
        "sha256:" + "a".repeat(64),
        "connector://crm/main/r#v",
      ),
      ("operator", "cli", scope, "connector://crm/main/other#v"),
    ] {
    assert_false(
      native_local_preparation_read_authorized(
        host, crypto, principal, connection, current_scope, resource,
      ),
    )
  }
  let table = @utf8.encode("client_local_adoption")
  let key = @utf8.encode("adoption")
  assert_true(
    submitted_test_remove_record(
      host.database,
      table,
      table.length(),
      key,
      key.length(),
    ),
  )
  assert_false(
    native_local_preparation_read_authorized(
      host, crypto, "operator", "cli", scope, "connector://crm/main/r#v",
    ),
  )
  assert_true(host.check_binding() is Err(CustodyLost))
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native preparation selection refuses discovery identical replacement and missing custody" {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(root).unwrap()
  for (suffix, replace) in [("replaced", true), ("missing", false)] {
    let name = "preparation-provider-" + suffix
    let file = name + ".provider.json"
    let writer = parent.create_writer(name + ".stage", 8192L).unwrap()
    writer.append(@utf8.encode(local_preparation_provider_wire)).unwrap()
    writer.seal(file).unwrap() |> ignore
    let host = policy_host_fixture(name, files=[file])
    let (original, _) = host.selected_salesforce_preparation(file).unwrap()
    assert_eq(original.body, @utf8.encode(local_preparation_provider_wire))
    assert_true(
      host.selected_salesforce_preparation("discovered.json")
      is Err(ForeignInstallation),
    )
    if replace {
      let generation = parent.inspect_generation(file).unwrap().unwrap()
      parent.reclaim_generation(file, generation).unwrap()
      let writer = parent
        .create_writer(name + ".replacement.stage", 8192L)
        .unwrap()
      writer.append(@utf8.encode(local_preparation_provider_wire)).unwrap()
      writer.seal(file).unwrap() |> ignore
    } else {
      let table = @utf8.encode("client_local_settings")
      let key = @utf8.encode("file:" + file)
      assert_true(
        submitted_test_remove_record(
          host.database,
          table,
          table.length(),
          key,
          key.length(),
        ),
      )
    }
    assert_true(host.selected_salesforce_preparation(file) is Err(Adoption(_)))
    host.close().unwrap()
    assert_true(
      host.selected_salesforce_preparation(file) is Err(Adoption(Closed)),
    )
  }
}
