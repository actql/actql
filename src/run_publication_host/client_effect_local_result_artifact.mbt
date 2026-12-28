///|
#derive(Eq, Debug)
pub(all) enum ClientEffectLocalResultArtifactIssue {
  ForeignOwner
  MissingInput
  ForeignDefinition
  ForeignInvocation
  ForeignExport
  ForeignRun
  Context(@publication.RunLocalResultEvidenceIssue)
  Evidence(@publication.ResultEvidenceIssuanceIssue)
  Artifact(@publication.ResultArtifactIssuanceIssue)
  Scope(@publication.PublicationContractIssue)
}

///|
/// Local semantic Artifact and its exact witnesses. Store custody and the
/// current right to consume the captured Result remain separate obligations.
enum ClientEffectLocalRelationSource {
  ResultSource(
    @strategy.CapturedAnyResultBorrow,
    ClientEffectLocalResultDefinition,
  )
  TableSource(
    @strategy.CapturedTableInputBorrow,
    ClientEffectLocalTableDefinition,
  )
}

///|
enum ClientEffectLocalArtifactCustody {
  EffectInputs(@strategy.CapturedEffectInputs)
  AcquiredUnit(@strategy.CapturedEffectLocalUnitInputs)
}

///|
fn client_effect_local_artifact_inputs(
  artifact : ClientEffectLocalResultArtifact,
) -> @strategy.CapturedEffectInputs? {
  match artifact.custody {
    EffectInputs(inputs) => Some(inputs)
    AcquiredUnit(_) => None
  }
}

///|
pub fn client_effect_local_artifact_matches_inputs(
  artifact : ClientEffectLocalResultArtifact,
  inputs : @strategy.CapturedEffectInputs,
) -> Bool {
  match artifact.custody {
    EffectInputs(owner) => physical_equal(owner, inputs)
    AcquiredUnit(owner) =>
      @strategy.captured_effect_local_unit_inputs_match_inputs(owner, inputs)
  }
}

///|
pub fn client_effect_local_artifact_matches_computation(
  artifact : ClientEffectLocalResultArtifact,
  owner : PreparedClientEffectComputation,
) -> Bool {
  match artifact.custody {
    EffectInputs(inputs) =>
      @strategy.captured_effect_inputs_match_computation(inputs, owner.graph)
    AcquiredUnit(inputs) =>
      @strategy.captured_effect_local_unit_inputs_match_computation(
        inputs,
        owner.graph,
      )
  }
}

///|
pub fn client_effect_local_artifact_run_definition_cid(
  artifact : ClientEffectLocalResultArtifact,
) -> String? {
  client_effect_local_custody_run_definition_cid(artifact.custody)
}

///|
fn client_effect_local_custody_run_definition_cid(
  custody : ClientEffectLocalArtifactCustody,
) -> String? {
  match custody {
    EffectInputs(inputs) =>
      @strategy.captured_effect_inputs_run_definition_cid(inputs)
    AcquiredUnit(inputs) =>
      @strategy.captured_effect_local_unit_inputs_run_definition_cid(inputs)
  }
}

///|
struct ClientLocalResultArtifact[Owner, Source, Custody] {
  custody : Custody
  source : Source
  invocation : ClientLocalUnitInvocation[Owner]
  mut run_invocation : @publication.PublicationContract?
  evidence : @publication.ResultOrderingEvidence
  artifact : @publication.PublicationContract
  retention : @publication.PublicationContract
  scope : @publication.PublicationContract?
  physical_cid : String
  physical_bytes : Int32
  export_receipt : @execution.CompletedRelationExportReceipt
  mut content_references : @execution.CompletedContentReferences?
}

///|
pub type ClientEffectLocalResultArtifact = ClientLocalResultArtifact[
  PreparedClientEffectComputation,
  ClientEffectLocalRelationSource,
  ClientEffectLocalArtifactCustody,
]

///|
/// Expose only the already-issued complete export to installed Connector
/// mapping admission. This does not restore input availability or authorize I/O.
pub fn client_effect_local_relation_export_receipt(
  artifact : ClientEffectLocalResultArtifact,
) -> @execution.CompletedRelationExportReceipt {
  artifact.export_receipt
}

