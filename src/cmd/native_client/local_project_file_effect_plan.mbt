///|
// The original checked direct occurrence must be the listing of the same
// declaration that supplies the keyed contents. Do not select by input order.
fn local_project_file_effect_listing(
  candidate : @checked.EffectProgramStaticCandidate,
  stage : Int,
) -> @sourceviews.ResolvedInput? {
  let checked = @checked.effect_program_static_checked_computation(candidate)
  let count = @checked.source_execution_count(checked)
  guard count <= 1000000 else { return None }
  let mut selected = None
  for index in 0..<count {
    let check = @checked.source_execution_at(checked, index).unwrap()
    let subject = @checked.source_execution_subject(check)
    if @checked.source_execution_kind(check) is @checked.CarrierResponse &&
      subject.request is @sourceviews.Direct(_, _) {
      if selected is Some(_) || subject.stage != stage {
        return None
      }
      selected = Some(subject.source)
    }
  }
  selected
}

///|
fn LocalProjectFileInputs::select_keyed_effect_declaration(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  keyed : @run_host.ClientKeyedAcquisition,
) -> (LocalProjectFileInput, @row_host.RowDeclaration)? {
  guard @run_host.client_keyed_acquisition_matches_effect_program(
      keyed, prepared,
    ) &&
    @run_host.client_keyed_acquisition_coordinates(keyed) is Some((stage, _, _)) &&
    @run_host.client_keyed_acquisition_source_evidence_facts(keyed)
    is Some(contents) &&
    local_project_file_effect_listing(
      @run_host.prepared_client_effect_computation_candidate(prepared),
      stage,
    )
    is Some(listing) else {
    return None
  }
  let selected = @sourceviews.declaration(listing)
  guard selected.resource == "files" else { return None }
  for file in self.files {
    if file.name == selected.connector {
      guard !file.content_version &&
        self.environment_declaration(file) is Some(declaration) &&
        declaration.views.any(view => {
          view.resource == "files" &&
          view.view_cid == @sourceviews.selected_cid(listing)
        }) &&
        @row_host.row_declaration_view(declaration, contents.source_ref)
        is Some(view) &&
        view.resource == "contents" &&
        contents.source_contract_cid == view.view_cid &&
        contents.source_view_contract_cid == view.view_cid &&
        contents.carrier_schema_contract_cid == view.carrier_schema_cid &&
        contents.source_data_policy_cid == view.data_policy_cid &&
        contents.data_classification == view.classification else {
        return None
      }
      return Some((file, declaration))
    }
  }
  None
}

///|
fn LocalProjectFileInputs::matches_keyed_effect_stores(
  self : Self,
  publication : LocalProjectFilePublication,
  prepared : @run_host.PreparedClientEffectComputation,
) -> Bool {
  let headers = @checked.effect_program_static_headers(
    @run_host.prepared_client_effect_computation_candidate(prepared),
  )
  let count = @syntax.effect_header_count(headers)
  guard count > 0 && count <= 1024 else { return false }
  for index in 0..<count {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    guard @syntax.effect_header_published_store_target(header)
      is Some((target, mapping)) else {
      return false
    }
    let stage = @syntax.effect_header_stage(header)
    let id = @syntax.effect_header_id(header)
    guard @run_host.client_effect_member_descriptor(prepared, stage, id, 2049)
      is Ok((_, _, "command", "file_collection", _, command, _, _, _)) &&
      publication.stores.any(store => {
        self.owns_file(store.file) &&
        store.target.target_ref == target &&
        store.target.command_cid == command &&
        @run_host.client_effect_store_selection_matches_installation(
          prepared,
          stage,
          id,
          target,
          mapping,
          store.target.mapping_cid,
          store._retained_owner,
        )
      }) else {
      return false
    }
  }
  true
}

///|
// Borrowed originals under the command's already funded managed Request.
// The listing, Run and material remain owned by its existing cleanup fields.
// The captured rows are returned only after the original listing transport stops.
type LocalProjectFileKeyedListing = (
  LocalProjectFileInput,
  LocalProjectFileSourceProjection,
  @row_file.NativeDirectoryListingSource,
  @local_values.ClientInstalledManagedRun,
  @local_values.ClientRequestEffectKeyedRun,
  @run_host.ClientEffectIssuedKeyedMaterials,
  @run_host.ClientEffectKeyedPlanGraph,
  @run_host.ClientKeyedAcquisition,
  @local_values.ClientInstalledEffectManagedPlan,
  Array[@execution.ExecutionCapacity],
  @row_host.RowSourceCapture,
  @local_host.NativeClientWorkFirstStart,
  String,
)

