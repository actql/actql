///|
/// A checked Result port of the same captured Effect computation. This
/// retains the issuer's Artifact and Manifest as borrows, never a new Result.
struct ClientInferEffectResultReaderOriginal {
  occurrence : ClientInferOccurrence
  import_index : Int32
  artifact : ClientEffectLocalResultArtifact
  manifest : ClientEffectLocalManifest
}

///|
pub fn prepare_client_infer_effect_result_reader(
  occurrence : ClientInferOccurrence,
  import_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> ClientInferEffectResultReaderOriginal? {
  let invocation = artifact.invocation
  let owner = invocation.owner
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard physical_equal(
      occurrence.owner.graph,
      @strategy.checked_effect_computation_graph(owner.graph),
    ) &&
    @checked.unit_result_import_at(program, occurrence.stage, import_index)
    is Some(interface) &&
    artifact.source is ResultSource(_, definition) &&
    interface.producer_unit_definition_cid == definition.unit_definition_cid &&
    interface.result_name == definition.result_name &&
    invocation.unit < occurrence.stage &&
    client_effect_local_artifact_matches_computation(artifact, owner) &&
    physical_equal(manifest.invocation, invocation) &&
    physical_equal(manifest.owner, owner) &&
    manifest.artifacts.any(original => physical_equal(original, artifact)) else {
    return None
  }
  Some({ occurrence, import_index, artifact, manifest, })
}

///|
pub fn client_infer_effect_result_reader_retained(
  reader : ClientInferEffectResultReaderOriginal,
) -> Bool {
  client_effect_local_artifact_matches_computation(
    reader.artifact,
    reader.artifact.invocation.owner,
  )
}

///|
/// Admit the port only after the actual model prefix has bound its original
/// managed output to this Artifact. The prepared reader alone grants no send.
pub fn client_infer_call_scope_matches_effect_result_reader(
  scope : ClientInferCallScope,
  reader : ClientInferEffectResultReaderOriginal,
  index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
  saved : ClientInferSavedCallScope?,
) -> Bool {
  guard index == reader.import_index &&
    client_infer_occurrence_matches_plan(reader.occurrence, scope.plan) &&
    physical_equal(reader.occurrence.owner, scope.owner) &&
    physical_equal(artifact, reader.artifact) &&
    physical_equal(manifest, reader.manifest) else {
    return false
  }
  match saved {
    Some(original) =>
      saved_model_retained_result_matches(
        scope, original, index, artifact, manifest,
      )
    None =>
      scope.saved_origin is None &&
      scope.original_result_inputs.get(index) is Some(original) &&
      scope.result_inputs.get(index) is Some(input) &&
      physical_equal(input, original) &&
      input.original is Effect(bound, issued) &&
      physical_equal(bound, artifact) &&
      physical_equal(issued, manifest) &&
      client_infer_effect_result_reader_retained(reader)
  }
}

///|
/// The Model's own admitted floor and the exact Effect Result it produced.
struct ClientEffectModelEgressOriginal {
  plan : ClientInferPlanGraph
  artifact : ClientEffectLocalResultArtifact
  manifest : ClientEffectLocalManifest
  classification : @environment.DataClassification
}

///|
pub fn client_effect_model_egress_original_classification(
  original : ClientEffectModelEgressOriginal,
) -> @environment.DataClassification {
  original.classification
}

///|
/// Verify the completed Model receipt, acquisition and export that issued
/// the preconsumer Artifact. The Effect issuer checks the managed lineage
/// of a suffix export.
pub fn verify_client_effect_model_egress_original(
  admission : ClientInferEgressAdmission,
  acquired : ClientEffectModelAcquiredEvidence,
  outcome : @execution.CompletedRelationExportReceipt,
  output : @execution.CompletedOutput,
  exported : @strategy.CapturedEffectLocalResultExport,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Result[ClientEffectModelEgressOriginal, ClientInferEgressIssue] {
  let call = acquired.call_scope
  let invocation = acquired.invocation
  let outcome_current = () => {
    @execution.completed_relation_export_is_unprojected(outcome) &&
    @execution.completed_relation_export_original_source(outcome)
    is Some(original) &&
    @execution.completed_output_matches_port(
      original,
      call.plan.occurrence.preparation,
      @pipeline.Step(call.source_ordinal),
    ) &&
    @execution.completed_output_available(original) &&
    client_model_observation_matches_receipt(call, acquired.model, outcome) &&
    client_infer_result_input_inventory_current(call)
  }
  guard physical_equal(artifact.invocation, invocation) &&
    physical_equal(manifest.invocation, invocation) &&
    artifact.scope is Some(scope) &&
    physical_equal(scope, acquired.scope) &&
    manifest.artifacts.any(original => physical_equal(original, artifact)) &&
    client_infer_egress_matches_scope(admission, call) &&
    outcome_current() &&
    model_result_original_export_matches(
      invocation.owner,
      artifact.custody,
      exported,
      acquired,
      output,
      artifact.export_receipt,
    ) else {
    return Err(ForeignOwner)
  }
  check_client_infer_egress_observation(admission).bind(_ => {
    if !client_effect_local_artifact_matches_computation(
        artifact,
        invocation.owner,
      ) ||
      !outcome_current() {
      return Err(ForeignOwner)
    }
    Ok({
      plan: call.plan,
      artifact,
      manifest,
      classification: admission.classification,
    })
  })
}

///|
/// Repeat neither output issuance nor the original policy evaluation. The
/// common pending resolver compares the same declaration and live floor.
pub fn resolve_client_infer_effect_pending_egress(
  pending : ClientInferPendingEgress,
  receiving : ClientInferPlanGraph,
  members : Array[
    (
      ClientInferEffectResultReaderOriginal,
      ClientEffectModelEgressOriginal,
      @environment.DataClassification,
    ),
  ],
  installed_current : () -> Bool,
) -> Result[ClientInferEgressAdmission, ClientInferEgressIssue] {
  resolve_client_infer_pending_egress_original(
    pending,
    receiving,
    members,
    installed_current,
    entry => {
      let (reader, producer, declared) = entry
      if physical_equal(reader.artifact, producer.artifact) &&
        physical_equal(reader.manifest, producer.manifest) &&
        client_infer_effect_result_reader_retained(reader) {
        Some(
          (
            reader.occurrence,
            reader.import_index,
            producer.plan,
            producer.classification,
            declared,
          ),
        )
      } else {
        None
      }
    },
  )
}