///|
/// Issue only from the checked source-free Unit and its live Effect input pin.
/// Scope, policy, and capture authority come from the exact admitted Run,
/// not from caller-authored CID strings. Current mutation authority remains
/// a separate apply-time obligation.
pub fn issue_source_free_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  importing_input : @strategy.CapturedEffectInput,
  importing_output : @execution.ManagedCompletedOutput[Int32],
  importing_bridge : @execution.ManagedPublicationBridge[Int32],
  preparation : @execution.CompletedResultRelationExportPreparation,
  definition : ClientEffectLocalResultDefinition,
  invocation : ClientEffectLocalInvocation,
  receipt : @execution.CompletedRelationExportReceipt,
  retention : @publication.PublicationContract,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  run_invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  if !@strategy.captured_effect_inputs_match_computation(inputs, owner.graph) {
    return Err(ForeignOwner)
  }
  guard @strategy.captured_effect_input_at(inputs, member_index) is Some(input) else {
    return Err(MissingInput)
  }
  let unit = @strategy.captured_effect_input_stage(input)
  // Matching an Invocation owner alone is not proof of an input-free Unit.
  // Acquired/imported Units must include their actual Relation provenance.
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_pipeline(program, unit) is Some(pipeline) else {
    return Err(ForeignInvocation)
  }
  if unit != 0 ||
    !@pipeline.starts_with_values(pipeline) ||
    @pipeline.input_count(pipeline) != 0 ||
    @checked.unit_result_import_count(program, unit) != Some(0) ||
    @checked.unit_import_cid_count(program, unit) != Some(0) {
    return Err(ForeignInvocation)
  }
  let result_name = @execution.managed_result_occurrence_name(
    @strategy.captured_effect_input_occurrence(input),
  )
  if !client_effect_local_result_definition_matches(
      definition, owner, unit, result_name,
    ) {
    return Err(ForeignDefinition)
  }
  if !client_effect_local_invocation_matches(invocation, owner, unit) {
    return Err(ForeignInvocation)
  }
  if @strategy.captured_effect_inputs_run_definition_cid(inputs) !=
    Some(@publication.publication_contract_identity(run_definition)) ||
    @publication.check_run_publication_program_binding(
      admission,
      run_definition,
      prepared_client_effect_computation_definition_cid(owner),
      prepared_client_effect_computation_semantics_cid(owner),
      prepared_client_effect_computation_environment_cid(owner),
    )
    is Err(_) {
    return Err(ForeignRun)
  }
  let (scope_cid, effective_data_policy_cid, authority_scope_cid) = match
    @publication.resolve_run_local_result_evidence_refs(
      admission, run_definition, run_invocation, observation, retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Context(issue))
  }
  if !physical_equal(importing_input, input) ||
    !@strategy.captured_effect_input_matches_managed(input, importing_output) ||
    !@execution.managed_publication_bridge_matches_result_export(
      importing_bridge,
      importing_output,
      preparation,
      @strategy.captured_effect_input_occurrence(input),
    ) ||
    !@execution.completed_result_export_preparation_matches_receipt(
      preparation, receipt,
    ) {
    return Err(ForeignExport)
  }
  build_client_effect_local_result_artifact(
    EffectInputs(inputs),
    ResultSource(@strategy.captured_effect_input_borrow(input), definition),
    invocation,
    receipt,
    Some(run_invocation),
    retention,
    scope_cid,
    effective_data_policy_cid,
    authority_scope_cid,
    [],
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Retain a source-free producer Result for the existing checked import
/// closure. Its acquisition scope has no Sources; it never invents a Source
/// observation. The ordinary Run observation still binds any Model capture.
pub fn issue_source_free_exported_client_effect_local_result_artifact(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  definition : ClientEffectLocalResultDefinition,
  invocation : ClientEffectLocalInvocation,
  receipt : @execution.CompletedRelationExportReceipt,
  retention : @publication.PublicationContract,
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
  if !@strategy.captured_effect_inputs_match_computation(inputs, owner.graph) {
    return Err(ForeignOwner)
  }
  let result = @strategy.captured_effect_local_result_export_result(exported)
  let unit = @strategy.captured_effect_local_result_stage(result)
  let borrow = @strategy.captured_effect_local_result_borrow(result)
  if !@strategy.captured_effect_local_result_export_matches_receipt(
      inputs, exported, receipt,
    ) {
    return Err(ForeignExport)
  }
  if checked_source_free_effect_unit(owner, unit, Some(inputs)) is Err(_) ||
    !client_effect_local_invocation_matches(invocation, owner, unit) {
    return Err(ForeignInvocation)
  }
  if !client_effect_local_result_definition_matches(
      definition,
      owner,
      unit,
      @execution.managed_result_occurrence_name(
        @strategy.captured_any_result_borrow_occurrence(borrow),
      ),
    ) {
    return Err(ForeignDefinition)
  }
  if @strategy.captured_effect_inputs_run_definition_cid(inputs) !=
    Some(@publication.publication_contract_identity(run_definition)) ||
    @publication.check_run_publication_program_binding(
      admission,
      run_definition,
      prepared_client_effect_computation_definition_cid(owner),
      prepared_client_effect_computation_semantics_cid(owner),
      prepared_client_effect_computation_environment_cid(owner),
    )
    is Err(_) {
    return Err(ForeignRun)
  }
  let (_, policy, authority) = match
    @publication.resolve_run_local_result_evidence_refs(
      admission, run_definition, run_invocation, observation, retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Context(issue))
  }
  let scope = match
    @publication.seal_publication_contract(
      "acquisition_scope", source_free_effect_result_scope_body, max_bytes, max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Scope(issue))
  }
  build_client_effect_local_result_artifact(
    EffectInputs(inputs),
    ResultSource(borrow, definition),
    invocation,
    receipt,
    Some(run_invocation),
    retention,
    @publication.publication_contract_identity(scope),
    policy,
    authority,
    [],
    max_bytes,
    max_nodes,
    max_depth,
    scope=Some(scope),
  )
}

