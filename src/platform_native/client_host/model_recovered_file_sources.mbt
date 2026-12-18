///|
/// The adopted File work and its authenticated, ordered input snapshots.
/// No path is opened during this selection.
pub struct NativeRecoveredWholeModelFiles {
  claim : NativeClaimedModelResume
  snapshots : Array[@local.ClientWholeSourceSnapshot]
}

///|
pub(all) enum NativeRecoveredWholeModelFileIssue {
  RecoveredFileSelection
  RecoveredFilePreparation(NativeLocalFilePreparationIssue)
  RecoveredFileCapture(@local.ClientSourceCaptureIssue)
  RecoveredFileModel(NativeRecoveredModelAdmissionIssue)
}

///|
/// Admit the existing File capacities and Model scopes on the same recovery
/// Request, using the authenticated captures from the acknowledged claim.
pub fn[Input, Providers] NativeLocalFileRun::admit_recovered_whole_model(
  self : Self,
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : NativeSavedModelWorkPreparation[Providers],
  contracts : @local.ClientInstalledSequenceContracts,
  claim : NativeClaimedModelResume,
  component : (@execution.GeneratedSequence, @execution.GeneratedSequence?) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
) -> Result[
  @local.ClientInstalledManagedRun,
  NativeRecoveredWholeModelFileIssue,
] {
  let materials = prepared.materials
  let program = materials.prepared
  let graphs = materials.compilation.infers
  let bodies = claim.source_captures()
  guard self.sources is None &&
    self.declarations is Some(declarations) &&
    bodies.length() > 0 &&
    native_model_plan_quantities(graphs) is Some(quantities) &&
    @host.client_request_identity_relation(request, claim.original.request)
    is SameRequest else {
    return Err(RecoveredFileSelection)
  }
  let occurrences = match
    @local.request_model_recovery_direct_occurrences(
      parent, input, request, definition, program,
    ) {
    Ok(value) => value
    Err(_) => return Err(RecoveredFileSelection)
  }
  guard @host.client_direct_acquisition_occurrence_count(occurrences) ==
    bodies.length() else {
    return Err(RecoveredFileSelection)
  }
  let originals = Array(capacity=bodies.length())
  for index in 0..<bodies.length() {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, source, _)) &&
      @local.select_installed_source_input(program, request, stage, source)
      is Ok(@sourceviews.WholeInputRoute(original)) else {
      return Err(RecoveredFileSelection)
    }
    originals.push(original)
  }
  let (sources, capacities, _, _) = match
    collect_native_local_whole_file_inputs(
      program, declarations, contracts, occurrences, originals,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RecoveredFilePreparation(issue))
  }
  let domain = @publication.publication_contract_identity(definition)
  let snapshots = Array(capacity=bodies.length())
  for index in 0..<bodies.length() {
    let recovered = @local.read_client_whole_source_snapshot(
      bodies[index],
      capacities[index],
      domain + "/" + index.to_string(),
      (bytes, nodes, depth) => {
        @local.reserve_request_model_recovery_snapshot(
          parent, input, request, definition, bytes, nodes, depth,
        )
        is Ok(_)
      },
    )
    match recovered {
      Err(issue) => return Err(RecoveredFileCapture(issue))
      Ok(value) => snapshots.push(value)
    }
  }
  let scopes = match
    prepare_native_recovered_model_read_scopes(
      parent,
      input,
      request,
      definition,
      materials,
      prepared.compiled,
      prepared.bounds,
      quantities,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RecoveredFileModel(RecoveredModelScopes(issue)))
  }
  retain_reads(
    native_local_model_read_ownership(
      prepared.compiled,
      definition,
      graphs,
      scopes,
    ),
  )
  let managed = @local.prepare_request_recovered_whole_model_managed_run(
    parent,
    input,
    request,
    definition,
    materials,
    prepared.compiled,
    contracts,
    scopes,
    1,
    native_local_request_provider_factory(),
    (_, _, prefix, suffix) => component(prefix, suffix),
    { occurrences, sources: capacities, snapshots, },
  ) catch {
    issue => return Err(RecoveredFileModel(RecoveredModelModule(issue)))
  }
  self.sources = Some(WholeSet(sources))
  self.model_recovery = Some({ claim, snapshots, })
  Ok(managed)
}

///|
fn close_recovered_whole_file_captures(
  captures : Array[@local.ClientAccountedSourceCapture],
) -> Bool {
  for index = captures.length() - 1; index >= 0; index = index - 1 {
    if !@local.close_accounted_client_source_capture(
        captures[index],
        quantum=@local.whole_file_current_work(),
      ) {
      return false
    }
  }
  true
}

///|
fn NativeClientRelationFileWork::whole_file_evidence_input(
  self : Self,
  index : Int32,
) -> Result[
  (@execution_query.CapturedInputSource, @rows.RowSourceCapture?),
  NativeClientSourceWorkIssue,
] {
  match self.source {
    Managed(physical, _) =>
      match physical[index].capture() {
        Err(issue) => Err(RelationFile(issue))
        Ok(capture) =>
          @rows.row_capture_source(capture)
          .map_err(issue => CaptureIdentity(issue))
          .map(source => (source, Some(capture)))
      }
    RestoredWhole(restored, _) =>
      match @local.accounted_client_source_capture_source(restored[index]) {
        Some(source) => Ok((source, None))
        None => Err(FileWorkSourceBinding)
      }
    Single(_) => Err(FileWorkSourceBinding)
  }
}

///|
/// Publish the completed File continuation through the existing Source
/// result contexts, original Store, and atomic terminal write.
pub fn[E] NativeLocalJournalCapture::publish_completed_original_model_file(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  run : NativeLocalValuesRunDefinition,
  file : NativeLocalFileRun,
  model : NativeClientMockModelWork,
  graphs : Array[@host.ClientInferPlanGraph],
  generations : Array[String],
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse_model : (NativeClientMockModelIssue) -> E,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
) -> Result[NativeClientSavedRunState, E] {
  guard file.work is Some(work) &&
    result_payload_bytes > 0L && result_payload_bytes <= 2147483647L &&
    work.publication_limits(result_payload_bytes.to_int()) is Some((_, limits)) &&
    work.publication_entry_limits() is Some((_, evidence_entries)) else {
    return Err(refuse(SourceGeometry))
  }
  let normalization = match @host.issue_prepared_client_local_normalization(work.prepared) {
    Ok(value) => value
    Err(issue) => return Err(refuse(SourceWork(Normalization(issue))))
  }
  let terminal = publisher.atomic_values_terminal(reference)
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(refuse(BusinessEntry(issue)))
  }
  retain(BusinessEntered(true))
  let prepared = model.finish_model_run_observation([model], graphs).map_err(refuse_model)
    .bind(_ => work.bind_model_publication(model).map_err(issue => {
      match issue {
        Work(cause) => refuse(SourceWork(cause))
        _ => refuse(SourceGeometry)
      }
    }))
    .bind(_ => {
      work.prepare_original_local_file_publication(
        publisher, terminal, normalization, run, generations, result_payload_bytes,
        authoring, intent, occurrence, limits, retain, model=Some(model),
      ).map_err(refuse)
    })
  let returned = operation.return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  prepared.bind(pending => returned.bind(_ => {
    self.finish_original_pure_publication(
      publisher, reference, run.compiled, pending, terminal, evidence_entries,
      retain, model=Some(model),
    ).map_err(refuse)
  }))
}
