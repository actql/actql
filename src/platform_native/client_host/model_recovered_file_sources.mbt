///|
/// The adopted File work and its authenticated, ordered input snapshots.
/// No path is opened during this selection.
pub struct NativeRecoveredWholeModelFiles {
  owner : NativeModelCompletionOwner
  priv snapshots : Array[NativeRecoveredModelFileSnapshot?]
  priv listings : NativeLocalListingOrigins
  priv lookup : NativeModelSourceBody?
}

///|
priv enum NativeRecoveredModelFileSnapshot {
  WholeModelFileSnapshot(
    @local.ClientWholeSourceSnapshot,
    @local.ClientInstalledWholeSourceCapacity,
    @rows.RowDeclaration?,
  )
  QueryModelFileSnapshot(
    NativeWaitingModelQuerySource,
    @planning.QueryRequirement,
    @local.ClientInstalledCaptureCapacity,
    @rows.RowDeclaration?,
  )
}

///|
/// Decode the authenticated body at the receiving occurrence chosen by the
/// Plan. A rejected body is never offered to another Source receiver.
fn read_recovered_model_file_snapshot(
  body : Bytes,
  binding : String,
  receiver : @local.ClientSavedSourceReceiver,
  declaration : @rows.RowDeclaration?,
  fund : (Int32, Int32, Int32) -> Result[Unit, @local.ClientSourceCaptureIssue],
) -> Result[NativeRecoveredModelFileSnapshot, @local.ClientSourceCaptureIssue] {
  match receiver {
    @local.RestoredWhole(capacity) =>
      @local.read_client_whole_source_snapshot(body, capacity, binding, fund).map(snapshot => {
          WholeModelFileSnapshot(snapshot, capacity, declaration)
        },
      )
    @local.RestoredQuery(requirement, capacity) =>
      read_waiting_model_query_source(
        body,
        binding,
        @planning.query_requirement_guards(requirement).max_rows,
        fund,
      ).bind(snapshot => {
        guard snapshot.requirement_cid ==
          @planning.query_requirement_cid(requirement) else {
          return Err(BindingMismatch)
        }
        Ok(QueryModelFileSnapshot(snapshot, requirement, capacity, declaration))
      })
  }
}

///|
fn NativeRecoveredModelFileSnapshot::original(
  self : Self,
) -> @host.ClientInferSourceOriginal {
  match self {
    WholeModelFileSnapshot(_, capacity, _) =>
      @host.Whole(@local.installed_whole_source_original(capacity))
    QueryModelFileSnapshot(_, requirement, _, _) => @host.Query(requirement)
  }
}

///|
fn NativeRecoveredModelFileSnapshot::wires(
  self : Self,
) -> (String, String, String, String) {
  match self {
    WholeModelFileSnapshot(snapshot, _, _) =>
      (
        snapshot.source_evidence,
        snapshot.input_logical,
        snapshot.started,
        snapshot.completed,
      )
    QueryModelFileSnapshot(snapshot, _, _, _) =>
      (
        snapshot.evidence,
        snapshot.logical,
        snapshot.started,
        snapshot.completed,
      )
  }
}

///|
priv struct NativeRecoveredSourceView {
  reference : String
  cid : String
  declaration : @rows.RowDeclaration?
}

///|
fn native_recovered_source_view(
  original : @host.ClientInferSourceOriginal,
  declaration : @rows.RowDeclaration?,
) -> NativeRecoveredSourceView? {
  let facts = match original {
    @host.Whole(acquisition) =>
      @planning.source_acquisition_evidence_facts(acquisition)
    @host.Query(requirement) =>
      @planning.query_requirement_source_evidence_facts(requirement)
  }
  facts.map(facts => {
    reference: facts.source_ref,
    cid: facts.source_contract_cid,
    declaration,
  })
}

///|
// Recover the checked Source view and its selected listing declaration. A
// saved row cannot select its own issuer or supply a substitute view CID.
fn NativeRecoveredModelFileSnapshot::source_view(
  self : Self,
) -> NativeRecoveredSourceView? {
  let declaration = match self {
    WholeModelFileSnapshot(_, capacity, declaration) =>
      declaration.filter(_ => {
        @rows.row_input_acquisition_is_listing(
          @local.installed_whole_source_acquisition(capacity),
        )
      })
    QueryModelFileSnapshot(_, _, _, declaration) => declaration
  }
  native_recovered_source_view(self.original(), declaration)
}

///|
fn NativeRecoveredModelFileSnapshot::restore(
  self : Self,
  binding : String,
  ledger : @resources.Ledger,
  current : () -> Bool,
  request : @host.ClientRequestIdentity,
  listings : NativeLocalListingOrigins,
) -> Result[
  @local.ClientAccountedSourceCapture,
  @local.ClientSourceCaptureIssue,
] {
  let reference_issuer = self
    .source_view()
    .bind(view => listings.reference_issuer_for_snapshot(view, request, current))
  match self {
    WholeModelFileSnapshot(snapshot, capacity, _) =>
      snapshot.restore(capacity, binding, ledger, current, reference_issuer?)
    QueryModelFileSnapshot(snapshot, requirement, capacity, _) =>
      @local.restore_accounted_client_source_capture(
        requirement,
        snapshot.requirement_cid,
        binding,
        snapshot.binding,
        snapshot.descriptor,
        snapshot.rows,
        ledger,
        capacity,
        current,
        reference_issuer?,
      )
  }
}

///|
priv struct NativeRecoveredProjectListings {
  selection : String
  catalogs : Array[NativeLocalProjectListingCatalog]
}

///|
pub struct NativeLocalListingOrigins {
  priv project : NativeRecoveredProjectListings?
  priv declared : Array[LocalProjectMockFileSource]?
}