///|
fn build_client_effect_local_result_artifact(
  custody : ClientEffectLocalArtifactCustody,
  source : ClientEffectLocalRelationSource,
  invocation : ClientEffectLocalInvocation,
  receipt : @execution.CompletedRelationExportReceipt,
  run_invocation : @publication.PublicationContract?,
  retention : @publication.PublicationContract,
  scope_cid : String,
  effective_data_policy_cid : String,
  authority_scope_cid : String,
  input_relations : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  scope~ : @publication.PublicationContract? = None,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  let (definition_cid, unit_definition_cid) = match source {
    ResultSource(_, definition) =>
      (definition.cid, definition.unit_definition_cid)
    TableSource(_, definition) =>
      (definition.cid, definition.unit_definition_cid)
  }
  build_client_local_result_artifact(
    custody,
    source,
    invocation,
    receipt,
    run_invocation,
    retention,
    definition_cid,
    unit_definition_cid,
    scope_cid,
    effective_data_policy_cid,
    authority_scope_cid,
    input_relations,
    max_wire_bytes,
    max_nodes,
    max_depth,
    scope~,
  )
}

///|
fn[Owner, Source, Custody] build_client_local_result_artifact(
  custody : Custody,
  source : Source,
  invocation : ClientLocalUnitInvocation[Owner],
  receipt : @execution.CompletedRelationExportReceipt,
  run_invocation : @publication.PublicationContract?,
  retention : @publication.PublicationContract,
  definition_cid : String,
  unit_definition_cid : String,
  scope_cid : String,
  effective_data_policy_cid : String,
  authority_scope_cid : String,
  input_relations : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  scope~ : @publication.PublicationContract? = None,
) -> Result[
  ClientLocalResultArtifact[Owner, Source, Custody],
  ClientEffectLocalResultArtifactIssue,
] {
  let evidence = match
    @publication.issue_local_result_occurrence_evidence(
      definition_cid,
      @execution.logical_relation_cid(
        @execution.completed_relation_export_identity(receipt),
      ),
      @execution.relation_schema_cid(
        @execution.completed_relation_export_schema_identity(receipt),
      ),
      unit_definition_cid,
      input_relations,
      scope_cid,
      effective_data_policy_cid,
      "actql-common-host",
      authority_scope_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let artifact = match
    @publication.issue_complete_local_result_artifact(
      definition_cid,
      invocation.cid,
      evidence,
      retention,
      @execution.logical_relation_usage(
        @execution.completed_relation_export_identity(receipt),
      ).2.to_int64(),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Artifact(issue))
  }
  let (physical_cid, physical_bytes, _, _) = @execution.output_stream_identity(
    @execution.completed_relation_export_content(receipt),
  )
  Ok({
    custody,
    source,
    invocation,
    evidence,
    artifact,
    retention,
    scope,
    physical_cid,
    physical_bytes,
    export_receipt: receipt,
    content_references: None,
    run_invocation,
  })
}

///|
/// Physical custody facts from the exact export receipt admitted by issuance.
/// They are not added to the semantic Artifact preimage. No rehash/reexport
/// occurs, and a foreign Run cannot adopt the facts as its dependency payload.
pub fn client_effect_local_result_payload_binding(
  value : ClientEffectLocalResultArtifact,
  run_definition : @publication.PublicationContract,
) -> Result[(String, Int32), ClientEffectLocalResultArtifactIssue] {
  if @publication.publication_contract_name(run_definition) != "run_definition" ||
    client_effect_local_artifact_run_definition_cid(value) !=
    Some(@publication.publication_contract_identity(run_definition)) {
    return Err(ForeignRun)
  }
  Ok((value.physical_cid, value.physical_bytes))
}

///|
pub fn client_effect_local_result_artifact_cid(
  value : ClientEffectLocalResultArtifact,
) -> String {
  @publication.publication_contract_identity(value.artifact)
}

///|
/// Borrow the exact retained policy selected for this issued local Artifact.
/// Its original interval and Model/Source policy are not reconstructed from
/// an installation default, and this does not authenticate physical custody.
pub fn client_effect_local_result_retention(
  value : ClientEffectLocalResultArtifact,
) -> @publication.PublicationContract {
  value.retention
}

