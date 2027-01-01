///|
#derive(Eq, Debug)
pub(all) enum RunReceiptIssuanceIssue {
  ReceiptIssuanceWrongContract(String)
  ReceiptIssuanceReferenceMismatch(String)
  ReceiptIssuanceInventoryMismatch(String)
  ReceiptIssuanceDuplicateBinding(String)
  ReceiptIssuanceInvalidBinding(String)
  ReceiptIssuanceEncoding
  ReceiptIssuanceContract(PublicationContractIssue)
  ReceiptIssuanceChain(RunPublicationChainIssue)
}

///|
priv struct ReceiptBinding {
  name : String
  digest : String
}

///|
fn receipt_sorted_cids(
  values : ArrayView[String],
  field : String,
) -> Result[Array[String], RunReceiptIssuanceIssue] {
  let output : Array[String] = []
  for value in values {
    if !valid_contract_cid(value) {
      return Err(ReceiptIssuanceReferenceMismatch(field))
    }
    if output.contains(value) {
      return Err(ReceiptIssuanceInventoryMismatch(field))
    }
    output.push(value)
  }
  output.sort_by(@canonical.compare_utf16)
  Ok(output)
}

///|
fn receipt_bindings(
  names : ArrayView[String],
  digests : ArrayView[String],
) -> Result[Array[ReceiptBinding], RunReceiptIssuanceIssue] {
  if names.length() != digests.length() {
    return Err(ReceiptIssuanceInventoryMismatch("bindings"))
  }
  let output : Array[ReceiptBinding] = []
  for index = 0; index < names.length(); index = index + 1 {
    let name = names[index]
    let digest = digests[index]
    if name.is_empty() || !valid_digest(digest) {
      return Err(ReceiptIssuanceInvalidBinding(name))
    }
    if output.any(binding => binding.name == name) {
      return Err(ReceiptIssuanceDuplicateBinding(name))
    }
    output.push({ name, digest, })
  }
  output.sort_by((left, right) => {
    @canonical.compare_utf16(left.name, right.name)
  })
  Ok(output)
}

///|
fn receipt_source_identities(
  sources : ArrayView[RunEvidenceValue],
) -> Result[Array[String], RunReceiptIssuanceIssue] {
  let output : Array[String] = []
  for source in sources {
    if source.name != "source_evidence" {
      return Err(ReceiptIssuanceWrongContract("source_evidence"))
    }
    // Source evidence is ordered by occurrence. Aliases may capture the
    // same content at the same instant. The issuer compares the complete
    // vector, including repeated CIDs, with the original observation.
    output.push(source.identity)
  }
  Ok(output)
}

///|
fn receipt_model_identities(
  models : ArrayView[RunEvidenceValue],
) -> Result[Array[String], RunReceiptIssuanceIssue] {
  let output : Array[String] = []
  for model in models {
    if model.name != "model_invocation_evidence" {
      return Err(ReceiptIssuanceWrongContract("model_invocation_evidence"))
    }
    if output.contains(model.identity) {
      return Err(ReceiptIssuanceInventoryMismatch("model_invocation_evidence"))
    }
    output.push(model.identity)
  }
  output.sort_by(@canonical.compare_utf16)
  Ok(output)
}

///|
fn receipt_derivation_identities(
  artifacts : ArrayView[PublicationContract],
) -> Result[Array[String], RunReceiptIssuanceIssue] {
  let output : Array[String] = []
  for artifact in artifacts {
    guard @json.object_field(artifact.value, "provenance_evidence_cids")
      is Some(value) &&
      evidence_string_array(value) is Some(identities) else {
      return Err(ReceiptIssuanceInventoryMismatch("provenance_evidence_cids"))
    }
    for identity in identities {
      if !output.contains(identity) {
        output.push(identity)
      }
    }
  }
  output.sort_by(@canonical.compare_utf16)
  Ok(output)
}

///|
fn emit_receipt_string_array(
  writer : @encode.Writer,
  values : Array[String],
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  for value in values {
    @encode.string_value(writer, value)
  }
  @encode.end_array(writer)
}

///|
pub(all) struct EffectFreeRunReceiptViews {
  definitions : ArrayView[PublicationContract]
  artifacts : ArrayView[PublicationContract]
  binding_names : ArrayView[String]
  binding_digests : ArrayView[String]
  source_evidence : ArrayView[RunEvidenceValue]
  model_evidence : ArrayView[RunEvidenceValue]
  barrier_attempt_receipt_cids : ArrayView[String]
  content_generations : ArrayView[BoundContentGeneration]
}

