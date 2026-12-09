///|
/// Canonical nonsecret installation originals are selected by the trusted Host.
/// This checks their bytes and binding identity, not their operational truth.
pub fn issue_client_model_provider_binding(
  provider_id : String,
  installation_wire : String,
  configuration_contract_wire : String,
  configuration_wire : String,
) -> Result[@publication.RunEvidenceValue, @publication.RunEvidenceValueIssue] {
  let ids : Array[String] = []
  for
    wire in [installation_wire, configuration_contract_wire, configuration_wire] {
    guard parse_plan_identity_value(wire, 65536, 4096, 32) is Some(value) else {
      return Err(@publication.RunEvidenceInvalidWire)
    }
    let canonical = @canonical.stringify_value(value, 65536, 4096, 32) catch {
      _ => return Err(@publication.RunEvidenceInvalidWire)
    }
    if canonical != wire {
      return Err(@publication.RunEvidenceInvalidWire)
    }
    ids.push("sha256:" + @sha.hex(@utf8.encode(wire)))
  }
  try {
    let writer = @encode.writer(16384, 256, 8)
    emit_client_model_provider_binding_body(
      writer,
      provider_id,
      ids[0],
      ids[1],
      ids[2],
      None,
      (cid, writer) => @encode.string_value(writer, cid),
    )
    @publication.seal_run_evidence_value(
      "model_provider_binding",
      @encode.finish(writer),
      16384,
      256,
      8,
    )
  } catch {
    _ => Err(@publication.RunEvidenceInvalidWire)
  }
}

///|
/// Check the resolved route against the original nonsecret configuration of
/// an admitted binding. A capability caller funds these bounded reads before
/// retaining the selection. Physical installation and send approval are
/// checked separately by their original owners.
pub fn client_model_resolved_configuration_matches(
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  provider_id : String,
  selector : String,
  model_id : String,
  adapter_kind : String,
  api_mode : String,
  endpoint : String,
) -> Bool {
  guard original_client_model_provider_configuration(
      binding, provider_id, configuration_wire,
    )
    is Some(configuration) else {
    return false
  }
  client_model_configuration_route_matches(
    configuration, provider_id, selector, model_id, adapter_kind, api_mode, endpoint,
  )
}

///|
/// Read the registered SDK capability from the exact bound Task route.
/// The published status is distinct from the boolean grant used by the
/// current structured output gate. Only supported supplies that grant.
pub fn client_model_registered_sdk_structured_support(
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  provider_id : String,
  selector : String,
  model_id : String,
  api_mode : String,
  endpoint : String,
) -> (Bool, Bool)? {
  guard original_client_model_provider_configuration(
      binding, provider_id, configuration_wire,
    )
    is Some(configuration) &&
    client_model_configuration_string_matches(
      configuration, "provider_id", provider_id,
    ) &&
    client_model_configuration_string_matches(
      configuration, "adapter_kind", "ai-sdk",
    ) &&
    @canonical.object_field(configuration, "structured_routes") is Some(routes) &&
    @canonical.object_field_count(routes) is Some(count) &&
    count > 0 &&
    count <= 64 &&
    @canonical.object_field(routes, selector) is Some(route) &&
    client_model_configuration_string_matches(route, "model_id", model_id) &&
    client_model_configuration_string_matches(route, "api_mode", api_mode) &&
    client_model_configuration_string_matches(route, "endpoint", endpoint) &&
    @canonical.object_field(route, "structured_capability") is Some(capability) &&
    @canonical.object_field_count(capability) == Some(3) &&
    @canonical.object_field(capability, "operation")
    is Some(@canonical.String("structured_generate")) &&
    @canonical.object_field(capability, "adapter")
    is Some(@canonical.String(adapter)) &&
    @canonical.object_field(capability, "model")
    is Some(@canonical.String(model)) &&
    client_model_structured_support_known(adapter) &&
    client_model_structured_support_known(model) else {
    return None
  }
  Some((adapter == "supported", model == "supported"))
}

///|
fn client_model_structured_support_known(value : String) -> Bool {
  match value {
    "supported" | "experimental" | "unsupported" | "unavailable" => true
    _ => false
  }
}

///|
fn client_model_configuration_route_matches(
  configuration : @canonical.CanonicalValue,
  provider_id : String,
  selector : String,
  model_id : String,
  adapter_kind : String,
  api_mode : String,
  endpoint : String,
) -> Bool {
  for
    (field, expected) in [
      ("provider_id", provider_id),
      ("selector", selector),
      ("endpoint", endpoint),
      ("model_id", model_id),
      ("adapter_kind", adapter_kind),
      ("api_mode", api_mode),
    ] {
    if !client_model_configuration_string_matches(
        configuration, field, expected,
      ) {
      return false
    }
  }
  true
}

///|
fn client_model_configuration_string_matches(
  configuration : @canonical.CanonicalValue,
  field : String,
  expected : String,
) -> Bool {
  @canonical.object_field(configuration, field)
  is Some(@canonical.String(actual)) &&
  actual == expected
}