///|
/// Borrow the exact semantic Artifact already issued by this local owner.
/// It is not re-admitted from wire and carries no physical custody authority.
pub fn client_effect_local_result_artifact_contract(
  value : ClientEffectLocalResultArtifact,
) -> @publication.PublicationContract {
  value.artifact
}

///|
/// The original issuer has returned. Measure only its retained contracts
/// and control records, borrowing the unchanged inputs and export receipt.
/// Caller funds the depth-bounded extent walk before entering this function.
pub fn client_effect_local_result_artifact_retained_bytes(
  value : ClientEffectLocalResultArtifact,
  max_nodes : Int32,
  max_depth : Int32,
) -> Int64? {
  guard value.content_references is None else { return None }
  // Artifact, custody/source variants, optional contract borrows, and
  // ordering evidence. The physical CID already belongs to the receipt.
  let options = (if value.run_invocation is Some(_) { 1L } else { 0L }) +
    (if value.scope is Some(_) { 1L } else { 0L })
  let mut retained = @execution.preparation_representation_cost({
    record_headers: 4L + options,
    reference_slots: 16L + options,
    scalar_words: 3L + options,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  for
    contract in [
      value.artifact,
      @publication.result_ordering_derivation_contract(value.evidence),
      @publication.result_ordering_evidence_contract(value.evidence),
    ] {
    guard local_effect_contract_retained_bytes(contract, max_nodes, max_depth)
      is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return None
    }
    retained = total
  }
  Some(retained)
}

///|
fn local_effect_contract_retained_bytes(
  contract : @publication.PublicationContract,
  max_nodes : Int32,
  max_depth : Int32,
) -> Int64? {
  guard @publication.publication_contract_representation_extent(
      contract, max_nodes, max_depth, 2147483647,
    )
    is Ok(extent) else {
    return None
  }
  publication_protocol_extent_cost(extent)
}

///|
pub fn client_effect_local_artifact_definition_cid(
  value : ClientEffectLocalResultArtifact,
) -> String {
  match value.source {
    ResultSource(_, definition) => definition.cid
    TableSource(_, definition) => definition.cid
  }
}

///|
pub fn client_effect_local_artifact_invocation_cid(
  value : ClientEffectLocalResultArtifact,
) -> String {
  value.invocation.cid
}

///|
/// Return the immutable Invocation already owned by this Artifact, including
/// its formally transferred checked context. This does not issue an Invocation
/// from equal bytes or grant permission to consume unavailable custody.
pub fn client_effect_local_artifact_invocation(
  value : ClientEffectLocalResultArtifact,
) -> ClientEffectLocalInvocation {
  value.invocation
}

///|
pub fn client_effect_local_result_artifact_json(
  value : ClientEffectLocalResultArtifact,
) -> String {
  @publication.publication_contract_json(value.artifact)
}

///|
pub fn client_effect_local_result_derivation_json(
  value : ClientEffectLocalResultArtifact,
) -> String {
  @publication.publication_contract_json(
    @publication.result_ordering_derivation_contract(value.evidence),
  )
}

///|
pub fn client_effect_local_result_ordering_json(
  value : ClientEffectLocalResultArtifact,
) -> String {
  @publication.publication_contract_json(
    @publication.result_ordering_evidence_contract(value.evidence),
  )
}

///|
/// Match the checked local Artifact inventory to one retained Run-bound
/// source before Store custody is acquired. Separate Effect members may use
/// the same physical view, but equal Result values alone do not share owner.
pub fn client_effect_local_source_matches(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  manifest : ClientEffectLocalManifest,
  invocation : ClientEffectLocalInvocation,
  artifact : ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
) -> Bool {
  let mut owns_artifact = false
  for candidate in manifest.artifacts {
    if physical_equal(candidate, artifact) {
      owns_artifact = true
    }
  }
  owns_artifact &&
  @strategy.captured_effect_inputs_match_computation(inputs, owner.graph) &&
  client_effect_local_artifact_matches_member(artifact, inputs, member_index) &&
  client_effect_local_manifest_matches(
    manifest,
    owner,
    invocation,
    manifest.artifacts,
  ) &&
  client_effect_local_member_source_matches(
    owner, inputs, member_index, invocation, artifact, source,
  )
}

///|
fn client_effect_local_member_source_matches(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  invocation : ClientEffectLocalInvocation,
  artifact : ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
) -> Bool {
  match artifact.source {
    ResultSource(_, definition) => {
      guard @strategy.captured_effect_input_at(inputs, member_index)
        is Some(input) else {
        return false
      }
      let unit = @strategy.captured_effect_input_stage(input)
      let name = @execution.managed_result_occurrence_name(
        @strategy.captured_effect_input_occurrence(input),
      )
      client_effect_local_result_definition_matches(
        definition, owner, unit, name,
      ) &&
      client_effect_local_invocation_matches(invocation, owner, unit) &&
      @publication.captured_effect_source_matches_result_facts(
        source,
        artifact.artifact,
        name,
      )
    }
    TableSource(_, definition) => {
      guard @strategy.captured_effect_table_input_at(inputs, member_index)
        is Some(input) else {
        return false
      }
      client_effect_local_table_definition_matches(definition, owner, input) &&
      client_effect_local_invocation_matches(
        invocation,
        owner,
        @strategy.captured_effect_table_input_stage(input),
      ) &&
      @publication.captured_effect_source_matches_table_input_facts(
        source,
        artifact.artifact,
        definition.name,
      )
    }
  }
}

///|
fn client_effect_local_artifact_matches_member(
  artifact : ClientEffectLocalResultArtifact,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
) -> Bool {
  if !client_effect_local_artifact_matches_inputs(artifact, inputs) {
    return false
  }
  match artifact.source {
    ResultSource(borrow, _) => {
      guard @strategy.captured_effect_input_at(inputs, member_index)
        is Some(input) else {
        return false
      }
      @strategy.captured_any_result_borrows_share_view(
        borrow,
        @strategy.captured_effect_input_borrow(input),
      )
    }
    TableSource(borrow, _) => {
      guard @strategy.captured_effect_table_input_at(inputs, member_index)
        is Some(input) else {
        return false
      }
      @strategy.captured_table_input_borrows_share_view(
        borrow,
        @strategy.captured_effect_table_input_borrow(input),
      )
    }
  }
}

///|
/// Seal local semantic evidence only through the checked source owner. The
/// physical holding and current authority remain independent obligations.
pub fn admit_client_effect_local_source_evidence(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  manifest : ClientEffectLocalManifest,
  invocation : ClientEffectLocalInvocation,
  artifact : ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication.CapturedLocalEffectSourceEvidence,
  @publication.CapturedLocalEffectSourceIssue,
] {
  if !client_effect_local_source_matches(
      owner, inputs, member_index, manifest, invocation, artifact, source,
    ) {
    return Err(@publication.InvalidLocalReference("owner"))
  }
  let definition_wire = match artifact.source {
    ResultSource(_, definition) => definition.wire
    TableSource(_, definition) => definition.wire
  }
  @publication.admit_captured_local_effect_source(
    source,
    definition_wire,
    invocation.wire,
    manifest.wire,
    artifact.artifact,
    @publication.result_ordering_derivation_contract(artifact.evidence),
    @publication.result_ordering_evidence_contract(artifact.evidence),
    artifact.retention,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn effect_local_result_definition_matches_public_result(
  owner : PreparedClientEffectComputation,
  definition : ClientEffectLocalResultDefinition,
  result : Int32,
) -> Bool {
  let graph = @strategy.checked_effect_computation_graph(owner.graph)
  guard @strategy.graph_result_task(graph, result) is Some(task) &&
    @strategy.graph_result_occurrence(graph, result) is Some(occurrence) &&
    @strategy.graph_task_unit_index(graph, task) == Some(definition.unit) else {
    return false
  }
  client_effect_local_result_definition_matches(
    definition,
    owner,
    definition.unit,
    @results.name(
      @results.port_result(
        @execution.managed_result_occurrence_port(occurrence),
      ),
    ),
  )
}

///|
/// Select the exact original Named Result, including aliases of one task.
/// This is immutable correspondence only, not an Artifact issuer, current
/// observation, public Result substitution or physical custody permission.
pub fn client_effect_local_result_artifact_matches_public_result(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : ClientEffectLocalResultArtifact,
  result : Int32,
) -> Bool {
  if !client_effect_local_artifact_matches_computation(artifact, owner) ||
    !client_effect_local_artifact_matches_inputs(artifact, inputs) {
    return false
  }
  match artifact.source {
    ResultSource(_, definition) =>
      effect_local_result_definition_matches_public_result(
        owner, definition, result,
      )
    TableSource(_, _) => false
  }
}

///|
fn client_effect_local_artifact_run_invocation_cid(
  artifact : ClientEffectLocalResultArtifact,
) -> String? {
  artifact.run_invocation.map(@publication.publication_contract_identity)
}

///|
/// Bind an early producer's unchanged semantic Artifact to the final original
/// Run context once. This does not reissue its Artifact, receipt, pin or input
/// owner and grants no publication or Effect permission.
pub fn bind_client_effect_unit_artifact_run_context(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : ClientEffectLocalResultArtifact,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
) -> Result[Unit, ClientEffectLocalResultArtifactIssue] {
  if !physical_equal(artifact.invocation.owner, owner) ||
    !client_effect_local_artifact_matches_inputs(artifact, inputs) ||
    !@strategy.captured_effect_inputs_match_computation(inputs, owner.graph) ||
    !(artifact.custody is AcquiredUnit(_)) {
    return Err(ForeignOwner)
  }
  if client_effect_local_artifact_run_definition_cid(artifact) !=
    Some(@publication.publication_contract_identity(definition)) ||
    @publication.check_run_publication_program_binding(
      admission,
      definition,
      prepared_client_effect_computation_definition_cid(owner),
      prepared_client_effect_computation_semantics_cid(owner),
      prepared_client_effect_computation_environment_cid(owner),
    )
    is Err(_) {
    return Err(ForeignRun)
  }
  match
    @publication.resolve_run_local_result_evidence_refs(
      admission,
      definition,
      invocation,
      observation,
      artifact.retention,
    ) {
    Err(issue) => return Err(Context(issue))
    Ok(_) => ()
  }
  match artifact.run_invocation {
    Some(original) =>
      if physical_equal(original, invocation) {
        Ok(())
      } else {
        Err(ForeignInvocation)
      }
    None => {
      artifact.run_invocation = Some(invocation)
      Ok(())
    }
  }
}

///|
/// Borrow the actual original local Definition. Table inputs keep their own
/// separate namespace and cannot enter a named Result entrance.
pub fn client_effect_unit_artifact_original_definition(
  value : ClientEffectLocalResultArtifact,
) -> ClientEffectLocalResultDefinition? {
  match value.source {
    ResultSource(_, definition) => Some(definition)
    _ => None
  }
}

///|
/// A later physical Store export must still be this SAME captured Unit and
/// named Result. Check its actual completed export plus physical content and
/// logical/schema identity against the retained original; never replace the
/// original semantic Artifact/receipt with an equal caller-created object.
pub fn check_client_effect_unit_artifact_export(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : ClientEffectLocalResultArtifact,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Result[Unit, ClientEffectLocalResultArtifactIssue] {
  guard artifact.custody is AcquiredUnit(_) &&
    artifact.run_invocation is Some(_) &&
    client_effect_local_artifact_matches_inputs(artifact, inputs) &&
    @strategy.captured_effect_inputs_match_computation(inputs, owner.graph) &&
    physical_equal(artifact.invocation.owner, owner) &&
    client_effect_computed_result_matches_invocation(
      owner,
      artifact.invocation,
      exported,
    ) &&
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, exported, receipt,
    ) &&
    artifact.source is ResultSource(_, definition) else {
    return Err(ForeignExport)
  }
  let result = @strategy.captured_effect_local_result_export_result(exported)
  let name = @execution.managed_result_occurrence_name(
    @strategy.captured_any_result_borrow_occurrence(
      @strategy.captured_effect_local_result_borrow(result),
    ),
  )
  guard client_effect_local_result_definition_matches(
    definition,
    owner,
    @strategy.captured_effect_local_result_stage(result),
    name,
  ) else {
    return Err(ForeignDefinition)
  }
  let (cid, bytes, _, _) = @execution.output_stream_identity(
    @execution.completed_relation_export_content(receipt),
  )
  guard cid == artifact.physical_cid &&
    bytes == artifact.physical_bytes &&
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(receipt),
    ) ==
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(artifact.export_receipt),
    ) &&
    @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(receipt),
    ) ==
    @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(
        artifact.export_receipt,
      ),
    ) else {
    return Err(ForeignExport)
  }
  Ok(())
}

