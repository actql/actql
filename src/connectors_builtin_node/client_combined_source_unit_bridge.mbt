///|
/// Same installed Plan/Request originals; no new acquisition or completed output.
pub fn client_program_prepare_installed_effect_direct_sources_publication(
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  compilation : @publication_host.ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  capture_started_at : String,
  capture_completed_at : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectDirectSourcesPublication,
  @publication.RunEvidenceValueIssue,
] {
  let (direct, originals) = match
    client_program_installed_effect_source_originals(
      plan,
      prepared,
      request,
      captures.length(),
      identities.length(),
      sources.length(),
      inputs.length(),
      max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication_host.prepare_client_effect_direct_sources_publication(
    prepared, compilation, admission, definition, direct, captures, identities, originals,
    sources, inputs, authority_scope_cid, data_policy_cid, capture_started_at, capture_completed_at,
    max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramEffectDirectSourcesPublicationInvocation")
pub fn client_program_effect_direct_sources_publication_invocation(
  value : @publication_host.ClientEffectDirectSourcesPublication,
) -> @publication.PublicationContract {
  @publication_host.client_effect_direct_sources_publication_invocation(value)
}

///|
#export_name("clientProgramEffectDirectSourcesPublicationObservation")
pub fn client_program_effect_direct_sources_publication_observation(
  value : @publication_host.ClientEffectDirectSourcesPublication,
) -> @publication.RunEvidenceValue {
  @publication_host.client_effect_direct_sources_publication_observation(value)
}

///|
#export_name("clientProgramCombinedEffectSourceUnitInvocation")
pub fn client_program_combined_effect_source_unit_invocation(
  value : @publication_host.ClientEffectCombinedSourceUnit,
) -> @publication_host.ClientEffectLocalInvocation {
  @publication_host.client_effect_combined_source_unit_invocation(value)
}

///|
pub fn client_program_combined_effect_source_unit_dependency_bodies(
  value : @publication_host.ClientEffectCombinedSourceUnit,
) -> Array[(String, String, String)] {
  @publication_host.client_effect_combined_source_unit_dependency_bodies(value)
}

///|
#export_name("clientProgramPrepareCombinedEffectSourceUnit")
pub fn client_program_prepare_combined_effect_source_unit(
  publication : @publication_host.ClientEffectDirectSourcesPublication,
  unit : Int32,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectCombinedSourceUnit,
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  @publication_host.prepare_client_effect_combined_source_unit(
    publication, unit, retention, max_bytes, max_nodes, max_depth,
  )
}

///|
pub fn client_program_combined_effect_source_unit_catalog_bodies(
  value : @publication_host.ClientEffectCombinedSourceUnit,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, String, String)],
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  @publication_host.client_effect_combined_source_unit_catalog_bodies(
    value, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramIssueCombinedSourceEffectLocalResultArtifact")
pub fn client_program_issue_combined_source_effect_local_result_artifact(
  owner : @publication_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  source : @publication_host.ClientEffectCombinedSourceUnit,
  definition : @publication_host.ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  run_definition : @publication.PublicationContract,
  run_invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectLocalResultArtifact,
  @publication_host.ClientEffectLocalResultArtifactIssue,
] {
  @publication_host.issue_combined_source_client_effect_local_result_artifact(
    owner, inputs, exported, source, definition, receipt, admission, run_definition,
    run_invocation, observation, max_bytes, max_nodes, max_depth,
  )
}

///|
/// Both publication phases select the same installed originals and coverage.
fn client_program_installed_effect_source_originals(
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  capture_count : Int32,
  identity_count : Int32,
  source_count : Int32,
  input_count : Int32,
  max_nodes : Int32,
) -> Result[
  (
    @publication_host.ClientDirectAcquisitionOccurrences,
    Array[@publication_host.ClientDirectSourceOriginal],
  ),
  @publication.RunEvidenceValueIssue,
] {
  let direct = match
    @client_local_host.prepared_installed_effect_source_occurrences(
      plan, prepared, request,
    ) {
    Ok(Some(value)) => value
    _ => return Err(@publication.RunEvidenceReferenceMismatch("effect_run"))
  }
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  if count < 1 ||
    count > max_nodes ||
    capture_count != count ||
    identity_count != count ||
    source_count != count ||
    input_count != count {
    return Err(@publication.RunEvidenceReferenceMismatch("source_coverage"))
  }
  let originals : Array[@publication_host.ClientDirectSourceOriginal] = []
  for slot in 0..<count {
    match
      @client_local_host.prepared_installed_effect_managed_whole_source(
        plan, slot,
      ) {
      Ok((acquisition, _, _)) =>
        originals.push(@publication_host.WholeSourceOriginal(acquisition))
      Err(_) =>
        match
          @client_local_host.prepared_installed_effect_managed_query_requirement(
            plan, slot,
          ) {
          Ok(requirement) =>
            originals.push(@publication_host.QuerySourceOriginal(requirement))
          Err(_) =>
            return Err(@publication.RunEvidenceReferenceMismatch("source_task"))
        }
    }
  }
  Ok((direct, originals))
}

///|
/// Source-only Unit custody, without claiming unfinished Model observations.
pub fn client_program_prepare_installed_effect_source_unit_inputs(
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  compilation : @publication_host.ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  captures : Array[@query.CapturedInputSource],
  identities : Array[@query.CapturedSourceRelationIdentity],
  sources : Array[@publication.RunEvidenceValue],
  inputs : Array[@publication.RunEvidenceValue],
  authority_scope_cid : String,
  data_policy_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectSourceUnitInputs,
  @publication.RunEvidenceValueIssue,
] {
  let (direct, originals) = match
    client_program_installed_effect_source_originals(
      plan,
      prepared,
      request,
      captures.length(),
      identities.length(),
      sources.length(),
      inputs.length(),
      max_nodes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication_host.prepare_client_effect_source_unit_inputs(
    prepared, compilation, admission, definition, direct, captures, identities, originals,
    sources, inputs, authority_scope_cid, data_policy_cid, max_bytes, max_nodes,
    max_depth,
  )
}

///|
#export_name("clientProgramPreparePreconsumerEffectSourceUnit")
pub fn client_program_prepare_preconsumer_effect_source_unit(
  inputs : @publication_host.ClientEffectSourceUnitInputs,
  unit : Int32,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectCombinedSourceUnit,
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  @publication_host.prepare_client_effect_source_unit(
    inputs, unit, retention, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramPrepareInstalledEffectModelSourceUnit")
pub fn client_program_prepare_installed_effect_model_source_unit(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  inputs : @publication_host.ClientEffectSourceUnitInputs,
  unit : Int32,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectCombinedSourceUnit,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  @client_local_host.prepare_installed_effect_model_source_unit(
    run, plan, request, inputs, unit, retention, max_bytes, max_nodes, max_depth,
  )
}

///|
pub fn client_program_prepare_installed_effect_model_source_unit_catalog(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  inputs : @publication_host.ClientEffectSourceUnitInputs,
  unit : @publication_host.ClientEffectCombinedSourceUnit,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, String, String)],
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  @client_local_host.prepare_installed_effect_model_source_unit_catalog(
    run, plan, request, inputs, unit, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramPinInstalledEffectModelUnitResults")
pub fn client_program_pin_installed_effect_model_unit_results(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
) -> Result[
  @strategy.CapturedEffectLocalUnitInputs,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  @client_local_host.pin_installed_effect_model_unit_results(
    run, plan, request, captured, unit,
  )
}

///|
#export_name("clientProgramPrepareInstalledEffectModelUnitResultExport")
pub fn client_program_prepare_installed_effect_model_unit_result_export(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
) -> Result[
  @strategy.CapturedEffectLocalResultExport,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  @client_local_host.prepare_installed_effect_model_unit_result_export(
    run, plan, request, captured, inputs, index,
  )
}

///|
/// Bounded technical DATA from the original returned export Result only.
/// No compiler constructor names, body fields or current checks cross this port.
#export_name("clientProgramEffectModelUnitResultExportIssueKind")
pub fn client_program_effect_model_unit_result_export_issue_kind(
  result : Result[
    @strategy.CapturedEffectLocalResultExport,
    @client_local_host.ClientEffectUnitPreparationIssue,
  ],
) -> String? {
  match result {
    Ok(_) => None
    Err(Run(_)) => Some("run")
    Err(Evidence(_)) => Some("evidence")
    Err(Pin(_)) => Some("pin")
    Err(Artifact(_)) => Some("artifact")
    Err(Manifest(_)) => Some("manifest")
    Err(Retention(_)) => Some("retention")
    Err(Export(issue)) =>
      Some(
        match issue {
          MissingResult => "export.missing_result"
          ForeignOutput => "export.foreign_output"
          Export(issue) =>
            match issue {
              Unavailable => "export.completed.unavailable"
              NotCellRepresentation =>
                "export.completed.not_cell_representation"
              InvalidTarget => "export.completed.invalid_target"
              NotFinished => "export.completed.not_finished"
              Closed => "export.completed.closed"
              ForeignMaterial => "export.completed.foreign_material"
              Admission(_) => "export.completed.admission"
              Wire(_) => "export.completed.wire"
              Schema(_) => "export.completed.schema"
              ResultView(_) => "export.completed.result_view"
              CanonicalRow => "export.completed.canonical_row"
            }
        },
      )
  }
}

///|
/// Typed Artifact Result projection. The export Result has another Ok type;
/// no JS cast, tuple rebuild or message/cause traversal substitutes for this.
#export_name("clientProgramEffectModelUnitResultArtifactIssueKind")
pub fn client_program_effect_model_unit_result_artifact_issue_kind(
  result : Result[
    @publication_host.ClientEffectLocalResultArtifact,
    @client_local_host.ClientEffectUnitPreparationIssue,
  ],
) -> String? {
  match result {
    Ok(_) => None
    Err(Run(issue)) =>
      Some(
        match issue {
          ForeignOriginal => "run.foreign_original"
          InsufficientCapacity => "run.insufficient_capacity"
          Retired => "run.retired"
          Preparation(_) => "run.preparation"
          _ => "run"
        },
      )
    Err(Artifact(issue)) =>
      Some(
        match issue {
          ForeignOwner => "artifact.foreign_owner"
          MissingInput => "artifact.missing_input"
          ForeignDefinition => "artifact.foreign_definition"
          ForeignInvocation => "artifact.foreign_invocation"
          ForeignExport => "artifact.foreign_export"
          ForeignRun => "artifact.foreign_run"
          Context(_) => "artifact.context"
          Evidence(_) => "artifact.evidence"
          Artifact(_) => "artifact.issuance"
          Scope(_) => "artifact.scope"
        },
      )
    Err(Evidence(_)) => Some("evidence")
    Err(Pin(_)) => Some("pin")
    Err(Export(_)) => Some("export")
    Err(Manifest(_)) => Some("manifest")
    Err(Retention(_)) => Some("retention")
  }
}

///|
#export_name("clientProgramEffectModelUnitResultTask")
pub fn client_program_effect_model_unit_result_task(
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
) -> Int32? {
  @strategy.captured_effect_local_unit_result_at(inputs, index).map(result => {
    @strategy.captured_effect_local_result_task(result)
  })
}

///|
#export_name("clientProgramEffectModelUnitResultRequiresManagedExport")
pub fn client_program_effect_model_unit_result_requires_managed_export(
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
) -> Bool {
  match @strategy.captured_effect_local_unit_result_at(inputs, index) {
    Some(result) =>
      @strategy.captured_any_result_borrow_requires_managed_export(
        @strategy.captured_effect_local_result_borrow(result),
      )
    None => false
  }
}

///|
#export_name("clientProgramBeginInstalledEffectModelUnitManagedExport")
pub fn client_program_begin_installed_effect_model_unit_managed_export(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
  output : @execution.ManagedCompletedOutput[Int32],
  material : @execution.ManagedRetainedOutput[Int32],
) -> Result[ClientEffectManagedInputImport, ClientEffectManagedInputIssue] {
  let limits = match
    @client_local_host.installed_effect_model_unit_managed_export_limits(
      run, plan, request, captured, inputs, index, output, material,
    ) {
    Ok(limits) => limits
    Err(issue) => return Err(UnitPreparation(issue))
  }
  guard @strategy.captured_effect_local_unit_result_at(inputs, index)
    is Some(result) else {
    return Err(ForeignOutput)
  }
  begin_client_effect_result_import(
    None,
    None,
    Result(@strategy.captured_effect_local_result_borrow(result)),
    output,
    material,
    limits,
  )
}

///|
#export_name("clientProgramEffectModelUnitManagedExportOwner")
pub fn client_program_effect_model_unit_managed_export_owner(
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
  value : ClientEffectManagedInputImport,
) -> Result[
  @strategy.CapturedEffectLocalResultExport,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  guard value.preparation is Some(preparation) else {
    return Err(Export(ForeignOutput))
  }
  let exported = match
    @strategy.bind_captured_effect_local_unit_result_managed_export(
      inputs,
      index,
      value.output,
      value.bridge,
      preparation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  @strategy.retain_captured_effect_local_unit_result_pending_inputs(
    exported,
    value.limits.max_result_workspace_entries,
    value.limits.schema.max_bytes,
  )
  .map_err(issue => {
    @client_local_host.ClientEffectUnitPreparationIssue::Export(issue)
  })
  .map(_ => exported)
}

///|
#export_name("clientProgramEffectModelUnitResultCount")
pub fn client_program_effect_model_unit_result_count(
  inputs : @strategy.CapturedEffectLocalUnitInputs,
) -> Int32 {
  @strategy.captured_effect_local_unit_result_count(inputs)
}

///|
#export_name("clientProgramReleaseEffectModelUnitResults")
pub fn client_program_release_effect_model_unit_results(
  inputs : @strategy.CapturedEffectLocalUnitInputs,
) -> Bool {
  @strategy.release_captured_effect_local_unit_inputs(inputs)
}

///|
#export_name("clientProgramPrepareInstalledEffectModelSourceUnitArtifact")
pub fn client_program_prepare_installed_effect_model_source_unit_artifact(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  exported : @strategy.CapturedEffectLocalResultExport,
  combined : @publication_host.ClientEffectCombinedSourceUnit,
  receipt : @execution.CompletedRelationExportReceipt,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectLocalResultArtifact,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  @client_local_host.prepare_installed_effect_model_source_unit_artifact(
    run, plan, request, inputs, exported, combined, receipt, admission, definition,
    max_bytes, max_nodes, max_depth,
  )
}

///|
pub fn client_program_prepare_installed_effect_model_unit_manifest(
  run : @client_local_host.ClientInstalledManagedRun,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  invocation : @publication_host.ClientEffectLocalInvocation,
  artifacts : Array[@publication_host.ClientEffectLocalResultArtifact],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientEffectLocalManifest,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  @client_local_host.prepare_installed_effect_model_unit_manifest(
    run, plan, request, invocation, artifacts, max_bytes, max_nodes, max_depth,
  )
}

///|
/// The original Named Result exporter already owns projection/order and
/// bounded row encoding. No canonical-row reparse or Store write is needed
/// merely to establish this upstream semantic Artifact's exact receipt.
#export_name("clientProgramEffectModelUnitExportReceipt")
pub fn client_program_effect_model_unit_export_receipt(
  exported : @strategy.CapturedEffectLocalResultExport,
) -> Result[
  @execution.CompletedRelationExportReceipt,
  @execution.CompletedExportIssue,
] {
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  while true {
    match
      @execution.advance_completed_result_relation_export(preparation, 256) {
      Ok((true, _)) => break
      Ok((false, _)) => ()
      Err(issue) => return Err(issue)
    }
  }
  let stream = match
    @execution.finish_completed_result_relation_export_preparation(preparation) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  while true {
    match @execution.next_completed_output_export(stream) {
      Ok(Some(_)) => ()
      Ok(None) => break
      Err(issue) => {
        @execution.cancel_completed_output_export(stream)
        return Err(issue)
      }
    }
  }
  @execution.finish_completed_relation_export(stream).map(value => value.0)
}

///|
#export_name("clientProgramEffectModelUnitResultName")
pub fn client_program_effect_model_unit_result_name(
  inputs : @strategy.CapturedEffectLocalUnitInputs,
  index : Int32,
) -> String? {
  @strategy.captured_effect_local_unit_result_at(inputs, index).map(result => {
    @execution.managed_result_occurrence_name(
      @strategy.captured_any_result_borrow_occurrence(
        @strategy.captured_effect_local_result_borrow(result),
      ),
    )
  })
}

///|
#export_name("clientProgramBindOriginalEffectUnitArtifactRunContext")
pub fn client_program_bind_original_effect_unit_artifact_run_context(
  owner : @publication_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : @publication_host.ClientEffectLocalResultArtifact,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
) -> Result[Unit, @publication_host.ClientEffectLocalResultArtifactIssue] {
  @publication_host.bind_client_effect_unit_artifact_run_context(
    owner, inputs, artifact, admission, definition, invocation, observation,
  )
}

///|
#export_name("clientProgramOriginalEffectUnitArtifactDefinition")
pub fn client_program_original_effect_unit_artifact_definition(
  artifact : @publication_host.ClientEffectLocalResultArtifact,
) -> Result[
  @publication_host.ClientEffectLocalResultDefinition,
  @publication_host.ClientEffectLocalResultArtifactIssue,
] {
  match
    @publication_host.client_effect_unit_artifact_original_definition(artifact) {
    Some(value) => Ok(value)
    None => Err(ForeignDefinition)
  }
}

///|
#export_name("clientProgramCheckOriginalEffectUnitArtifactExport")
pub fn client_program_check_original_effect_unit_artifact_export(
  owner : @publication_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  artifact : @publication_host.ClientEffectLocalResultArtifact,
  exported : @strategy.CapturedEffectLocalResultExport,
  receipt : @execution.CompletedRelationExportReceipt,
) -> Result[Unit, @publication_host.ClientEffectLocalResultArtifactIssue] {
  @publication_host.check_client_effect_unit_artifact_export(
    owner, inputs, artifact, exported, receipt,
  )
}

///|
pub fn client_program_original_effect_unit_manifest_matches(
  manifest : @publication_host.ClientEffectLocalManifest,
  owner : @publication_host.PreparedClientEffectComputation,
  invocation : @publication_host.ClientEffectLocalInvocation,
  artifacts : Array[@publication_host.ClientEffectLocalResultArtifact],
) -> Bool {
  @publication_host.client_effect_local_manifest_matches(
    manifest, owner, invocation, artifacts,
  )
}

///|
#export_name("clientProgramPrepareInstalledEffectDirectSourcesPublication")
pub fn client_program_prepare_installed_effect_direct_sources_publication__js(
  js_arg_0 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication_host.ClientEffectCompilation,
  js_arg_4 : @publication.RunPublicationAdmission,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@query.CapturedInputSource],
  js_arg_7 : FixedArray[@query.CapturedSourceRelationIdentity],
  js_arg_8 : FixedArray[@publication.RunEvidenceValue],
  js_arg_9 : FixedArray[@publication.RunEvidenceValue],
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : Int32,
  js_arg_15 : Int32,
  js_arg_16 : Int32,
) -> Result[
  @publication_host.ClientEffectDirectSourcesPublication,
  @publication.RunEvidenceValueIssue,
] {
  let js_boundary_export_result = client_program_prepare_installed_effect_direct_sources_publication(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
    js_arg_16,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramCombinedEffectSourceUnitDependencyBodies")
pub fn client_program_combined_effect_source_unit_dependency_bodies__js(
  js_arg_0 : @publication_host.ClientEffectCombinedSourceUnit,
) -> FixedArray[(String, String, String)] {
  let js_boundary_export_result = client_program_combined_effect_source_unit_dependency_bodies(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramCombinedEffectSourceUnitCatalogBodies")
pub fn client_program_combined_effect_source_unit_catalog_bodies__js(
  js_arg_0 : @publication_host.ClientEffectCombinedSourceUnit,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
) -> Result[
  FixedArray[(String, String, String)],
  @publication_host.ClientEffectAcquiredEvidenceIssue,
] {
  let js_boundary_export_result = client_program_combined_effect_source_unit_catalog_bodies(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramPrepareInstalledEffectSourceUnitInputs")
pub fn client_program_prepare_installed_effect_source_unit_inputs__js(
  js_arg_0 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication_host.ClientEffectCompilation,
  js_arg_4 : @publication.RunPublicationAdmission,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@query.CapturedInputSource],
  js_arg_7 : FixedArray[@query.CapturedSourceRelationIdentity],
  js_arg_8 : FixedArray[@publication.RunEvidenceValue],
  js_arg_9 : FixedArray[@publication.RunEvidenceValue],
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : Int32,
  js_arg_13 : Int32,
  js_arg_14 : Int32,
) -> Result[
  @publication_host.ClientEffectSourceUnitInputs,
  @publication.RunEvidenceValueIssue,
] {
  let js_boundary_export_result = client_program_prepare_installed_effect_source_unit_inputs(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    Array::from_fixed_array(js_arg_8),
    Array::from_fixed_array(js_arg_9),
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramPrepareInstalledEffectModelSourceUnitCatalog")
pub fn client_program_prepare_installed_effect_model_source_unit_catalog__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication_host.ClientEffectSourceUnitInputs,
  js_arg_4 : @publication_host.ClientEffectCombinedSourceUnit,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
) -> Result[
  FixedArray[(String, String, String)],
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  let js_boundary_export_result = client_program_prepare_installed_effect_model_source_unit_catalog(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramPrepareInstalledEffectModelUnitManifest")
pub fn client_program_prepare_installed_effect_model_unit_manifest__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @publication_host.ClientEffectLocalInvocation,
  js_arg_4 : FixedArray[@publication_host.ClientEffectLocalResultArtifact],
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
) -> Result[
  @publication_host.ClientEffectLocalManifest,
  @client_local_host.ClientEffectUnitPreparationIssue,
] {
  let js_boundary_export_result = client_program_prepare_installed_effect_model_unit_manifest(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramOriginalEffectUnitManifestMatches")
pub fn client_program_original_effect_unit_manifest_matches__js(
  js_arg_0 : @publication_host.ClientEffectLocalManifest,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientEffectLocalInvocation,
  js_arg_3 : FixedArray[@publication_host.ClientEffectLocalResultArtifact],
) -> Bool {
  let js_boundary_export_result = client_program_original_effect_unit_manifest_matches(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
  )
  js_boundary_export_result
}
