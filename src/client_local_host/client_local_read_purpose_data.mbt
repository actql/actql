///|
// Template DATA cannot reach the finite reader. It is narrowed only against
// the SAME authenticated committed Run/Result by the binding constructor.
pub(all) struct ClientLocalReadPurposeData {
  enabled : Bool
  principal : String
  connection : String
  names : ClientLocalReadNameData
  formats : Array[String]
  purpose : String
  sink : ClientLocalReadSinkData
  policy : ClientLocalReadPolicyData
  max_bytes : Int64
  max_uses : Int32
  expiry : ClientLocalReadExpiryData
}

///|
pub(all) enum ClientLocalReadNameData {
  FiniteResultNames(Array[String])
  RequestedNamedResult
  RequestedOriginalResult
}

///|
// Exactly one explicit selection. The Run alternative selects only the actual
// committed Result root, not every dependency in its retained Policy closure.
pub(all) enum ClientLocalReadPolicyData {
  ExplicitPolicyCids(Array[String])
  AcceptedRunPolicy
}

///|
/// An original destination choice only. Material still requires the actual
/// same-Host receiver and funded workspace before any read or allocation.
#derive(Eq, Debug)
pub(all) enum ClientLocalReadSinkData {
  Stdout
  Material
  File
}

///|
pub(all) enum ClientLocalReadExpiryData {
  Absolute(String)
  AcceptedRunProfile(ClientLocalReadRunRolesData)
}