///|
/// Read the dependency Definition from the completed Effect export that
/// issued this Artifact. Only its original live inputs and receipt may supply
/// these preimages to the dependency inventory.
pub fn client_effect_dependency_result_definition(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : ClientEffectLocalResultArtifact,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Result[
  ClientEffectLocalResultDefinition,
  ClientEffectLocalResultArtifactIssue,
] {
  guard artifact.custody is EffectInputs(original) &&
    physical_equal(original, inputs) &&
    physical_equal(artifact.invocation.owner, owner) &&
    artifact.run_invocation is Some(_) &&
    physical_equal(artifact.export_receipt, receipt) &&
    @strategy.captured_effect_local_result_export_matches_receipt(
      inputs, exported, receipt,
    ) &&
    artifact.source is ResultSource(_, definition) else {
    return Err(ForeignExport)
  }
  Ok(definition)
}

///|
/// Observe the construction bounds from exactly this member's original
/// metadata and contracts. The synchronous quote scans the three private
/// wires without allocating their trees. The caller funds the preflight.
pub fn client_effect_local_source_evidence_geometry(
  manifest : ClientEffectLocalManifest,
  artifact : ClientEffectLocalResultArtifact,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (Int32, Int32, Int32)? {
  let definition = match artifact.source {
    ResultSource(_, definition) => definition.wire
    TableSource(_, definition) => definition.wire
  }
  let invocation = artifact.invocation
  if !physical_equal(manifest.invocation, invocation) ||
    !manifest.artifacts.any(selected => physical_equal(selected, artifact)) {
    return None
  }
  // Seven ASCII keys, one root and their punctuation. The backing bound
  // includes each input body once even when its value remains borrowed.
  let mut bytes = 96L
  let mut nodes = 1L
  let mut depth = 0
  let limits : @source.ParseLimits = {
    max_input_bytes: max_bytes,
    max_nodes,
    max_depth,
  }
  for wire in [definition, invocation.wire, manifest.wire] {
    guard wire.length() < 2147483647 &&
      @source.start_json_source_preflight(wire, limits) is Ok(preflight) else {
      return None
    }
    let observed = @source.advance_json_source_preflight(
      preflight,
      wire.length() + 1,
    )
    @source.cancel_json_source_preflight(preflight)
    guard observed is Ok(JsonSourceReady(shape, ..)) else { return None }
    bytes += shape.input_bytes.to_int64()
    nodes += shape.node_upper.to_int64()
    depth = Int32::max(depth, shape.depth_upper)
  }
  for
    contract in [
      artifact.artifact,
      @publication.result_ordering_derivation_contract(artifact.evidence),
      @publication.result_ordering_evidence_contract(artifact.evidence),
      artifact.retention,
    ] {
    guard @publication.publication_contract_wire_usage(contract)
      is Some((b, n, d)) else {
      return None
    }
    bytes += b.to_int64()
    nodes += n.to_int64()
    depth = Int32::max(depth, d)
  }
  Some(
    (
      Int64::min(bytes, max_bytes.to_int64()).to_int(),
      Int64::min(nodes, max_nodes.to_int64()).to_int(),
      Int64::min(depth.to_int64() + 1L, max_depth.to_int64()).to_int(),
    ),
  )
}

///|
fn effect_unit_export_matches_owner(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  invocation : ClientEffectLocalInvocation,
  exported : @strategy.CapturedEffectLocalResultExport,
) -> Bool {
  physical_equal(invocation.owner, owner) &&
  (match custody {
    EffectInputs(inputs) =>
      @strategy.captured_effect_inputs_match_computation(inputs, owner.graph)
    AcquiredUnit(inputs) =>
      @strategy.captured_effect_local_unit_inputs_match_computation(
        inputs,
        owner.graph,
      )
  }) &&
  client_effect_computed_result_matches_invocation(owner, invocation, exported)
}

///|
fn effect_local_export_context(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  borrow : @strategy.CapturedAnyResultBorrow,
  invocation : ClientEffectLocalInvocation,
  definition : ClientEffectLocalResultDefinition,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  final_context : (
    @publication.PublicationContract,
    @publication.RunEvidenceValue,
  )?,
) -> Result[
  (@publication.PublicationContract?, String, String),
  ClientEffectLocalResultArtifactIssue,
] {
  if !client_effect_local_result_definition_matches(
      definition,
      owner,
      invocation.unit,
      @execution.managed_result_occurrence_name(
        @strategy.captured_any_result_borrow_occurrence(borrow),
      ),
    ) {
    return Err(ForeignDefinition)
  }
  if client_effect_local_custody_run_definition_cid(custody) !=
    Some(@publication.publication_contract_identity(run_definition)) ||
    @publication.check_run_publication_program_binding(
      admission,
      run_definition,
      prepared_client_effect_computation_definition_cid(owner),
      prepared_client_effect_computation_semantics_cid(owner),
      prepared_client_effect_computation_environment_cid(owner),
    )
    is Err(_) {
    return Err(ForeignRun)
  }
  Ok(
    match final_context {
      Some((invocation, observation)) => {
        let (_, policy, authority) = match
          @publication.resolve_run_local_result_context(
            admission, run_definition, invocation, observation,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Context(issue))
        }
        (Some(invocation), policy, authority)
      }
      None => {
        guard custody is AcquiredUnit(_) &&
          prepared_client_effect_publication_data_policy_cid(owner)
          is Some(policy) else {
          return Err(ForeignOwner)
        }
        (
          None,
          policy,
          @publication.run_publication_execution_context(admission),
        )
      }
    },
  )
}

///|
fn keyed_effect_relations(
  acquired : ClientEffectKeyedSourceUnit,
) -> Result[Array[String], ClientEffectLocalResultArtifactIssue] {
  Ok(acquired.relations)
}

///|
fn[T] finish_effect_unit_artifact(
  acquired : T,
  resolve : (T) -> Result[Array[String], ClientEffectLocalResultArtifactIssue],
  measured_relations : Array[String]?,
  retention_policy : @publication.PublicationContract,
  scope : @publication.PublicationContract,
  custody : ClientEffectLocalArtifactCustody,
  borrow : @strategy.CapturedAnyResultBorrow,
  definition : ClientEffectLocalResultDefinition,
  invocation : ClientEffectLocalInvocation,
  receipt : @execution.CompletedRelationExportReceipt,
  context : (@publication.PublicationContract?, String, String),
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  ClientEffectLocalResultArtifact,
  ClientEffectLocalResultArtifactIssue,
] {
  let (run_invocation, policy, authority) = context
  let retention = match
    @publication.issue_result_retention_for_data_policy(
      retention_policy, policy, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Scope(issue))
  }
  let relations = match measured_relations {
    Some(relations) => relations
    None =>
      match resolve(acquired) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  build_client_effect_local_result_artifact(
    custody,
    ResultSource(borrow, definition),
    invocation,
    receipt,
    run_invocation,
    retention,
    @publication.publication_contract_identity(scope),
    policy,
    authority,
    relations,
    max_bytes,
    max_nodes,
    max_depth,
    scope=Some(scope),
  )
}

///|
fn[T] effect_public_result_evidence_refs(
  materials : ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  acquired : T,
  resolve : (T) -> Result[Array[String], ClientEffectLocalResultArtifactIssue],
  unit_invocation : ClientEffectLocalInvocation,
  compiled : ClientCompiledRun,
  scope : @publication.PublicationContract,
  artifact : ClientEffectLocalResultArtifact,
  result : Int32,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
) -> Result[
  (String, Array[String], String, String, String),
  ClientEffectLocalResultArtifactIssue,
] {
  if !physical_equal(materials.compilation, materials.allowed.compilation) ||
    !physical_equal(materials.compilation.owner, materials.prepared) ||
    !physical_equal(unit_invocation.owner, materials.prepared) ||
    !physical_equal(artifact.invocation, unit_invocation) ||
    !(compiled.compilation is Effects(allowed) &&
    physical_equal(allowed, materials.allowed)) ||
    !client_effect_local_artifact_matches_computation(
      artifact,
      materials.prepared,
    ) ||
    !client_effect_local_artifact_matches_inputs(artifact, inputs) {
    return Err(ForeignOwner)
  }
  guard artifact.source is ResultSource(_, definition) &&
    effect_local_result_definition_matches_public_result(
      materials.prepared,
      definition,
      result,
    ) else {
    return Err(ForeignDefinition)
  }
  if client_effect_local_artifact_run_definition_cid(artifact) !=
    Some(@publication.publication_contract_identity(materials.run_definition)) ||
    client_effect_local_artifact_run_invocation_cid(artifact) !=
    Some(@publication.publication_contract_identity(invocation)) {
    return Err(ForeignRun)
  }
  let (_, policy, authority) = match
    @publication.resolve_run_local_result_evidence_refs(
      materials.allowed.admission,
      materials.run_definition,
      invocation,
      observation,
      artifact.retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Context(issue))
  }
  let relations = match resolve(acquired) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    (
      @publication.publication_contract_identity(
        client_effect_compilation_compiled_plan(materials.compilation),
      ),
      relations,
      @publication.publication_contract_identity(scope),
      policy,
      authority,
    ),
  )
}