///|
pub fn NativeLocalFileRun::model_listing_origins(
  self : Self,
  declared : Array[LocalProjectMockFileSource]?,
) -> NativeLocalListingOrigins {
  let originals = match declared {
    Some(_) => declared
    None => self.declared_sources().bind(files => files.listings)
  }
  { project: self.recovered_project_listings, declared: originals, }
}

///|
fn NativeLocalFileRun::recovered_listing_origins(
  self : Self,
) -> NativeLocalListingOrigins {
  self.model_listing_origins(None)
}

///|
fn NativeLocalListingOrigins::reference_issuer_for_snapshot(
  self : Self,
  view : NativeRecoveredSourceView,
  request : @host.ClientRequestIdentity,
  current : () -> Bool,
) -> @values.ReferenceIssuer? {
  view.declaration.bind(original => {
    self.reference_issuer_for_view(
      original,
      view.reference,
      view.cid,
      request,
      current,
    )
  })
}

///|
// The checked Lookup must have exactly one matching saved listing occurrence.
// The checked left slots choose candidates before any saved view is read.
// A selected slot that cannot supply a File declaration may have no view.
fn NativeLocalListingOrigins::select_lookup_listing(
  self : Self,
  origin : NativeModelContentOrigin,
  slots : Iter[Int32?],
  source_at : (Int32) -> Result[NativeRecoveredSourceView?, Unit],
  request : @host.ClientRequestIdentity,
  current : () -> Bool,
) -> (Int32, @rows.RowDeclaredView, @values.ReferenceIssuer)? {
  let mut selected = None
  for slot in slots {
    guard slot is Some(index) else { return None }
    let view = match source_at(index) {
      Ok(Some(view)) => view
      Ok(None) => continue
      Err(_) => return None
    }
    guard origin.listing_view(view.reference, view.cid) is Some(listing) else {
      continue
    }
    guard selected is None &&
      view.declaration is Some(bound) &&
      physical_equal(bound, origin.declaration) &&
      self.reference_issuer_for_snapshot(view, request, current) is Some(issuer) else {
      return None
    }
    selected = Some((index, listing, issuer))
  }
  selected
}

///|
fn NativeLocalListingOrigins::reference_issuer_for_view(
  self : Self,
  declaration : @rows.RowDeclaration,
  source_ref : String,
  source_cid : String,
  request : @host.ClientRequestIdentity,
  current : () -> Bool,
) -> @values.ReferenceIssuer? {
  let authority = @host.client_request_authority_scope_cid(request)
  if self.project.bind(project => {
      project.reference_scope(declaration, source_ref, source_cid, authority)
    })
    is Some(scope) {
    return Some(
      @values.bind_scoped_resource_reference_issuer(scope, _ => current()),
    )
  }
  guard self.declared is Some(files) &&
    files
    .iter()
    .find_first(file => {
      physical_equal(file._retained_original._retained_declaration, declaration) &&
      file.references.authority == authority &&
      file.references.known is Some(_) &&
      file._retained_listings.any(pair => {
        pair.1.listing.source_ref == source_ref &&
        pair.1.listing.view_cid == source_cid
      })
    })
    is Some(file) else {
    return None
  }
  let references = file.references
  Some(
    @values.bind_scoped_resource_reference_issuer(
      {
        provider_namespace: references.provider,
        resource_kind: "file",
        provider_identity_cid: references.scope,
        authority_scope_cid: authority,
        boundary_cid: references.scope,
      },
      _ => references.known is Some(_) && current(),
    ),
  )
}

///|
fn NativeRecoveredProjectListings::reference_scope(
  self : Self,
  declaration : @rows.RowDeclaration,
  reference : String,
  contract_cid : String,
  scope : String,
) -> @values.ResourceReferenceScope? {
  guard @rows.row_declaration_view(declaration, reference)
    is Some({ resource: "files", view_cid, .. }) &&
    view_cid == contract_cid &&
    self.catalogs
    .iter()
    .find_first(binding => {
      physical_equal(binding.catalog.declaration, declaration)
    })
    is Some(binding) else {
    return None
  }
  Some(project_file_reference_scope(binding, scope))
}

///|
/// The completed Model and its already selected Run lend the Whole Sources.
pub struct NativeWholeModelRecovery {
  priv request : @host.ClientRequestIdentity
  priv definition : @publication.PublicationContract
  plan : NativeOriginalModelHttpRecoveryPlan
  priv owner : NativeModelCompletionOwner
  priv captures : NativeModelSourceInventory
  priv project_source_selection : String?
}

///|
pub(all) enum NativeRecoveredWholeModelFileIssue {
  RecoveredFileSelection
  RecoveredFileRead(NativeLocalAdoptionIssue)
  RecoveredFileStore(NativeLocalStoreOperationIssue)
  RecoveredFilePreparation(NativeLocalFilePreparationIssue)
  RecoveredFileCapture(@local.ClientSourceCaptureIssue)
  RecoveredFileModel(NativeRecoveredModelAdmissionIssue)
}

///|
pub(all) enum NativeInstalledWholeModelResumeIssue {
  WholeModelAdoption(NativeLocalAdoptionIssue)
  WholeModelStore(NativeLocalStoreOperationIssue)
  WholeModelFile(NativeRecoveredWholeModelFileIssue)
}

///|
/// A missing or changed Project cannot fall back to another installed port.
fn verify_recovered_project_selection(
  expected : String?,
  actual : String?,
) -> Result[Unit, NativeInstalledWholeModelResumeIssue] {
  if expected != actual {
    return Err(WholeModelFile(RecoveredFileSelection))
  }
  Ok(())
}

