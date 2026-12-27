///|
/// The closed fields of the existing Local operator declaration. The Native
/// CLI uses these keys with the original funded cursor and error boundary.
pub fn client_local_operator_settings_keys() -> Array[String] {
  [
    "account_id", "principal", "connection", "state_parent", "state_name", "managed_root",
    "sqlite_library", "signature_library", "submission_ttl_ms", "journal_record_limit",
    "journal_snapshot_bytes", "installation_files", "source_file", "run_file", "read_file",
    "reviewer_file", "run_policy_profile_file", "initial_host_signing", "model_http_installations",
    "effect_http_installation", "model_authorization_file", "source_acquisition_answering_authorities",
    "effect_review_readers", "read_answering_authorities", "upstream_model_outputs",
    "sourceNamespace", "sourceSelectorNamespace",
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
pub fn client_local_operator_journal_record_limit(records : Int64) -> Int32? {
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