///|
fn[T] effect_unit_result_geometry(
  owner : PreparedClientEffectComputation,
  acquired : T,
  resolve : (T) -> Result[Array[String], ClientEffectLocalResultArtifactIssue],
  invocation : ClientEffectLocalInvocation,
  scope : @publication.PublicationContract,
  retention : @publication.PublicationContract,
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
  guard physical_equal(invocation.owner, owner) &&
    prepared_client_effect_publication_data_policy_cid(owner) is Some(policy) else {
    return Err(ForeignOwner)
  }
  let definition = match
    client_effect_local_result_definition_construction_geometry(
      owner,
      invocation.unit,
      result_name,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignDefinition)
  }
  let relations = match resolve(acquired) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retention_shape = match
    @publication.result_retention_policy_construction_geometry(
      retention, policy, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Scope(issue))
  }
  let shapes = match
    @publication.local_result_metadata_construction_geometry(
      invocation.unit_definition_cid,
      invocation.cid,
      @execution.logical_relation_cid(
        @execution.completed_relation_export_identity(receipt),
      ),
      @execution.relation_schema_cid(
        @execution.completed_relation_export_schema_identity(receipt),
      ),
      invocation.unit_definition_cid,
      relations,
      @publication.publication_contract_identity(scope),
      policy,
      "actql-common-host",
      @publication.run_publication_execution_context(admission),
      @publication.publication_contract_identity(retention),
      @execution.completed_relation_export_measurement(receipt).row_count,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let bodies = [
    ("local_result_definition", definition),
    ("derivation_evidence", shapes[0]),
    ("ordering_evidence", shapes[1]),
    ("result_artifact", shapes[2]),
  ]
  if retention_shape is Some(shape) {
    bodies.push(("result_retention_policy", shape))
  }
  Ok(bodies)
}