///|
/// An explicit Operator command can borrow the retained settings before it
/// builds the Site ports from the Session's selected originals. Only an SDK
/// adoption owns the SDK Source and Environment check, including its refusal.
fn NativeLocalJournalCapture::adopted_model_source_in_original_read(
  self : Self,
  principal : String,
) -> Result[NativeLocalInstalledSources?, NativeLocalAdoptionIssue] {
  if self.opening is JournalAcquired(host) &&
    !(host.session.retained_product is Some({ sdk_adoption_started: true, .. })) &&
    host.session.source_originals is Some(selected) {
    return self
      .authorize_source_access(RequireSourceOriginal)
      .bind(_ => self.read_adopted_source_material(selected, principal, false))
      .map(_ => {
        Some(selected).filter(source => {
          source.model_positions_match(
            host.session.operator_settings.map(value => value.0),
          )
        })
      })
  }
  self
  .adopted_sdk_source_in_original_read()
  .map(installation => installation.bind(context => context.source))
}

///|
/// Recreate descriptions and reader capabilities only. Both kinds of Work
/// consume the saved captures, never a new directory listing.
fn NativeLocalFileRun::restore_model_project_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  expected : String?,
  files : NativeLocalDeclaredFileSources?,
  principal : String,
  scope : String,
  project_files : NativeLocalProjectFiles?,
  project_workspace : Int64,
  base_environment : () -> Result[
    @checked.CheckEnvironment,
    NativeLocalAdoptionIssue,
  ],
) -> Result[Unit, NativeInstalledWholeModelResumeIssue] {
  // A saved Project extends the same declared Environment as submission.
  if expected is Some(cid) {
    let selected = match
      journal.project_source_selection_for_origin_in_original_read(Some(cid)) {
      Ok(value) => value
      Err(issue) => return Err(WholeModelAdoption(issue))
    }
    let http = match
      journal.project_http_originals_in_original_read(selected, principal) {
      Ok(http) => http
      Err(issue) => return Err(WholeModelAdoption(issue))
    }
    if http is Some(original) {
      self.retain_project_source_selection(original)
    }
    let base = match base_environment() {
      Ok(value) => value
      Err(issue) => return Err(WholeModelAdoption(issue))
    }
    let prepared = match files {
      Some(declared) => declared.prepare_check_environment(base)
      None => Ok(base)
    }
    match
      prepared.bind(environment => {
        journal
        .prepare_project_files(selected, environment, principal, None)
        .bind(project => {
          guard project is Some(original) else { return Ok(None) }
          guard original.origin.cid() == cid &&
            project_files is Some(open_directory) else {
            return Err(Selection)
          }
          self
          .bind_project_files(
            journal, principal, scope, open_directory, project_workspace, original,
          )
          .map(value => Some(value))
        })
      }) {
      Ok(Some(_)) => ()
      Ok(None) if http is Some(_) => ()
      Ok(None) => return Err(WholeModelFile(RecoveredFileSelection))
      Err(issue) => return Err(WholeModelFile(RecoveredFilePreparation(issue)))
    }
  }
  Ok(())
}

