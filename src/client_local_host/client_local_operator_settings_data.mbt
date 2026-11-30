///|
/// The closed fields of the existing Local operator declaration. The Native
/// CLI uses these keys with the original funded cursor and error boundary.
pub fn client_local_operator_settings_keys() -> Array[String] {
  [
    "account_id", "principal", "connection", "state_parent", "state_name", "managed_root",
    "sqlite_library", "signature_library", "submission_ttl_ms", "journal_record_limit",
    "journal_snapshot_bytes", "installation_files", "source_file", "run_file", "read_file",
    "reviewer_file", "run_policy_profile_file", "initial_host_signing", "model_http_installations",
  ]
}

///|
pub fn client_local_operator_settings_text(
  fields : @decode.ObjectView,
  key : String,
) -> String? {
  guard @decode.lookup(fields, key) is Some(value) &&
    @decode.text(value) is Ok(text) &&
    !text.is_empty() &&
    text.length() <= 4096 else {
    return None
  }
  Some(text)
}

///|
pub fn client_local_operator_journal_record_limit(records : Int64) -> Int? {
  if records < 1L || records > 2147483647L {
    return None
  }
  Some(records.to_int())
}

///|
/// Parse the existing list after the caller funds its cursor and array slots.
/// Only the shared profile selects exactly six entries.
pub fn client_local_operator_installation_files(
  selected_files : @decode.Cursor?,
) -> Array[String]? {
  let names = @shape.key_admission()
  let originals : Array[String] = []
  if selected_files is Some(files) {
    guard @decode.elements(files) is Ok(files) else { return None }
    for file in files {
      guard @decode.text(file) is Ok(name) &&
        !name.is_empty() &&
        name.length() <= 128 &&
        @shape.admit_key(names, name) else {
        return None
      }
      originals.push(name)
    }
  }
  Some(originals)
}

///|
priv struct ClientLocalSharedOperatorData {
  name : String
  account_file : String
  account_id : String
  principal : String
  connection : String
  state_parent : String
  state_name : String
  managed_root : String
  environment : String
  environment_cid : String
  run : String
  read : String
  profile : String
  installation_files : Array[String]
}

///|
fn local_operator_quantity(fields : @decode.ObjectView, key : String) -> Int64? {
  @decode.lookup(fields, key).bind(value => {
    @decode.safe_integer(value).to_option()
  })
}

///|
fn local_shared_operator_data(
  name : String,
  body : Bytes,
) -> ClientLocalSharedOperatorData? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 65536,
      max_nodes: 4096,
      max_depth: 16,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 4096,
      max_depth: 16,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "version", "native", "state_dir", "account_config",
    ])
    is Ok(root) &&
    client_local_operator_settings_text(root, "version") ==
    Some("actql-config/0.1") &&
    @decode.lookup(root, "native") is Some(native_cursor) &&
    @decode.closed_object(native_cursor, ["check_environment", "local"])
    is Ok(native) &&
    @decode.lookup(native, "local") is Some(settings) &&
    @decode.closed_object(settings, client_local_operator_settings_keys())
    is Ok(fields) &&
    @decode.lookup(native, "check_environment") is Some(environment_cursor) &&
    @decode.closed_object(environment_cursor, ["file", "evidence_bundle_cid"])
    is Ok(environment_fields) else {
    return None
  }
  let text = key => client_local_operator_settings_text(fields, key)
  guard client_local_operator_settings_text(root, "account_config")
    is Some(account_file) &&
    text("account_id") is Some(account_id) &&
    text("principal") is Some(principal) &&
    principal.length() <= 512 &&
    text("connection") is Some(connection) &&
    connection.length() <= 512 &&
    text("state_parent") is Some(state_parent) &&
    text("state_name") is Some(state_name) &&
    text("managed_root") is Some(managed_root) &&
    text("sqlite_library") is Some(_) &&
    text("signature_library") is Some(_) &&
    local_operator_quantity(fields, "submission_ttl_ms") is Some(ttl) &&
    ttl >= 1L &&
    ttl <= 86400000L &&
    local_operator_quantity(fields, "journal_record_limit").bind(
      client_local_operator_journal_record_limit,
    )
    is Some(_) &&
    local_operator_quantity(fields, "journal_snapshot_bytes") is Some(snapshot) &&
    snapshot >= 1L &&
    snapshot <= 536870912L &&
    text("run_file") is Some(run) &&
    text("read_file") is Some(read) &&
    text("run_policy_profile_file") is Some(profile) &&
    client_local_operator_installation_files(
      @decode.lookup(fields, "installation_files"),
    )
    is Some(installation_files) &&
    installation_files.length() == 6 &&
    client_local_operator_settings_text(environment_fields, "file")
    is Some(environment) &&
    client_local_operator_settings_text(
      environment_fields, "evidence_bundle_cid",
    )
    is Some(environment_cid) &&
    [
      "source_file", "reviewer_file", "initial_host_signing", "model_http_installations",
    ].all(key => @decode.lookup(fields, key) is None) else {
    return None
  }
  if @decode.lookup(root, "state_dir") is Some(path) &&
    !(@decode.text(path) is Ok(value) &&
    value == state_parent + "/" + state_name) {
    return None
  }
  Some({
    name,
    account_file,
    account_id,
    principal,
    connection,
    state_parent,
    state_name,
    managed_root,
    environment,
    environment_cid,
    run,
    read,
    profile,
    installation_files,
  })
}