///|
fn LocalCommandBusinessPreparation::prepare_project_file_keyed_listing(
  self : Self,
  files : LocalProjectFileInputs,
  reference : @local_host.NativeClientSubmissionReference,
  request : @run_host.ClientRequestIdentity,
  configuration_cid : String,
  installation : LocalRunInstallation,
  now : String,
  retention : @decode.ObjectView,
  policy : @local_host.NativeLocalRunPolicyBinding,
  epoch_now : () -> Double,
) -> LocalProjectFileKeyedListing raise ClientStop {
  guard local_project_file_environment_owner_current(self.original, files) &&
    files.publication is Some(publication) &&
    files.holds_journal(self.capture) &&
    physical_equal(publication.environment, self.environment) &&
    self.original.runtime is Some(runtime) &&
    physical_equal(runtime, publication.runtime) &&
    publication.principal == self.principal &&
    self.original.business is Some(business) &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_run is None &&
    business.project_file_read is None &&
    business.request_intent is Some(intent) &&
    physical_equal(intent, self.intent) &&
    business.request_body is Some(body) &&
    body is @local_host.Effect(borrow) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is EffectComputation(prepared) &&
    @initial_resources.preparation_body_borrow_value(borrow) is Some(original) &&
    physical_equal(original, prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let protocol = match publication.runtime.query_contract_assets() {
    Err(issue) => {
      self.original.retain_primary(CommandRuntime(issue))
      stop("PackagedLocalRuntimeChanged")
    }
    Ok(Some(value)) => value
    Ok(None) => stop("LocalOriginalSourceUnavailable")
  }
  let until = run_text(retention, "available_until")
  let begin_read = () => {
    guard @run_host.prepared_client_effect_infer_count(prepared) == Some(0) &&
      files.matches_keyed_effect_stores(publication, prepared) else {
      stop("LocalEffectSourceExecutionProfileNotSupported")
    }
    let keyed = match
      @run_host.select_client_effect_single_keyed_acquisition(prepared) {
      Ok(Some(value)) => value
      _ => stop("LocalOriginalSourceUnavailable")
    }
    let (file, declaration) = files
      .select_keyed_effect_declaration(prepared, keyed)
      .unwrap_or_else(() => stop("LocalOriginalSourceUnavailable"))
    let keyed_plan = match
      @local_values.prepare_request_effect_keyed_plan(
        parent,
        input,
        keyed,
        self.installed_contracts,
        [declaration],
      ) {
      Ok(value) => value
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModelGraph(issue))
        stop("LocalOriginalSourcePlanUnavailable")
      }
    }
    let compilation = match
      @local_values.prepare_request_effect_keyed_compilation(
        parent,
        input,
        keyed_plan,
        native_request_manifests,
        {
          max_facts: 1000,
          max_witnesses: 1000,
          max_wire_bytes: 65536,
          max_nodes: 8192,
          max_depth: 64,
        },
      ) {
      Ok(value) => value
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModelGraph(issue))
        stop("LocalEffectCompilationNotReady")
      }
    }
    let run = match
      @local_values.prepare_request_effect_keyed_run(
        parent,
        input,
        request,
        configuration_cid,
        installation.namespace_id,
        now,
        until,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModelGraph(issue))
        stop("LocalEffectRunDefinitionNotReady")
      }
    }
    let (plan, capture_basis) = match
      self.project_file_effect_managed_plan(
        prepared, request, declaration, protocol, installation,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalOriginalEffectPlanUnavailable")
      }
    }
    match @local_host.return_native_client_submitted_request_body(body) {
      Ok(_) => ()
      Err(issue) => {
        self.original.retain_primary(
          CommandRequestPreparation(@local_values.Capacity(issue)),
        )
        stop("LocalOriginalEffectPlanUnavailable")
      }
    }
    business.request_body = None
    match
      @local_values.prepare_request_effect_keyed_original(
        parent,
        input,
        plan,
        compilation,
        run.compiled,
        run.definition,
        keyed_plan,
        keyed,
      ) {
      Ok(_) => ()
      Err(issue) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalOriginalEffectPlanUnavailable")
      }
    }
    match
      @local_values.prepare_request_effect_keyed_materials(
        parent,
        input,
        run,
        intent_cid=@local_host.native_client_submitted_preparation_intent_cid(
          self.preparation,
        ),
        submission_reference=@local_host.native_client_submission_reference_wire(
          reference,
        ),
      ) {
      Ok(_) => ()
      Err(issue) => {
        self.original.retain_primary(CommandBusinessModelGraph(issue))
        stop("LocalEffectOriginalMaterialsUnavailable")
      }
    }
    let completed = @local_values.complete_request_effect_preparation(
      parent, input, plan,
    ).map_err(issue => CommandRequestPreparation(issue))
    if completed is Err(issue) {
      self.original.retain_primary(issue)
    }
    command_preparation_result(
      completed,
      stage=Some("file-store-plan-complete"),
    )
    let managed = match
      @local_values.begin_request_effect_managed_run(parent, request) {
      Ok(value) => value
      Err(issue) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalOriginalEffectPlanUnavailable")
      }
    }
    // The original census/packet are retained by the adopted Plan. Record
    // its cleanup owner before returning from this Request execution.
    business.request_run = Some(managed)
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
    let (run, issued) = match
      @local_values.installed_effect_keyed_run_materials(
        managed, prepared, request,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalEffectOriginalMaterialsUnavailable")
      }
    }
    // Keep the exact File and acquisition selected by the checked listing.
    match
      @local_values.begin_installed_effect_managed_source_read(
        managed, declaration, 0,
      ) {
      Ok((read, _, acquisition, _)) => {
        business.project_file_read = Some(read)
        (
          file, read, acquisition, managed, run, issued, keyed_plan, keyed, plan,
          capture_basis,
        )
      }
      Err(issue) => {
        self.original.retain_primary(
          CommandBusinessEffectProposals(Managed(issue)),
        )
        stop("LocalOriginalSourceReadUnavailable")
      }
    }
  }
  let (
    file,
    read,
    acquisition,
    managed,
    run,
    issued,
    keyed_plan,
    keyed,
    plan,
    capture_basis,
  ) = self.original.with_business_request(self.capture, begin_read)
  let authority = command_preparation_result(
    self.capture
    .authority_scope_cid_in_original_read(self.principal, file.name)
    .map_err(issue => CommandAdoption(issue)),
    stage=Some("project-file-source-authority"),
  )
  self.original.with_business_request(self.capture, () => {
    self.original.bind_project_file_listing(
      files, file, read, acquisition, authority,
    )
  })
  guard business.project_file_projection is Some(projection) &&
    projection.listing.val is Some(listing) else {
    stop("LocalOriginalSourceReadUnavailable")
  }
  let current = () => {
    local_project_file_environment_owner_current(self.original, files) &&
    !business.active &&
    !business.request_retiring &&
    business.request_run is Some(original) &&
    physical_equal(original, managed) &&
    business.project_file_projection is Some(selected) &&
    physical_equal(selected, projection) &&
    @run_host.client_effect_run_start_current(
      run.allowed,
      run.definition,
      local_utc_now(),
    )
  }
  if !current() {
    stop("LocalEffectOriginalAcceptanceUnavailable")
  }
  match
    self.capture.accept_issued_effect_policy_run_in_original_read(
      policy,
      reference,
      self.preparation,
      request,
      run.allowed,
      run.definition,
      @local_host.KeyedEffectMaterial(issued),
      installation.retention,
      now,
      epoch_now(),
    ) {
    Err(issue) => {
      self.original.retain_primary(CommandAdoption(issue))
      stop("LocalEffectOriginalAcceptanceUnavailable")
    }
    Ok(Err(issue)) => {
      self.original.retain_primary(CommandBusinessEffectAcceptance(issue))
      stop("LocalEffectOriginalAcceptanceUnavailable")
    }
    Ok(Ok(_)) => ()
  }
  self.prepare_effect_store(installation, request)
  let started = Ref(None)
  match
    self.capture.claim_effect_start_in_original_read(
      request,
      self.principal,
      self.connection,
      current,
      token => started.val = Some(token),
    ) {
    Err(issue) => {
      self.original.retain_primary(CommandAdoption(issue))
      stop("LocalOriginalEffectStartUnavailable")
    }
    Ok(Err(issue)) => {
      self.original.retain_primary(CommandBusinessEffectStart(issue))
      stop("LocalOriginalEffectStartUnavailable")
    }
    Ok(Ok(_)) => ()
  }
  guard started.val is Some(first) else {
    stop("LocalOriginalEffectStartUnavailable")
  }
  let authorize = (resource : String) => {
    match
      self.capture.require_effect_source_in_original_read(
        first,
        request,
        self.principal,
        self.connection,
        file.name,
        resource,
        current,
      ) {
      Ok(Ok(_)) => ()
      Err(issue) => {
        self.original.retain_primary(CommandAdoption(issue))
        stop("LocalSourceAuthorizationUnavailable")
      }
      Ok(Err(issue)) => {
        self.original.retain_primary(CommandBusinessEffectStart(issue))
        stop("LocalSourceAuthorizationUnavailable")
      }
    }
  }
  // A UTC sample uses a 25-byte buffer, a 24-byte copy and a fixed-width
  // String. The existing listing owner retains both actual capture timestamps.
  let source_started = self.original.with_business_request(self.capture, () => {
    guard business.project_file_construction is Some(construction) &&
      @execution.preparation_representation_cost({
        record_headers: 2L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 48L,
        owned_wire_bytes: 0L,
      })
      is Some(retained) &&
      @execution.preparation_representation_cost({
        record_headers: 6L,
        reference_slots: 4L,
        scalar_words: 8L,
        owned_utf16_units: 48L,
        owned_wire_bytes: 49L,
      })
      is Some(peak) else {
      stop("LocalOriginalFileContentCapacityUnavailable")
    }
    if !construction.fund(retained, peak) {
      if construction.refusal is Some(issue) {
        self.original.retain_primary(CommandSavedFileResource(issue))
      }
      stop("LocalOriginalSourceCapacityUnavailable")
    }
    local_utc_now()
  })
  let started_at = local_status_watch_now_ffi()
  while !source_started.is_empty() && started_at >= 0L {
    authorize("files")
    let at = local_status_watch_now_ffi()
    if at < started_at ||
      at - started_at >
      local_project_file_declaration_limits.max_duration_ms.to_int64() {
      break
    }
    let captured = self.original.with_business_request(self.capture, () => {
      match listing.advance_capture(64, at - started_at) {
        Ok(value) => value
        Err(issue) => {
          if business.project_file_construction is Some(original) &&
            original.refusal is Some(resource) {
            self.original.retain_primary(CommandSavedFileResource(resource))
          } else {
            self.original.retain_primary(CommandBusinessSource(issue))
          }
          stop("LocalOriginalSourceAdvanceUnavailable")
        }
      }
    })
    if captured is Some(value) {
      authorize("files")
      let observed_at = local_utc_now()
      let (record_nodes, record_depth) = self.original.with_business_request(
        self.capture,
        () => {
          self.prepare_project_file_keyed_lookup(
            prepared, request, run, keyed_plan, keyed, managed, projection, acquisition,
            value, installation, retention, observed_at,
          )
        },
      )
      authorize("files")
      authorize("contents")
      guard projection.lookup is Some(lookup) else {
        stop("LocalOriginalFileContentLookupUnavailable")
      }
      self.capture_project_file_content(
        managed, prepared, run, keyed, lookup, projection, listing, first, installation,
        record_nodes, record_depth, current, authorize,
      )
      authorize("files")
      authorize("contents")
      self.execute_project_file_keyed_effect(
        managed, run, issued, plan, capture_basis, policy, lookup, projection, value,
        installation, source_started, record_nodes, record_depth, current,
      )
      authorize("contents")
      self.persist_project_file_effect_review(
        projection, first, installation, current,
      )
      return (
        file, projection, listing, managed, run, issued, keyed_plan, keyed, plan,
        capture_basis, value, first, source_started,
      )
    }
  }
  stop("LocalOriginalSourceWorkLimit")
}