///|
/// Restore the held Whole File inputs under the selected Model owner. Keep the
/// managed owner before returning the Business scope even if that return fails.
pub fn[Input] NativeLocalFileRun::admit_installed_whole_model_resume(
  self : Self,
  journal : NativeLocalJournalCapture,
  request : NativeOriginalModelResumeRequest[Input],
  recovery : NativeWholeModelRecovery,
  provider : (
    Int32,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
  retain_managed : (@local.ClientInstalledManagedRun) -> Unit,
  publication_original~ : (String, NativeLocalRunPolicyBinding?),
  site~ : NativeLocalSiteInventory? = None,
  project_files~ : NativeLocalProjectFiles? = None,
  project_workspace~ : Int64 = 0L,
  query_contracts~ : (String, String)?,
) -> Result[@local.ClientInstalledManagedRun, NativeOriginalModelResumeIssue] {
  guard recovery.plan.materials is TaskMaterials(_) else {
    return Err(ResumeRecoveredFileSelection)
  }
  let (principal, _) = request.subjects
  let operation = request.operation
  let expected = recovery.project_source_selection
  fn retain_refusal(issue : NativeInstalledWholeModelResumeIssue) -> Unit {
    if issue is WholeModelFile(file) &&
      recovered_model_capacity_refusal(file) is Some(refusal) {
      defer_recovered_source_reservation_refusal(
        request, recovery, publication_original, refusal,
      )
    }
  }
  fn select() -> Result[
    (NativeLocalModelSource, Result[String?, NativeLocalAdoptionIssue]),
    NativeInstalledWholeModelResumeIssue,
  ] {
    let installed = match
      journal.adopted_model_source_in_original_read(principal) {
      Ok(value) => value
      Err(issue) => return Err(WholeModelAdoption(issue))
    }
    let files = if installed is Some(sources) {
      match
        self.prepare_installed_declarations(journal, sources, principal, (
          retained,
          working,
        ) => journal.fund_saved_result_read_metadata(retained, working)) {
        Ok(value) => value
        Err(issue) =>
          return Err(WholeModelFile(RecoveredFilePreparation(issue)))
      }
    } else {
      None
    }
    self
    .restore_model_project_in_original_read(
      journal,
      expected,
      files,
      principal,
      @host.client_request_authority_scope_cid(recovery.request),
      project_files,
      project_workspace,
      () => journal.adopted_operator_environment_in_original_read(),
    )
    .bind(_ => {
      self
      .input_catalog(
        files,
        self.recovered_request_sites(
          site.filter(_ => {
            installed.bind(sources => sources.https_site()) is Some(_)
          }),
        ),
        installed,
      )
      .recovered_model_inputs(recovery.plan.compiled.owner)
    })
    .bind(input => {
      verify_recovered_project_selection(
        expected,
        self.selected_project_model_source(Some(input)),
      ).map(_ => {
        let root = if input.resident is Some(_) {
          journal.managed_root_path_in_original_read()
        } else {
          Ok(None)
        }
        (input, root)
      })
    })
  }
  let selected = select().map_err(issue => {
    retain_refusal(issue)
    issue
  })
  selected
  .bind(source => {
    operation
    .enter_business_from_original_read()
    .map_err(issue => WholeModelStore(issue))
    .bind(_ => {
      let admitted = self
        .admit_recovered_whole_model(
          request, recovery, source, provider, retain_reads, query_contracts,
        )
        .map_err(issue => WholeModelFile(issue))
        .map(managed => {
          retain_managed(managed)
          managed
        })
      operation.finish_original_business(
        admitted,
        issue => WholeModelStore(issue),
        on_return=() => if admitted is Err(issue) { retain_refusal(issue) },
      )
    })
  })
  .map_err(classify_recovered_file_model_resume)
}

///|
// Classify the returned source recovery once. The CLI and SDK project this
// into their existing response families. Refusal retention above keeps the
// original issue and still waits for the exact business return.
fn classify_recovered_file_model_resume(
  issue : NativeInstalledWholeModelResumeIssue,
) -> NativeOriginalModelResumeIssue {
  match issue {
    WholeModelAdoption(cause) | WholeModelFile(RecoveredFileRead(cause)) =>
      ResumeJournal(cause)
    WholeModelStore(cause) | WholeModelFile(RecoveredFileStore(cause)) =>
      ResumeStore(cause)
    WholeModelFile(RecoveredFileSelection) => ResumeRecoveredFileSelection
    WholeModelFile(RecoveredFilePreparation(cause)) =>
      ResumeRecoveredFilePreparation(cause)
    WholeModelFile(RecoveredFileCapture(cause)) => {
      let capture = NativeClientSourceWorkIssue::RestoredSourceCapture(cause)
      if capture.is_restored_execution_capacity_refusal() {
        ResumeRecoveredFileCaptureCapacity(capture)
      } else {
        ResumeRecoveredFileCapture(capture)
      }
    }
    WholeModelFile(RecoveredFileModel(RecoveredModelQuantities)) =>
      ResumeRecoveredFileQuantities
    WholeModelFile(RecoveredFileModel(cause)) => ResumeAdmission(cause)
  }
}

///|
// The recovered owner and publisher still own the same returned Read. A
// failed Source reservation cannot enter a new Model call. The writer
// rechecks the live owner, saved call inventory and physical return.
fn[Input] defer_recovered_source_reservation_refusal(
  request : NativeOriginalModelResumeRequest[Input],
  recovery : NativeWholeModelRecovery,
  publication_original : (String, NativeLocalRunPolicyBinding?),
  refusal : NativeLocalSourceReadFailure,
) -> Unit {
  let operation = request.operation
  let receiver = operation.receiver
  let journal = receiver.capture
  let (installation, sdk_policy) = publication_original
  let (principal, connection) = request.subjects
  guard receiver.run_stop_after_return is None &&
    journal.opening is JournalAcquired(host) &&
    host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      recovery.request,
      recovery.definition,
      installation,
      request.store,
      sdk_policy~,
    )
    is Ok(publisher) else {
    return
  }
  let start = ResumedModelValuesStart({
    journal: host.journal,
    request: recovery.request,
    owner: recovery.owner,
    binding: publisher.store_binding,
    clock: request.clock,
  })
  let reference = match recovery.owner {
    CheckpointOwner(claim) => claim.selected.reference()
    SettledOwner(original) => original.submitted.reference
  }
  if capture_returned_work_model_scopes(
      start,
      [],
      journal,
      publisher.definition,
    )
    is Some(scopes) {
    journal.defer_returned_work_failure(
      operation,
      start,
      publisher,
      reference,
      @host.client_compiled_run_result_names(recovery.plan.compiled),
      Some(scopes),
      SourceRefusal(refusal),
      request.clock,
      None,
      [],
    )
    |> ignore
  }
}