///|
// Literal selectors for the original adopted files, never authorization.
pub(all) struct ClientLocalReadRunRolesData {
  profile_cid : String
  run_file : String
  retention_file : String
  store_file : String
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalReadDataIssue {
  InvalidOriginal
  InvalidLimits
  UnsupportedSink
  UnsupportedFormat
  InvalidPolicyReference
}

///|
priv suberror LocalReadDataStop {
  LocalReadDataStop(ClientLocalReadDataIssue)
}

///|
fn[T] local_read_data_decoded(
  value : Result[T, @decode.Issue],
) -> T raise LocalReadDataStop {
  match value {
    Ok(value) => value
    Err(_) => raise LocalReadDataStop(InvalidOriginal)
  }
}

///|
fn local_read_data_field(
  object : @decode.ObjectView,
  key : String,
) -> @decode.Cursor raise LocalReadDataStop {
  local_read_data_decoded(@decode.required(object, key))
}

///|
fn local_read_data_text(
  object : @decode.ObjectView,
  key : String,
  maximum : Int32,
) -> String raise LocalReadDataStop {
  let value = local_read_data_decoded(
    @decode.text(local_read_data_field(object, key)),
  )
  if value.is_empty() || value.length() > maximum || value.contains("\u{0000}") {
    raise LocalReadDataStop(InvalidOriginal)
  }
  value
}

///|
fn local_read_data_list(
  object : @decode.ObjectView,
  key : String,
  count : Int32,
  width : Int32,
) -> Array[String] raise LocalReadDataStop {
  let elements = local_read_data_decoded(
    @decode.elements(local_read_data_field(object, key)),
  )
  if elements.is_empty() || elements.length() > count {
    raise LocalReadDataStop(InvalidLimits)
  }
  let values : Array[String] = []
  for element in elements {
    let value = local_read_data_decoded(@decode.text(element))
    // Each selector is literal. There is no wildcard expansion or implicit
    // all-Result grant. Preserve Unicode and line-ending values exactly.
    if value.is_empty() ||
      value.length() > width ||
      value.contains("\u{0000}") ||
      values.contains(value) {
      raise LocalReadDataStop(InvalidOriginal)
    }
    values.push(value)
  }
  values
}

///|
fn local_read_data_quantity(
  object : @decode.ObjectView,
  key : String,
  maximum : Int64,
) -> Int64 raise LocalReadDataStop {
  let value = local_read_data_decoded(
    @decode.safe_integer(local_read_data_field(object, key)),
  )
  if value < 1L || value > maximum {
    raise LocalReadDataStop(InvalidLimits)
  }
  value
}

///|
fn local_read_data_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for index in 7..<71 {
    let unit = value[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
fn local_read_data_timestamp(value : String) -> Bool {
  // Reuse the canonical UTC timestamp Owner, including real calendar validity.
  // Parsing is not a clock, expiry decision, retention extension or grant.
  @admitted.timestamp_epoch_milliseconds(value) is Some(_)
}

///|
fn local_read_data_configuration_name(
  fields : @decode.ObjectView,
  key : String,
) -> String raise LocalReadDataStop {
  let name = local_read_data_text(fields, key, 128)
  if name == "." ||
    name == ".." ||
    name.contains("/") ||
    name.contains("\\") ||
    name.contains("\u{0000}") {
    raise LocalReadDataStop(InvalidOriginal)
  }
  name
}

///|
pub fn admit_client_local_read_purpose_data(
  text : String,
) -> Result[ClientLocalReadPurposeData, ClientLocalReadDataIssue] {
  try {
    let node = match
      @source.parse_json_bytes_preserving(@utf8.encode(text), {
        max_input_bytes: 65536,
        max_nodes: 256,
        max_depth: 8,
      }) {
      Ok(value) => value
      Err(_) => return Err(InvalidOriginal)
    }
    let cursor = local_read_data_decoded(
      @decode.admit(node, {
        max_nodes: 256,
        max_depth: 8,
        max_string_bytes: 4096,
        max_total_string_bytes: 16384,
      }),
    )
    let root = local_read_data_decoded(
      @decode.closed_object(cursor, ["version", "native"]),
    )
    if local_read_data_text(root, "version", 32) != "actql-config/0.1" {
      return Err(InvalidOriginal)
    }
    let native = local_read_data_decoded(
      @decode.closed_object(local_read_data_field(root, "native"), [
        "result_read",
      ]),
    )
    let fields = local_read_data_decoded(
      @decode.closed_object(local_read_data_field(native, "result_read"), [
        "enabled", "principal", "connection", "result_names", "result_selection",
        "formats", "purpose", "sink", "data_policy_cids", "accepted_run_policy",
        "max_bytes", "max_uses", "expires_at", "run_policy_profile_cid", "run_file",
        "retention_file", "store_file",
      ]),
    )
    let enabled = local_read_data_decoded(
      @decode.boolean(local_read_data_field(fields, "enabled")),
    )
    let sink = match local_read_data_text(fields, "sink", 16) {
      "stdout" => Stdout
      "material" => Material
      "file" => File
      _ => return Err(UnsupportedSink)
    }
    let formats = local_read_data_list(
      fields,
      "formats",
      if sink is Stdout {
        4
      } else {
        3
      },
      8,
    )
    for format in formats {
      if format != "json" &&
        format != "jsonl" &&
        format != "csv" &&
        !(format == "arrow" && sink is Stdout) {
        return Err(UnsupportedFormat)
      }
    }
    let expiry = match
      (
        @decode.lookup(fields, "expires_at"),
        @decode.lookup(fields, "run_policy_profile_cid"),
        @decode.lookup(fields, "run_file"),
        @decode.lookup(fields, "retention_file"),
        @decode.lookup(fields, "store_file"),
      ) {
      (Some(_), None, None, None, None) => {
        let expires_at = local_read_data_text(fields, "expires_at", 24)
        if !local_read_data_timestamp(expires_at) {
          return Err(InvalidOriginal)
        }
        Absolute(expires_at)
      }
      (None, Some(_), Some(_), Some(_), Some(_)) => {
        let cid = local_read_data_text(fields, "run_policy_profile_cid", 71)
        if !local_read_data_cid(cid) {
          return Err(InvalidPolicyReference)
        }
        AcceptedRunProfile({
          profile_cid: cid,
          run_file: local_read_data_configuration_name(fields, "run_file"),
          retention_file: local_read_data_configuration_name(
            fields, "retention_file",
          ),
          store_file: local_read_data_configuration_name(fields, "store_file"),
        })
      }
      _ => return Err(InvalidOriginal)
    }
    let policy = match
      (
        @decode.lookup(fields, "data_policy_cids"),
        @decode.lookup(fields, "accepted_run_policy"),
      ) {
      (Some(_), None) => {
        let cids = local_read_data_list(fields, "data_policy_cids", 16, 71)
        for cid in cids {
          if !local_read_data_cid(cid) {
            return Err(InvalidPolicyReference)
          }
        }
        ExplicitPolicyCids(cids)
      }
      (None, Some(value)) if expiry is AcceptedRunProfile(_) => {
        if !local_read_data_decoded(@decode.boolean(value)) {
          return Err(InvalidOriginal)
        }
        AcceptedRunPolicy
      }
      _ => return Err(InvalidOriginal)
    }
    let names = match
      (
        @decode.lookup(fields, "result_names"),
        @decode.lookup(fields, "result_selection"),
      ) {
      (Some(_), None) =>
        FiniteResultNames(local_read_data_list(fields, "result_names", 16, 128))
      (None, Some(value)) => {
        let selected = local_read_data_decoded(
          @decode.closed_object(value, ["authority", "kind"]),
        )
        if local_read_data_text(selected, "kind", 32) !=
          "requested_original_result" {
          return Err(InvalidOriginal)
        }
        if !(expiry is AcceptedRunProfile(_)) {
          return Err(InvalidOriginal)
        }
        match local_read_data_text(selected, "authority", 32) {
          "named_result_read" => RequestedNamedResult
          "original_result_read" => RequestedOriginalResult
          _ => return Err(InvalidOriginal)
        }
      }
      _ => return Err(InvalidOriginal)
    }
    Ok({
      enabled,
      principal: local_read_data_text(fields, "principal", 512),
      connection: local_read_data_text(fields, "connection", 512),
      names,
      formats,
      purpose: local_read_data_text(fields, "purpose", 256),
      sink,
      policy,
      max_bytes: local_read_data_quantity(fields, "max_bytes", 536870912L),
      max_uses: local_read_data_quantity(fields, "max_uses", 1024L).to_int(),
      expiry,
    })
  } catch {
    LocalReadDataStop(issue) => Err(issue)
  }
}