///|
// The listing transport has returned the exact captured Read. Bind its own
// left and Source Evidence before any Content request can be admitted.
fn LocalCommandBusinessPreparation::prepare_project_file_keyed_lookup(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  request : @run_host.ClientRequestIdentity,
  run : @local_values.ClientRequestEffectKeyedRun,
  keyed_plan : @run_host.ClientEffectKeyedPlanGraph,
  keyed : @run_host.ClientKeyedAcquisition,
  managed : @local_values.ClientInstalledManagedRun,
  projection : LocalProjectFileSourceProjection,
  acquisition : @row_host.RowAcquisition,
  capture : @row_host.RowSourceCapture,
  installation : LocalRunInstallation,
  retention : @decode.ObjectView,
  observed_at : String,
) -> (Int, Int) raise ClientStop {
  guard projection.lookup is None &&
    self.original.business is Some(business) &&
    business.project_file_construction is Some(construction) &&
    business.project_file_projection is Some(selected) &&
    physical_equal(selected, projection) &&
    business.request_run is Some(original) &&
    physical_equal(original, managed) else {
    stop("LocalOriginalFileContentLookupUnavailable")
  }
  let work = command_preparation_result(
    @local_values.installed_effect_keyed_input_work_limit(
      managed, prepared, request,
    ).map_err(issue => CommandBusinessEffectProposals(Managed(issue))),
    stage=Some("project-file-content-work"),
  )
  let limits = @run_host.client_standard_effect_computation_limits().effects
  let file_limits = local_project_file_declaration_limits
  // The one capture vector and fixed source/left codec frames coexist here.
  // The lookup and the Row both reserve their own backing before issuance.
  let controls = @execution.preparation_representation_cost({
    record_headers: 10L,
    reference_slots: 24L,
    scalar_words: 70L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  if !construction.fund(0L, controls) {
    if construction.refusal is Some(issue) {
      self.original.retain_primary(CommandSavedFileResource(issue))
    }
    stop("LocalOriginalFileContentLookupUnavailable")
  }
  let lookup = command_preparation_result(
    @local_values.start_installed_effect_keyed_capture_input(
      managed,
      prepared,
      request,
      run.compiled,
      run.definition,
      keyed_plan,
      keyed,
      [capture],
      limits.max_admission_nodes,
      limits.max_admission_text_bytes,
      file_limits.max_page_bytes,
      work,
      retain_native_file_metadata=true,
    ).map_err(issue => CommandBusinessEffectProposals(Managed(issue))),
    stage=Some("project-file-content-lookup"),
  )
  projection.lookup = Some(lookup)
  let record_bytes = installation
    .record_wire_bytes()
    .unwrap_or_else(() => stop("LocalOriginalStoreRecordCodecUnavailable"))
  let source_retention = command_preparation_result(
    @run_host.prepare_client_keyed_declared_file_retention(
      lookup,
      request,
      run_text(retention, "retention_contract_cid"),
      run_text(retention, "available_until"),
      run_text(retention, "delete_by"),
      run_text(retention, "extension_ceiling_at"),
      run_text(retention, "metadata_delete_by"),
      run_text(retention, "metadata_retention_policy_cid"),
      run_text(retention, "clock_contract_cid"),
      record_bytes,
    ).map_err(issue => CommandBusinessSource(@row_file.Lookup(issue))),
    stage=Some("project-file-content-retention"),
  )
  let original_bounds = @local_values.installed_source_row_input_policy(
    file_limits.max_pages,
    file_limits.max_files,
    file_limits.max_page_bytes,
    400000,
    32,
    file_limits.max_files,
  ).unwrap_or_else(() => stop("LocalOriginalSourceCapacityUnavailable"))
  let bounds : @row_host.RowInputLimits = {
    ..original_bounds,
    retention: {
      ..original_bounds.retention,
      max_text_bytes: file_limits.max_listing_bytes,
    },
    wire: { ..original_bounds.wire, max_bytes: file_limits.max_listing_bytes, },
  }
  let wire = bounds.wire
  let work = Int::min(work, bounds.retention.max_work)
  let left_limits : @run_host.PublicationOutputExportLimits = {
    max_result_fields: wire.max_columns,
    max_result_mapping_work: work,
    max_result_order_work: wire.max_order_work,
    max_result_workspace_entries: work,
    max_rows: bounds.max_rows,
    values: bounds.retention,
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: wire.max_columns,
      max_bytes: wire.max_bytes,
      max_nodes: wire.max_nodes,
      max_depth: wire.max_depth,
    },
    max_batch_bytes: file_limits.max_page_bytes,
  }
  command_preparation_result(
    @run_host.prepare_client_keyed_captured_left_identity(
      lookup, left_limits, work,
    ).map_err(issue => CommandBusinessSource(@row_file.Lookup(issue))),
    stage=Some("project-file-left-identity"),
  )
  |> ignore
  command_preparation_result(
    @run_host.prepare_client_keyed_query_source_capture(
      lookup,
      0,
      acquisition,
      capture,
      bounds,
      work,
      request,
      source_retention,
      observed_at,
      record_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
    ).map_err(issue => CommandBusinessSource(@row_file.Lookup(issue))),
    stage=Some("project-file-listing-evidence"),
  )
  |> ignore
  // The earlier capture argument vector has returned. Its one-slot backing
  // also covers this temporary declaration vector; the plan owns its rows.
  command_preparation_result(
    @run_host.prepare_client_keyed_declared_file_capture_plan(
      lookup,
      request,
      source_retention,
      [projection.declaration],
      local_utc_now(),
      local_status_watch_now_ffi(),
      record_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
      issuer=self.host.adoption_cid(),
    ).map_err(issue => CommandBusinessSource(@row_file.Lookup(issue))),
    stage=Some("project-file-content-plan"),
  )
  (limits.max_admission_nodes, limits.max_admission_depth)
}

///|
// This is the original post-Request Journal Read. The existing review owner
// retains every partially acquired Store child before issuing its next step.
fn LocalCommandBusinessPreparation::persist_project_file_effect_review(
  self : Self,
  projection : LocalProjectFileSourceProjection,
  first : @local_host.NativeClientWorkFirstStart,
  installation : LocalRunInstallation,
  current : () -> Bool,
) -> Unit raise ClientStop {
  guard current() &&
    self.original.business is Some(business) &&
    business.store is Some(store) &&
    business.project_file_projection is Some(selected) &&
    physical_equal(selected, projection) &&
    projection.lookup_content is Some(content) &&
    physical_equal(content.first, first) &&
    content.review is None &&
    content.publication is Some(publication) &&
    content.preview is Some(preview) &&
    preview._retained_captured_run is Some(captured) &&
    content._retained_public_results is Some(results) &&
    results.review_arguments is Some(review) &&
    results._retained_receipt is Some(receipt) &&
    installation.record_wire_bytes() is Some(max_bytes) else {
    stop("LocalOriginalFileStoreReviewUnavailable")
  }
  let limits = @run_host.client_standard_effect_computation_limits().effects
  let (captured_bytes, _, _) = @publication.prepared_captured_effect_run_limits(
    captured,
  )
  let selected_projection = if captured_bytes > max_bytes ||
    preview._retained_wire.length() > 65536 {
    Some(captured)
  } else {
    None
  }
  match
    self.capture.save_original_effect_review_in_original_read(
      first,
      installation.namespace_id,
      self.principal,
      local_utc_now,
      current,
      saved => content.review = Some(saved),
      store,
      publication.materials,
      publication.invocation,
      review.definitions,
      review.artifacts,
      review.derivations,
      review.orderings,
      review.retentions,
      review.schemas,
      review.codecs,
      results._retained_manifest,
      receipt,
      @publication.prepared_captured_effect_run_contract(captured),
      @strategy.captured_effect_preview_ledger_identity(preview.inputs),
      preview._retained_wire,
      @publication.run_evidence_value_identity(preview._retained_authoring),
      installation.store_authority_cid,
      self.connection,
      max_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
      prepared_capture=selected_projection,
    ) {
    Ok(_) => ()
    Err(issue) => {
      self.original.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalEffectReviewPersistenceUnavailable")
    }
  }
}