///|
/// Admit the existing File capacities and Model scopes on the same recovery
/// Request, using the authenticated captures of the selected original.
fn[Input] NativeLocalFileRun::admit_recovered_whole_model(
  self : Self,
  original : NativeOriginalModelResumeRequest[Input],
  recovery : NativeWholeModelRecovery,
  source : (NativeLocalModelSource, Result[String?, NativeLocalAdoptionIssue]),
  component : (
    Int32,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
  query_contracts : (String, String)?,
) -> Result[
  @local.ClientInstalledManagedRun,
  NativeRecoveredWholeModelFileIssue,
] {
  let { parent, input, contracts, .. } = original
  let { request, definition, plan: prepared, owner, captures: inventory, .. } = recovery
  guard prepared.materials is TaskMaterials(materials) else {
    return Err(RecoveredFileSelection)
  }
  let content = native_scheduled_model_content(
    prepared.compiled,
    materials.compilation,
  )
  let program = materials.prepared
  let graphs = materials.compilation.infers
  let listings = self.recovered_listing_origins()
  match (recovery.project_source_selection, listings.project) {
    (None, None) => ()
    (Some(cid), Some(project)) if cid == project.selection => ()
    (Some(cid), None) if self.project_source_selection is Some(http) &&
      http.selection_cid == cid &&
      self.project_file_selection is None => ()
    _ => return Err(RecoveredFileSelection)
  }
  guard self.sources is None &&
    native_model_plan_quantities(graphs) is Some(quantities) &&
    @host.client_request_identity_relation(request, owner.request())
    is SameRequest else {
    return Err(RecoveredFileSelection)
  }
  let keyed = source.0.keyed
  let occurrences = match
    @local.request_model_recovery_direct_occurrences(
      parent, input, request, definition, program,
    ) {
    Ok(value) => value
    Err(_) => return Err(RecoveredFileSelection)
  }
  let count = @host.client_direct_acquisition_occurrence_count(occurrences)
  guard count > 0 else { return Err(RecoveredFileSelection) }
  // These vectors and state cells coexist with the already decoded journal
  // receipts. Charge the actual original occurrence count before constructing
  // the sparse receivers or their snapshot carriers.
  match
    @local.reserve_request_model_recovery_construction(
      parent,
      input,
      request,
      definition,
      () => {
        let n = count.to_int64()
        @execution.preparation_array_representation(3L, 3L * n, true)
        .bind(layout => {
          @execution.preparation_representation_cost({
            ..layout,
            record_headers: layout.record_headers + 2L * n,
            reference_slots: layout.reference_slots + 2L * n,
            scalar_words: layout.scalar_words + 2L * n,
          })
        })
        .bind(bytes => @execution.execution_capacity(bytes, bytes))
      },
    ) {
    Err(issue) =>
      return Err(RecoveredFileCapture(@local.RecoveryRequestFunding(issue)))
    Ok(_) => ()
  }
  let bodies = Array(capacity=count)
  for index in 0..<count {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, input, _)) &&
      inventory.observe_source(@strategy_view.DirectInput(stage~, input~))
      is Ok(position) else {
      return Err(RecoveredFileSelection)
    }
    bodies.push(position)
  }
  let lookup = match keyed {
    None => None
    Some(plan) => {
      guard @strategy_view.checked_source_occurrence_address(
          @host.client_keyed_acquisition_check(plan.acquisition),
        )
        is Some(@strategy_view.LookupInput(..) as address) &&
        inventory.observe_source(address) is Ok(position) else {
        return Err(RecoveredFileSelection)
      }
      match position {
        UnopenedSource => None
        SavedSourceBody(body) => Some(body)
      }
    }
  }
  let readers = source.0.recovery_readers(inventory.progress, source.1)
  let (originals, has_query) = @local.request_model_recovery_source_routes(
    parent,
    input,
    request,
    definition,
    program,
    occurrences,
    slot => {
      match bodies[slot] {
        SavedSourceBody(original) => Some(original.body)
        UnopenedSource => None
      }
    },
    requirement_for=(subject, facts) => source.0.requirement_for(subject, facts),
  ) catch {
    issue => return Err(RecoveredFileModel(RecoveredModelModule(issue)))
  }
  let selected : Result[
    (
      NativeLocalManagedFileSources,
      @local.ClientInstalledCapturePlanSources,
      Array[Int64],
      Array[Int64],
    ),
    NativeRecoveredWholeModelFileIssue,
  ] = if has_query {
    guard query_contracts is Some((query, evidence)) else {
      return Err(RecoveredFilePreparation(MissingQueryContracts))
    }
    let reads = originals[:]
    @local.collect_recovered_request_native_query_inputs(
      parent,
      input,
      request,
      definition,
      program,
      occurrences,
      reads,
      query,
      evidence,
      protocols => {
        let (sources, capacities, transport, execution) = collect_native_query_capture_inputs(
          program,
          readers,
          occurrences,
          protocols,
          (query, evidence),
          contracts,
          reads,
        ) catch {
          FilePreparationStop(issue) =>
            return Err(RecoveredFilePreparation(issue))
        }
        Ok(((Query(sources, keyed), transport, execution), capacities))
      },
      issue => RecoveredFileModel(RecoveredModelModule(issue)),
    ).map(value => {
      let ((sources, transport, execution), capacities) = value
      (sources, capacities, transport, execution)
    })
  } else {
    collect_native_local_whole_model_inputs(
      program, readers, contracts, occurrences, originals,
    )
    .map(value => {
      let (sources, whole, transport, execution) = value
      (
        sources,
        @local.ClientInstalledCapturePlanSources::{ queries: [], whole, },
        transport,
        execution,
      )
    })
    .map_err(issue => RecoveredFilePreparation(issue))
  }
  let (sources, capacities, transport, execution) = match selected {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let sources = match
    bind_native_model_lookup_acquisition(
      sources,
      materials.compilation,
      listings,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RecoveredFilePreparation(issue))
  }
  let domain = @publication.publication_contract_identity(definition)
  let snapshots = Array(capacity=count)
  let receiving : Array[@local.ClientRecoveredModelInput] = Array(
    capacity=count,
  )
  let mut query_index = 0
  for index in 0..<count {
    let binding = domain + "/" + index.to_string()
    let fund = (bytes, nodes, depth) => {
      @local.reserve_request_model_recovery_snapshot(
        parent, input, request, definition, bytes, nodes, depth,
      ).map_err(issue => {
        @local.ClientSourceCaptureIssue::RecoveryRequestFunding(issue)
      })
    }
    let (receiver, declaration) = match originals[index] {
      @sourceviews.WholeInputRoute(_) => {
        let port = match sources {
          WholeSet(inputs, _) => inputs.get(index)
          Query(inputs, _) =>
            match inputs.get(index) {
              Some({ input: SupplyRows(input), }) => Some(input)
              _ => None
            }
        }
        guard port is Some(port) else { return Err(RecoveredFileSelection) }
        (
          @local.RestoredWhole(port.capacity),
          if port.authority is Some(_) {
            port.declaration
          } else {
            None
          },
        )
      }
      @sourceviews.QueryRoute(_) => {
        guard sources is Query(inputs, _) &&
          inputs.get(index) is Some(port) &&
          capacities.queries.get(query_index) is Some(capacity) else {
          return Err(RecoveredFileSelection)
        }
        let (requirement, declaration) = match port.input {
          ReadRows(input) =>
            (
              @rows.row_acquisition_requirement(input.acquisition),
              Some(input.declaration),
            )
          registered => {
            guard registered.registered_requirement() is Some(requirement) else {
              return Err(RecoveredFileSelection)
            }
            let matches = match bodies[index] {
              UnopenedSource =>
                registered is BorrowInput(input) &&
                input.original.matches_query_capacity(capacity)
              SavedSourceBody(_) =>
                registered is RestoredQuery(original) &&
                physical_equal(original, capacity)
            }
            guard matches else { return Err(RecoveredFileSelection) }
            (requirement, None)
          }
        }
        query_index += 1
        (@local.RestoredQuery(requirement, capacity), declaration)
      }
    }
    guard bodies[index] is SavedSourceBody(body) else {
      snapshots.push(None)
      receiving.push(
        match receiver {
          @local.RestoredWhole(capacity) =>
            PendingWhole(capacity, transport[index], execution[index])
          @local.RestoredQuery(_, capacity) =>
            PendingQuery(capacity, transport[index], execution[index])
        },
      )
      continue
    }
    let snapshot = match
      read_recovered_model_file_snapshot(
        body.body,
        binding,
        receiver,
        declaration,
        fund,
      ) {
      Ok(value) => value
      Err(issue) => return Err(RecoveredFileCapture(issue))
    }
    snapshots.push(Some(snapshot))
    receiving.push(
      match snapshot {
        WholeModelFileSnapshot(value, capacity, _) => Whole(capacity, value)
        QueryModelFileSnapshot(value, _, capacity, _) =>
          Query(capacity, value.descriptor, value.rows)
      },
    )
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
  let managed = @local.prepare_request_recovered_file_model_managed_run(
    parent,
    input,
    request,
    definition,
    materials,
    prepared.compiled,
    contracts,
    scopes,
    0,
    native_local_request_provider_factory(),
    (index, _, prefix, suffix) => component(index, prefix, suffix),
    { occurrences, sources: receiving, },
    terminal_content=content.map(original => original.ports()),
  ) catch {
    issue => return Err(RecoveredFileModel(RecoveredModelModule(issue)))
  }
  self.sources = Some(sources)
  self.model_recovery = Some({ owner, snapshots, listings, lookup, })
  self.recovered_project_listings = None
  self.model_content = content
  Ok(managed)
}

