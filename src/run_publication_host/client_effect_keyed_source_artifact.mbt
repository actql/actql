///|
/// Artifact from the actual completed Source-only keyed Unit. The canonical
/// receipt and checked producer Result are independent of its Source inputs.
pub fn issue_keyed_source_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectKeyedSourceUnit,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  run_invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  build_keyed_source_client_effect_local_result_artifact(
    owner,
    EffectInputs(inputs),
    exported,
    acquired,
    definition,
    receipt,
    admission,
    run_definition,
    Some((run_invocation, observation)),
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn issue_keyed_source_client_effect_unit_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectKeyedSourceUnit,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  run_invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  build_keyed_source_client_effect_local_result_artifact(
    owner,
    AcquiredUnit(inputs),
    exported,
    acquired,
    definition,
    receipt,
    admission,
    run_definition,
    Some((run_invocation, observation)),
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn build_keyed_source_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  exported : @strategy.CapturedEffectLocalResultExport,
  acquired : ClientEffectKeyedSourceUnit,
  definition : ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  final_context : (
    @publication.PublicationContract,
    @publication.RunEvidenceValue,
  )?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  let invocation = acquired.invocation
  if !effect_unit_export_matches_owner(owner, custody, invocation, exported) {
    return Err(ForeignOwner)
  }
  // Keep the original check order and availability callbacks. These are
  // distinct failures: stale Source invocation, another Run's input custody,
  // and a foreign export receipt must not collapse into one opaque issue.
  if !client_effect_keyed_source_unit_current(acquired) {
    return Err(ForeignInvocation)
  }
  if !(match custody {
      EffectInputs(inputs) =>
        @strategy.captured_effect_inputs_match_run(inputs, acquired.host)
      AcquiredUnit(inputs) =>
        @strategy.captured_effect_local_unit_inputs_match_run(
          inputs,
          acquired.host,
        )
    }) {
    return Err(ForeignRun)
  }
  if !(match custody {
      EffectInputs(inputs) =>
        @strategy.captured_effect_local_result_export_matches_receipt(
          inputs, exported, receipt,
        )
      AcquiredUnit(inputs) =>
        @strategy.captured_effect_local_unit_result_export_matches_receipt(
          inputs, exported, receipt,
        )
    }) {
    return Err(ForeignExport)
  }
  let borrow = @strategy.captured_effect_local_result_borrow(
    @strategy.captured_effect_local_result_export_result(exported),
  )
  let context = match
    effect_local_export_context(
      owner, custody, borrow, invocation, definition, admission, run_definition,
      final_context,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  finish_effect_unit_artifact(
    acquired,
    keyed_effect_relations,
    None,
    acquired.retention,
    acquired.scope,
    custody,
    borrow,
    definition,
    invocation,
    receipt,
    context,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn client_effect_keyed_source_public_result_evidence_refs(
  materials : ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  acquired : ClientEffectKeyedSourceUnit,
  artifact : ClientEffectLocalResultArtifact,
  result : Int32,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
) -> Result[
  (String, Array[String], String, String, String),
  ClientEffectLocalResultArtifactIssue,
] {
  if !client_effect_keyed_source_unit_current(acquired) ||
    !@strategy.captured_effect_inputs_match_run(inputs, acquired.host) {
    return Err(ForeignOwner)
  }
  effect_public_result_evidence_refs(
    materials,
    inputs,
    acquired,
    keyed_effect_relations,
    acquired.invocation,
    acquired.parent.compiled,
    acquired.scope,
    artifact,
    result,
    invocation,
    observation,
  )
}

///|
pub fn client_effect_keyed_source_unit_artifact_construction_geometry(
  owner : PreparedClientEffectComputation,
  acquired : ClientEffectKeyedSourceUnit,
  result_name : String,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @encode.EncodingConstructionGeometry)],
  ClientEffectLocalResultArtifactIssue,
] {
  effect_unit_result_geometry(
    owner,
    acquired,
    keyed_effect_relations,
    acquired.invocation,
    acquired.scope,
    acquired.retention,
    result_name,
    receipt,
    admission,
    max_bytes,
    max_nodes,
    max_depth,
  )
}
