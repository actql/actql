///|
/// Bound a preserving JSON parse and indexed admission before either allocates.
/// The Host reserves its own representation against this inventory.
pub fn portable_model_http_configuration_construction_extent(
  bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  normalize_keys~ : Bool = false,
) -> @relation.PreparationRepresentationUnits? {
  if bytes <= 0 || bytes > max_bytes || max_nodes < 1 || max_depth < 1 {
    return None
  }
  // Every JSON node consumes at least one byte from the same input.
  let nodes = Int32::min(max_nodes, bytes)
  let depth = Int32::min(max_depth, nodes)
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(parse) &&
    @source.json_construction_extent(bytes, nodes, depth, normalize_keys~)
    is Some(source) &&
    @source.json_literal_construction_extent(bytes, nodes, depth)
    is Some(literal) else {
    return None
  }
  Some({
    record_headers: parse.record_headers +
    source.record_headers -
    literal.record_headers +
    24L,
    reference_slots: parse.reference_slots +
    source.reference_slots -
    literal.reference_slots +
    40L,
    scalar_words: parse.scalar_words +
    source.scalar_words -
    literal.scalar_words +
    24L,
    // Include the UTF-8 decode destination before it becomes a String.
    owned_utf16_units: parse.owned_utf16_units +
    source.owned_utf16_units -
    literal.owned_utf16_units +
    bytes.to_int64(),
    owned_wire_bytes: 0L,
  })
}

///|
fn read_portable_model_http_configuration_value(
  body : Bytes,
  limits : @environment.Limits,
) -> @decode.Cursor? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    })
    is Ok(value) else {
    return None
  }
  Some(value)
}

///|
/// Read nonsecret route data from a previously selected installation file.
/// The caller funds parsing and supplies the adopted file identities.
/// Provider binding, credential custody and dispatch remain separate.
pub fn read_portable_model_http_chat_file_route(
  body : Bytes,
  provider_id : String,
  revision_cid : String,
  contract_cid : String,
  profile_cid : String,
  credential_file : String,
  limits : @environment.Limits,
) -> ResolvedStructuredModel? {
  guard read_portable_model_http_configuration_value(body, limits)
    is Some(value) &&
    @decode.open_object(value) is Ok(object) &&
    @decode.lookup(object, "credential_reference") is None else {
    return None
  }
  for
    (field, expected) in [
      ("installation_revision_cid", revision_cid),
      ("configuration_contract_cid", contract_cid),
      ("response_profile_cid", profile_cid),
      ("credential_ref", "file:" + credential_file),
      ("provider_id", provider_id),
      ("adapter_kind", "portable-http"),
    ] {
    guard @decode.lookup(object, field) is Some(original) &&
      @decode.text(original) == Ok(expected) else {
      return None
    }
  }
  guard @decode.lookup(object, "api_mode").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(api_mode) &&
    portable_generation_http_mode(api_mode) is Some(_) &&
    @decode.lookup(object, "selector").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(selector) &&
    !selector.is_empty() &&
    @decode.lookup(object, "model_id").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(model_id) &&
    !model_id.is_empty() &&
    @decode.lookup(object, "endpoint").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(endpoint) &&
    endpoint.has_prefix("https://") else {
    return None
  }
  if endpoint.split_once("?") is Some((_, query)) && !query.is_empty() {
    return None
  }
  Some({
    selector,
    model_id,
    adapter_kind: "portable-http",
    api_mode,
    endpoint,
  })
}

///|
/// Read the closed bundle used by the existing execution and dependency
/// readers. The embedded documents stay as original wire data.
pub fn read_portable_model_http_execution_wires(
  bytes : Bytes,
  limits : @environment.Limits,
) -> (String, String, String, String, String)? {
  guard read_portable_model_http_configuration_value(bytes, limits)
    is Some(value) &&
    @decode.closed_object(value, [
      "contract_cid", "contract", "prompt", "retry_policy", "backoff",
    ])
    is Ok(fields) &&
    @decode.lookup(fields, "contract_cid") is Some(cid) &&
    @decode.text(cid) is Ok(cid) &&
    @decode.lookup(fields, "contract") is Some(contract) &&
    @decode.text(contract) is Ok(contract) &&
    @decode.lookup(fields, "prompt") is Some(prompt) &&
    @decode.text(prompt) is Ok(prompt) &&
    @decode.lookup(fields, "retry_policy") is Some(retry) &&
    @decode.text(retry) is Ok(retry) &&
    @decode.lookup(fields, "backoff") is Some(backoff) &&
    @decode.text(backoff) is Ok(backoff) else {
    return None
  }
  Some((cid, contract, prompt, retry, backoff))
}

///|
pub(all) enum PortableModelHttpExecutionIssue {
  Capacity
  InvalidBundle
  Execution(@publication_host.ClientInferPlanGraphIssue)
  Dependencies(@environment.ModelDependencyIssue)
}