///|
fn[Input] NativeModelCompletionOwner::read_recorded_model_sources(
  self : Self,
  original : NativeOriginalModelResumeRequest[Input],
  graph : @strategy_view.CheckedDAG,
) -> Result[NativeModelSourceInventory, NativeRecoveredWholeModelFileIssue] {
  let operation = original.operation
  let (principal, connection) = original.subjects
  operation.observe_original_model_status(
    capture => {
      self
      .with_recorded_model_run(capture, principal, connection, original.clock, (
        run,
        queries,
        current,
        _,
      ) => {
        let operations = queries.operation_access()
        let (fund_read, _) = capture.original_model_resume_read_funding()
        guard capture.opening is JournalAcquired(host) &&
          operation.sqlite_original() is Ok(lease) &&
          original.store.matches_original_operation(lease) &&
          run.source_progress is Some(wire) else {
          return Err(CustodyLost)
        }
        @host.read_client_run_source_progress_from_graph(
          wire,
          graph,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
          (bytes, nodes, depth) => fund_read(bytes, nodes, depth) is Ok(_),
        )
        .map_err(native_source_progress_issue)
        .bind(progress => {
          capture
          .read_saved_model_evidence_key(host, operations.reads)
          .bind(key => {
            with_saved_model_read(original.store, operations.publication_read, read => {
              read_native_run_source_bodies(
                read,
                run.definition,
                progress,
                capture.crypto,
                key,
                bytes => {
                  queries.fund_read_metadata(0L, bytes, retain_output=false)
                  is Ok(_)
                },
              ).bind(sources => {
                for entry in sources.received {
                  let bytes = entry.body.length().to_int64()
                  if queries.fund_read_metadata(bytes, bytes) is Err(issue) {
                    return Err(issue)
                  }
                }
                if current() {
                  Ok(sources)
                } else {
                  Err(CustodyLost)
                }
              })
            })
          })
        })
      })
      .map_err(issue => RecoveredFileRead(issue))
    },
    issue => RecoveredFileStore(issue),
  )
}

///|
fn close_recovered_whole_file_captures(
  captures : FixedArray[@local.ClientAccountedSourceCapture?],
) -> Bool {
  for index = captures.length() - 1; index >= 0; index = index - 1 {
    if captures[index] is Some(capture) &&
      !@local.close_accounted_client_source_capture(
        capture,
        quantum=@local.whole_file_current_work(),
      ) {
      return false
    }
  }
  true
}