///|
// This borrows checked nonsecret configuration during funded installation.
// The digest is evaluated before any field can select an installed resource.
fn original_client_model_provider_configuration(
  binding : @publication.RunEvidenceValue,
  provider_id : String,
  configuration_wire : String,
) -> @canonical.CanonicalValue? {
  if @publication.run_evidence_value_name(binding) != "model_provider_binding" ||
    configuration_wire.length() > 65536 {
    return None
  }
  guard parse_plan_identity_value(
      @publication.run_evidence_value_json(binding),
      16384,
      256,
      8,
    )
    is Some(original) &&
    @canonical.object_field(original, "provider_id")
    is Some(@canonical.String(original_provider)) &&
    original_provider == provider_id &&
    @canonical.object_field(original, "configuration_cid")
    is Some(@canonical.String(configuration_cid)) else {
    return None
  }
  let configuration = parse_plan_identity_value(
    configuration_wire, 65536, 4096, 32,
  )
  if configuration is None ||
    configuration_cid != "sha256:" + @sha.hex(@utf8.encode(configuration_wire)) {
    return None
  }
  configuration
}

///|
/// Validate the name of a Model HTTP installation's environment reference.
/// The reference is configuration data. Its value is read at the physical port.
fn valid_model_http_credential_environment(name : String) -> Bool {
  if name.is_empty() || name.length() > 256 {
    return false
  }
  for index, c in name {
    if !((c >= 'A' && c <= 'Z') ||
      c == '_' ||
      (index > 0 && c >= '0' && c <= '9')) {
      return false
    }
  }
  true
}

///|
/// Validate the fixed route and credential name against a single inspection of
/// the exact configuration whose CID was retained by the Provider binding.
pub fn client_model_http_environment_configuration_matches(
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  provider_id : String,
  selector : String,
  model_id : String,
  endpoint : String,
  credential_environment : String,
) -> Bool {
  guard valid_model_http_credential_environment(credential_environment) &&
    original_client_model_provider_configuration(
      binding, provider_id, configuration_wire,
    )
    is Some(configuration) &&
    @canonical.object_field(configuration, "credential_ref") is None &&
    client_model_configuration_string_matches(
      configuration, "credential_reference", credential_environment,
    ) else {
    return false
  }
  client_model_configuration_route_matches(
    configuration, provider_id, selector, model_id, "portable-http", "chat-completions",
    endpoint,
  )
}

///|
/// Borrow a private-file reference from the same bound configuration reader
/// used for environment credentials. Native retains its own private file.
pub fn client_model_original_credential_reference(
  binding : @publication.RunEvidenceValue,
  provider_id : String,
  configuration_wire : String,
) -> String? {
  guard original_client_model_provider_configuration(
      binding, provider_id, configuration_wire,
    )
    is Some(configuration) &&
    @canonical.object_field(configuration, "credential_reference") is None &&
    @canonical.object_field(configuration, "credential_ref")
    is Some(@canonical.String(reference)) &&
    reference.has_prefix("file:") &&
    reference.length() > "file:".length() else {
    return None
  }
  Some(reference)
}

///|
// Same original field order/spelling. Measurement includes the sealer's one
// self-CID field by encoded extent only, without issuing a binding or CID.
fn[C] emit_client_model_provider_binding_body(
  writer : @encode.Writer,
  provider_id : String,
  installation : C,
  contract : C,
  configuration : C,
  self_cid : C?,
  emit_cid : (C, @encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-model-provider-binding/0.1")
  @encode.key(writer, "provider_id")
  @encode.string_value(writer, provider_id)
  @encode.key(writer, "installation_revision_cid")
  emit_cid(installation, writer)
  @encode.key(writer, "configuration_contract_cid")
  emit_cid(contract, writer)
  @encode.key(writer, "configuration_cid")
  emit_cid(configuration, writer)
  if self_cid is Some(cid) {
    @encode.key(writer, "self_cid")
    emit_cid(cid, writer)
  }
  @encode.end_object(writer)
}

///|
/// Pure construction DATA for the original binding/sealed evidence body.
/// No input contract, provider or authority has been admitted by this measure.
pub fn measure_client_model_provider_binding_construction(
  provider_id : String,
) -> (Int32, Int32, Int32)? {
  let writer = @encode.measuring_writer(16384, 256, 8) catch {
    _ => return None
  }
  emit_client_model_provider_binding_body(
    writer,
    provider_id,
    (),
    (),
    (),
    Some(()),
    measure_client_fragment_cid,
  ) catch {
    _ => return None
  }
  Some(@encode.finish_measurement_usage(writer)) catch {
    _ => None
  }
}

///|
/// Bind against the retained original compilation, not a reconstructed Run
/// admission supplied by the Host. The physical owner also checks completeness.
pub fn bind_client_model_invocation_scope(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  scope : @publication.RunEvidenceValue,
  provider : @publication.RunEvidenceValue,
  input : @publication.RunEvidenceValue,
  slots : Array[@publication.RunEvidenceValue],
  expected : @publication.ModelInvocationBoundary,
) -> Result[
  @publication.BoundModelInvocationScope,
  @publication.RunEvidenceValueIssue,
] {
  if check_client_compiled_run_definition(compiled, definition) is Err(_) {
    return Err(@publication.RunEvidenceReferenceMismatch("model_scope.run"))
  }
  @publication.bind_model_invocation_scope(
    compiled.admission,
    definition,
    scope,
    provider,
    input,
    slots,
    expected,
  )
}