///|
/// Issue the one final Effect-free Run Receipt from admitted Run evidence and
/// the complete Result Manifest. The issuer derives embedded inventories and
/// evidence references instead of accepting a caller-authored Receipt body.
pub fn issue_effect_free_run_receipt(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  invocation : PublicationContract,
  observation : RunEvidenceValue,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  normalization_journal : RunEvidenceValue,
  binding_names : Array[String],
  binding_digests : Array[String],
  source_evidence : Array[RunEvidenceValue],
  model_evidence : Array[RunEvidenceValue],
  barrier_attempt_receipt_cids : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  content_generations~ : Array[BoundContentGeneration] = [],
  funding~ : ((Int64) -> Bool, (Int32, Int32, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[PublicationContract, RunReceiptIssuanceIssue] {
  issue_effect_free_run_receipt_selected(
    admission,
    run_definition,
    invocation,
    observation,
    manifest,
    normalization_journal,
    () => {
      definitions: definitions[:],
      artifacts: artifacts[:],
      binding_names: binding_names[:],
      binding_digests: binding_digests[:],
      source_evidence: source_evidence[:],
      model_evidence: model_evidence[:],
      barrier_attempt_receipt_cids: barrier_attempt_receipt_cids[:],
      content_generations: content_generations[:],
    },
    max_wire_bytes,
    max_nodes,
    max_depth,
    funding,
  )
}

///|
pub fn issue_effect_free_run_receipt_from_views(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  invocation : PublicationContract,
  observation : RunEvidenceValue,
  manifest : PublicationContract,
  normalization_journal : RunEvidenceValue,
  views : EffectFreeRunReceiptViews,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, RunReceiptIssuanceIssue] {
  issue_effect_free_run_receipt_selected(
    admission,
    run_definition,
    invocation,
    observation,
    manifest,
    normalization_journal,
    () => views,
    max_wire_bytes,
    max_nodes,
    max_depth,
    None,
  )
}

///|
fn issue_effect_free_run_receipt_selected(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  invocation : PublicationContract,
  observation : RunEvidenceValue,
  manifest : PublicationContract,
  normalization_journal : RunEvidenceValue,
  current_views : () -> EffectFreeRunReceiptViews,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  funding : ((Int64) -> Bool, (Int32, Int32, Int32, Int32, Int32) -> Bool)?,
) -> Result[PublicationContract, RunReceiptIssuanceIssue] {
  if run_definition.name != "run_definition" ||
    invocation.name != "run_invocation" ||
    manifest.name != "result_manifest" {
    return Err(ReceiptIssuanceWrongContract("root"))
  }
  if observation.name != "observation_set" {
    return Err(ReceiptIssuanceWrongContract("observation_set"))
  }
  if normalization_journal.name != "normalization_journal" {
    return Err(ReceiptIssuanceWrongContract("normalization_journal"))
  }
  guard contract_string(admission.compiled_plan, "compiler_version")
    is Some(compiler_version) &&
    contract_string(admission.compiled_plan, "aoa_ir_version")
    is Some(aoa_ir_version) &&
    contract_string(admission.compiled_plan, "program_semantics_cid")
    is Some(program_semantics_cid) &&
    contract_string(admission.compiled_plan, "aoa_logical_cid")
    is Some(aoa_logical_cid) else {
    return Err(ReceiptIssuanceReferenceMismatch("compiled_plan"))
  }
  let initial = current_views()
  let selected = if funding is Some((before_inventory, _)) {
    let slots = (views : EffectFreeRunReceiptViews) => {
      let {
        definitions,
        artifacts,
        binding_names,
        binding_digests,
        source_evidence,
        model_evidence,
        barrier_attempt_receipt_cids,
        content_generations,
      } = views
      let mut size = definitions.length().to_int64() +
        artifacts.length().to_int64() +
        binding_names.length().to_int64() +
        binding_digests.length().to_int64() +
        source_evidence.length().to_int64() +
        model_evidence.length().to_int64() +
        barrier_attempt_receipt_cids.length().to_int64() +
        content_generations.length().to_int64()
      for name in ["source_evidence_cids", "content_generation_cids"] {
        if @json.object_field(observation.value, name)
          is Some(@json.Array(items)) {
          size += @json.array_count(items).to_int64()
        }
      }
      for artifact in artifacts {
        if @json.object_field(artifact.value, "provenance_evidence_cids")
          is Some(@json.Array(items)) {
          size += @json.array_count(items).to_int64()
        }
      }
      size
    }
    let size = slots(initial)
    if !before_inventory(size) {
      return Err(ReceiptIssuanceEncoding)
    }
    let funded = current_views()
    if slots(funded) != size {
      return Err(ReceiptIssuanceInventoryMismatch("funded_inputs"))
    }
    funded
  } else {
    initial
  }
  let {
    definitions,
    artifacts,
    binding_names,
    binding_digests,
    source_evidence,
    model_evidence,
    barrier_attempt_receipt_cids,
    content_generations,
  } = selected
  match
    validate_run_publication_chain_from_views(
      run_definition, invocation, definitions, artifacts, manifest, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(ReceiptIssuanceChain(issue))
  }
  if contract_string(run_definition, "compiled_plan_cid") !=
    Some(admission.compiled_plan_cid) ||
    contract_string(run_definition, "invocation_template_cid") !=
    Some(admission.template.identity) ||
    contract_string(run_definition, "authorization_context_cid") !=
    Some(admission.authorization_context_cid) {
    return Err(ReceiptIssuanceReferenceMismatch("run_definition"))
  }
  if contract_string(invocation, "invocation_template_cid") !=
    Some(admission.template.identity) ||
    contract_string(invocation, "observation_set_cid") !=
    Some(observation.identity) ||
    contract_string_from_value(observation.value, "invocation_template_cid") !=
    Some(admission.template.identity) {
    return Err(ReceiptIssuanceReferenceMismatch("invocation"))
  }
  guard contract_string_from_value(
      admission.template.value,
      "program_definition_cid",
    )
    is Some(program_definition_cid) &&
    contract_string_from_value(
      admission.template.value,
      "check_environment_cid",
    )
    is Some(check_environment_cid) &&
    contract_string_from_value(observation.value, "consistency")
    is Some(cross_source_consistency) &&
    @json.object_field(observation.value, "source_evidence_cids")
    is Some(observation_source_value) &&
    evidence_string_array(observation_source_value)
    is Some(observation_source_cids) &&
    @json.object_field(manifest.value, "results") is Some(result_artifacts) else {
    return Err(ReceiptIssuanceReferenceMismatch("embedded_evidence"))
  }
  for definition in definitions {
    if contract_string(definition, "program_definition_cid") !=
      Some(program_definition_cid) {
      return Err(ReceiptIssuanceReferenceMismatch("program_definition_cid"))
    }
  }
  // Once funded, the selected evidence vector belongs to this issuer through
  // validation and both emissions. A later hook cannot replace its entries.
  let owned_sources = if funding is Some(_) {
    Some(source_evidence.to_owned())
  } else {
    None
  }
  let source_evidence = match owned_sources {
    Some(values) => values[:]
    None => source_evidence
  }
  let source_cids = match receipt_source_identities(source_evidence) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if source_cids != observation_source_cids {
    return Err(ReceiptIssuanceReferenceMismatch("source_evidence_cids"))
  }
  let model_cids = match receipt_model_identities(model_evidence) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let bindings = match receipt_bindings(binding_names, binding_digests) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let content_cids = match
    receipt_content_identities(
      content_generations,
      admission.template.identity,
      run_definition.identity,
      observation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let barriers = match
    receipt_sorted_cids(
      barrier_attempt_receipt_cids, "barrier_attempt_receipt_cids",
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let derivations = match receipt_derivation_identities(artifacts) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let emit = fn(writer : @encode.Writer) raise @encode.EncodeFailure {
    emit_effect_free_run_receipt_body(
      aoa_ir_version,
      aoa_logical_cid,
      derivations.length(),
      index => derivations[index],
      barriers,
      bindings,
      check_environment_cid,
      admission.compiled_plan_cid,
      compiler_version,
      cross_source_consistency,
      content_cids,
      model_cids,
      source_cids,
      invocation.identity,
      normalization_journal.identity,
      observation.value,
      observation.identity,
      admission.prepared.value,
      program_definition_cid,
      program_semantics_cid,
      Some(result_artifacts),
      Some(manifest.value),
      manifest.identity,
      admission.authorization.value,
      source_evidence,
      writer,
    )
  }
  let (body_bytes, body_nodes, body_depth) = if funding
    is Some((_, before_material)) {
    let (geometry, keys, largest_key) = try {
      let measure = @encode.construction_key_measuring_writer(
        max_wire_bytes, max_nodes, max_depth,
      )
      defer @encode.cancel_writer(measure)
      emit(measure)
      @encode.finish_construction_key_measurement(measure)
    } catch {
      _ => return Err(ReceiptIssuanceEncoding)
    }
    let { bytes, nodes, depth, .. } = geometry
    if !before_material(bytes, nodes, depth, keys, largest_key) {
      return Err(ReceiptIssuanceEncoding)
    }
    (bytes, nodes, depth)
  } else {
    (max_wire_bytes, max_nodes, max_depth)
  }
  let body = try {
    let writer = @encode.writer(body_bytes, body_nodes, body_depth)
    defer @encode.cancel_writer(writer)
    emit(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(ReceiptIssuanceEncoding)
  }
  match
    seal_publication_contract(
      "run_receipt", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(ReceiptIssuanceContract(issue))
  }
}

///|
fn emit_receipt_optional_value(
  value : @json.CanonicalValue?,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Some(value) => @json.emit_value(value, writer)
    None => @encode.null_value(writer)
  }
}

///|
/// Actual issuance and capacity measurement share every field and nested slot.
/// None means a four-byte measurement slot, never an issued successful value.
fn emit_effect_free_run_receipt_body(
  aoa_ir_version : String,
  aoa_logical_cid : String,
  derivation_count : Int32,
  derivation_at : (Int32) -> String,
  barriers : Array[String],
  bindings : Array[ReceiptBinding],
  check_environment_cid : String,
  compiled_plan_cid : String,
  compiler_version : String,
  cross_source_consistency : String,
  content_cids : Array[String],
  model_cids : Array[String],
  source_cids : Array[String],
  invocation_cid : String,
  normalization_journal_cid : String,
  observation_value : @json.CanonicalValue,
  observation_cid : String,
  prepared_value : @json.CanonicalValue,
  program_definition_cid : String,
  program_semantics_cid : String,
  result_artifacts : @json.CanonicalValue?,
  manifest_value : @json.CanonicalValue?,
  manifest_cid : String,
  authorization_value : @json.CanonicalValue,
  source_evidence : ArrayView[RunEvidenceValue],
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "aoa_ir_version")
  @encode.string_value(writer, aoa_ir_version)
  @encode.key(writer, "aoa_logical_cid")
  @encode.string_value(writer, aoa_logical_cid)
  @encode.key(writer, "artifact_derivation_evidence_cids")
  @encode.begin_array(writer)
  for index in 0..<derivation_count {
    @encode.string_value(writer, derivation_at(index))
  }
  @encode.end_array(writer)
  @encode.key(writer, "barrier_attempt_receipt_cids")
  emit_receipt_string_array(writer, barriers)
  @encode.key(writer, "bindings")
  @encode.begin_array(writer)
  for binding in bindings {
    @encode.begin_object(writer)
    @encode.key(writer, "name")
    @encode.string_value(writer, binding.name)
    @encode.key(writer, "sha256")
    @encode.string_value(writer, binding.digest)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "check_environment_cid")
  @encode.string_value(writer, check_environment_cid)
  @encode.key(writer, "compiled_plan_cid")
  @encode.string_value(writer, compiled_plan_cid)
  @encode.key(writer, "compiler_version")
  @encode.string_value(writer, compiler_version)
  @encode.key(writer, "cross_source_consistency")
  @encode.string_value(writer, cross_source_consistency)
  @encode.key(writer, "external_observation_evidence")
  @encode.begin_array(writer)
  for identity in content_cids {
    @encode.begin_object(writer)
    @encode.key(writer, "evidence_cid")
    @encode.string_value(writer, identity)
    @encode.key(writer, "kind")
    @encode.string_value(writer, "content_generation")
    @encode.end_object(writer)
  }
  for identity in model_cids {
    @encode.begin_object(writer)
    @encode.key(writer, "evidence_cid")
    @encode.string_value(writer, identity)
    @encode.key(writer, "kind")
    @encode.string_value(writer, "model_invocation")
    @encode.end_object(writer)
  }
  for identity in source_cids {
    @encode.begin_object(writer)
    @encode.key(writer, "evidence_cid")
    @encode.string_value(writer, identity)
    @encode.key(writer, "kind")
    @encode.string_value(writer, "source_lookup")
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "invocation_cid")
  @encode.string_value(writer, invocation_cid)
  @encode.key(writer, "normalization_journal_cid")
  @encode.string_value(writer, normalization_journal_cid)
  @encode.key(writer, "observation_set")
  @json.emit_value(observation_value, writer)
  @encode.key(writer, "observation_set_cid")
  @encode.string_value(writer, observation_cid)
  @encode.key(writer, "prepared_invocation")
  @json.emit_value(prepared_value, writer)
  @encode.key(writer, "program_definition_cid")
  @encode.string_value(writer, program_definition_cid)
  @encode.key(writer, "program_semantics_cid")
  @encode.string_value(writer, program_semantics_cid)
  @encode.key(writer, "result_artifacts")
  emit_receipt_optional_value(result_artifacts, writer)
  @encode.key(writer, "result_manifest")
  emit_receipt_optional_value(manifest_value, writer)
  @encode.key(writer, "result_manifest_cid")
  @encode.string_value(writer, manifest_cid)
  @encode.key(writer, "run_authorization")
  @json.emit_value(authorization_value, writer)
  @encode.key(writer, "source_evidence")
  @encode.begin_array(writer)
  for source in source_evidence {
    @json.emit_value(source.value, writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "source_evidence_cids")
  emit_receipt_string_array(writer, source_cids)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-run-receipt/0.1")
  @encode.end_object(writer)
}