///|
/// Publish the completed File continuation through the existing Source
/// result contexts and Store transaction. The publication port supplies the
/// observation available for its original Store.
fn[E] NativeLocalJournalCapture::publish_completed_original_model_file(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  run : NativeLocalValuesRunDefinition,
  work : NativeClientRelationFileWork,
  model : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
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
  guard result_payload_bytes > 0L && result_payload_bytes <= 2147483647L else {
    return Err(refuse(Preparation(Limits)))
  }
  guard work.publication_limits(result_payload_bytes.to_int())
    is Some((_, limits)) &&
    work.publication_entry_limits() is Some((_, evidence_entries)) else {
    return Err(refuse(SourceGeometry))
  }
  let normalization = match
    @host.issue_prepared_client_local_normalization(work.prepared) {
    Ok(value) => value
    Err(issue) => return Err(refuse(SourceWork(Normalization(issue))))
  }
  let observation = publisher.original_publication_observation(
    () => publisher.atomic_values_terminal(reference),
    work.start.publication_clock(),
    () => @env.now().to_double(),
    work.returned_source_credentials,
  )
  let terminal = observation.atomic_terminal()
  if !operation.receiver.borrowed_read || operation.receiver.business_pending {
    if work.start
      .journal()
      .validate_prepared_run_binding(
        work.start.request(),
        work.prepared,
        work.compiled,
        work.definition,
      )
      is Err(issue) {
      return Err(refuse(SourceWork(Journal(issue))))
    }
    if operation.enter_business_from_original_read() is Err(issue) {
      return Err(refuse(BusinessEntry(issue)))
    }
    retain(BusinessEntered(true))
  }
  let content = work.model_content
  let content_generations = match
    content.bind(original => original.generation) {
    Some(generation) => [generation]
    None => []
  }
  let observed = work
    .completed_model_observation_sources(model)
    .map_err(issue => NativeClientMockModelIssue::Start(issue))
    .bind(sources => {
      model.finish_model_run_observation(
        models,
        graphs,
        generations=content_generations,
        completed_sources=Some(sources),
      )
    })
  let prepared = observed
    .map_err(refuse_model)
    .bind(_ => {
      work
      .bind_model_publication(model)
      .map_err(issue => {
        match issue {
          Work(cause) => refuse(SourceWork(cause))
          _ => refuse(SourceSave(ResultContexts(issue)))
        }
      })
    })
    .map(_ => {
      work.prepare_original_local_file_publication(
        publisher,
        normalization,
        run,
        generations,
        result_payload_bytes,
        authoring,
        intent,
        occurrence,
        limits,
        retain,
        terminal~,
        model=Some(model),
      )
    })
  let returned = operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  if returned is Ok(_) && observed is Err(cause) {
    self.defer_returned_model_evidence_refusal(
      operation,
      work.start,
      publisher,
      reference,
      run.compiled,
      models,
      cause,
      content.bind(original => original.custody),
      retain,
      work.returned_source_credentials,
    )
  }
  prepared.bind(saved => {
    returned.bind(_ => {
      let result = match saved {
        Ok(pending) =>
          self.finish_original_local_publication(
            publisher,
            reference,
            run.compiled,
            pending,
            observation,
            evidence_entries,
            retain,
            model=Some(model),
            terminal_content=content.bind(original => original.custody),
          )
        Err(issue) if issue.cancelled_save() =>
          self.finish_original_pure_cancelled(
            publisher,
            reference,
            run.compiled,
            model=Some(model),
            terminal_content=content.bind(original => original.custody),
            retain~,
            returned_source_credentials=work.returned_source_credentials,
          )
        Err(issue) => {
          if original_publication_capacity_failure(issue) is Some(failure) {
            // Final Content cleanup retires the Store route needed by the
            // stop Write. Return only the unpublished generation while its
            // original Read is current, and fence any unconfirmed return.
            if !return_unpublished_model_content(
                operation,
                content.bind(original => original.custody),
                retain,
              ) {
              return Err(refuse(issue))
            }
            self.defer_returned_model_result_failure(
              operation,
              work.start,
              publisher,
              reference,
              run.compiled,
              models,
              failure,
              Some(retain),
              returned_source_credentials=work.returned_source_credentials,
            )
            |> ignore
          }
          Err(issue)
        }
      }
      result.map_err(refuse)
    })
  })
}

///|
/// The selected File entry and the original publication owner share one
/// binding for generation, observation, and the returned terminal write.
struct NativeOriginalWholeModelFileEntry {
  entry : NativeClientRelationFileWorkEntry
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
  retain_stage : (NativeLocalValuesPublicationStage) -> Unit
}

///|
pub fn NativeClientRelationFileWorkEntry::with_original_model_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  retain_stage : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[NativeOriginalWholeModelFileEntry, NativeClientSourceWorkIssue] {
  guard self.access is Some(access) &&
    self.payload is Some((_, _, definition)) &&
    publisher.operation is Some(operation) &&
    physical_equal(operation, access.base.operation) &&
    @host.client_request_identity_relation(
      publisher.request,
      access.base.request,
    )
    is @host.SameRequest &&
    @publication.publication_contract_identity(publisher.definition) ==
    @publication.publication_contract_identity(definition) else {
    return Err(FileWorkSourceBinding)
  }
  Ok({ entry: self, publisher, reference, retain_stage, })
}

///|
/// Run the selected File Work with the original Model driver, keeping every
/// acquired handle on the same File owner for close or publication.
pub async fn NativeLocalFileRun::drive_original_whole_model(
  self : Self,
  host : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  original : NativeOriginalWholeModelFileEntry,
  generations : Array[String],
  attempt : String,
  clock : () -> String,
  driver : @local.LocalScheduledModelDriver,
  reads : NativeLocalModelReadOwnership,
  works : Array[NativeClientMockModelWork],
  retention : @publication.PublicationContract,
  retain_issue : (NativeClientMockModelIssue) -> Unit,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeClientSourceWorkIssue] noraise {
  let { entry, publisher, reference, retain_stage, } = original
  guard self.matches_unused_entry(entry) else {
    return Err(FileWorkSourceBinding)
  }
  let resumed = self.model_recovery.map(original => {
    (original, publisher.namespace_id)
  })
  let results = native_whole_model_results(
    operation,
    reads,
    works,
    retention,
    None,
    (_, issue) => retain_issue(issue),
  )
  let driver = match self.model_content {
    None => driver
    Some(content) =>
      content.with_model_driver(driver, () => {
        content.finish_file_model_generation(
          reads, works, publisher, retain_stage,
        )
      })
  }
  let opened = host.open_original_managed_relation_files_source_work(
    operation,
    entry,
    attempt,
    16,
    100000,
    clock,
    scheduled_content=None,
    decision_store=store,
    keyed_publisher=Some(publisher),
    project_file_site=self.project_site,
    scheduled_model=Some(driver),
    model_reads=Some(reads),
    model_results=Some(results),
    resumed~,
    yield_turn~,
  )
  self.retain_work(opened)
  if self.model_content is Some(content) && content.model_issue is Some(issue) {
    return Err(issue)
  }
  match opened {
    Ok(work) => Ok(CompletedOriginalWholeModelFiles(work, generations))
    Err(failure) => {
      let settled_terminal = if reads.file_children_closed() is Some(false) &&
        failure.model_start is Some(start) {
        operation.select_settled_file_model_terminal(
          works, start, publisher, reference,
        )
      } else {
        None
      }
      if failure.failed_acquisition is Some(stopped) {
        // Preserve the original settlement before either Work returns. A
        // generic driver failure must not replace its authenticated reason.
        let terminal = match (stopped.exit, settled_terminal) {
          (
            ReturnedSourceFailure(
              ConfirmedWorkFailure,
              None,
              Some(UnpublishedValues(_) | UnclassifiedValuesFailure),
            ),
            Some(model),
          ) => Some(ObserveModelStop(model))
          _ =>
            capture_returned_work_model_scopes(
              stopped.start,
              works,
              operation.receiver.capture,
              publisher.definition,
            ).map(scopes => ObserveSourceStop(Some(scopes)))
        }
        if terminal is Some(terminal) {
          self.retain_source_failure(
            operation,
            failure,
            publisher,
            reference,
            reads.compiled,
            clock,
            retain_stage,
            // The failed Work's cleanup returns these exact Reads before
            // retiring its managed Run, including after checkpoint resume.
            model_reads=Some(reads),
            terminal~,
          )
          return match terminal {
            ObserveModelStop(_) => Ok(DeferredOriginalModelRefusal)
            ObserveSourceStop(_) if stopped.exit is ObserveSourceCancellation =>
              Err(failure.issue())
            ObserveSourceStop(_) =>
              Ok(DeferredOriginalFileSourceRefusal(failure.issue()))
          }
        }
      }
      if failure.issue() is LocalExecution(Fenced) &&
        failure.model_start is Some(start) {
        let retain_capacity = Some(retain_stage)
        if operation.defer_model_raw_capacity_refusal(
            publisher,
            reference,
            reads.compiled,
            start,
            works,
            clock,
            retain_capacity~,
          ) ||
          (
            selected_model_settlement_refusal(works, operation, publisher)
            is Some(refusal) &&
            operation.defer_model_settlement_refusal(
              publisher,
              reference,
              reads.compiled,
              start,
              refusal,
              clock,
              retain_capacity~,
            )
          ) {
          return Ok(DeferredOriginalModelRefusal)
        }
      }
      match failure.issue() {
        LocalExecution(ModelApprovalPending(wire)) =>
          Ok(WaitingOriginalModel(wire))
        issue => {
          let refusal = match issue {
            LocalExecution(
              ModelActivationRefused
              | ModelDispatchRefused(_) as refused,
            ) => Some(original_values_terminal_failure(Execution(refused)))
            _ => None
          }
          if refusal is Some(reason) &&
            failure.model_start is Some(start) &&
            operation.receiver.capture.defer_returned_model_result_failure(
              operation,
              start,
              publisher,
              reference,
              reads.compiled,
              works,
              reason,
              Some(retain_stage),
              returned_source_credentials=[],
            ) {
            return Ok(DeferredOriginalModelRefusal)
          }
          if failure.model_start
            is Some(
              ResumedModelValuesStart({ owner: CheckpointOwner(claim), .. }) as start,
            ) {
            let (_, pending) = unsettled_model_owner(works, work => {
              work.has_unsettled_entered_call()
            })
            if pending is Some(work) &&
              work.claimed_model_resume() is Some(original) &&
              physical_equal(claim, original) &&
              operation.defer_unknown_http_stop(
                work, start, publisher, reference,
              ) {
              // Retain the original waiting-producer proof until the same
              // File and Model children have returned.
              return Ok(DeferredOriginalModelRefusal)
            }
          }
          if failure.model_start is Some(FirstValuesStart(start)) &&
            works is [work] {
            work.file_stop_notice = Some({
              operation,
              start,
              publisher,
              reference,
            })
          }
          // A stopped Model can leave an unknown outcome while its original
          // File Work still owns cleanup. The saved state cannot claim stop.
          if native_model_file_stop_proof(
              reads.file_children_closed(),
              at_file_exit=true,
            )
            is Some(physical_stop_confirmed) {
            // Only a single remaining Model can own the unknown attempt.
            // Keep the Entry until the File owner has returned every child.
            if failure.model_start is Some(FirstValuesStart(start)) &&
              joined_unfinished_file_model(
                reads.graphs().length(),
                works.iter().map(work => work.managed_task_output is Some(_)),
              )
              is Some(index) &&
              operation.defer_unknown_http_stop(
                works[index],
                FirstValuesStart(start),
                publisher,
                reference,
              ) {
              return Ok(DeferredOriginalModelRefusal)
            }
            if settled_terminal is Some(terminal) &&
              operation.defer_file_model_terminal(terminal) {
              return Ok(DeferredOriginalModelRefusal)
            }
            for work in works {
              work.retain_scheduled_http_terminal(
                operation,
                publisher,
                reference,
                publisher.authority.connection,
                cause => {
                  retain_issue(cause)
                  @local.Fenced
                },
                cause => {
                  retain_issue(
                    Start(OriginalOperation(OriginalOperation(None, cause))),
                  )
                  @local.Fenced
                },
                physical_stop_confirmed,
              )
            }
          }
          Err(issue)
        }
      }
    }
  }
}

///|
/// Missing or incomplete siblings cannot prove a single stopped attempt.
fn joined_unfinished_file_model(
  count : Int32,
  completions : Iter[Bool],
) -> Int32? {
  guard count > 1 else { return None }
  let mut pending = None
  let mut index = 0
  for completed in completions {
    guard index < count else { return None }
    if !completed {
      guard pending is None else { return None }
      pending = Some(index)
    }
    index += 1
  }
  if index == count {
    pending
  } else {
    None
  }
}

///|
/// Restoration supplies descriptions only, never a new acquisition port.
fn NativeLocalFileRun::recovered_request_sites(
  self : Self,
  installed : NativeLocalSiteInventory?,
) -> NativeLocalSiteInventory? {
  join_native_local_site_sources(
    self.project_source_selection.map(http => described_sites(http.originals)),
    installed,
  )
}
