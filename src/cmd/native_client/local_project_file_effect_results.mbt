///|
// Bind each actual keyed Unit Result to its original observed invocation.
// The same file-capture operation funds the export before any row copy.
fn LocalCommandBusinessPreparation::prepare_project_file_keyed_results(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  prepared : @run_host.PreparedClientEffectComputation,
  run : @local_values.ClientRequestEffectKeyedRun,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  captured : @strategy.CapturedEffectRunDAG,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  execution : @local_values.LocalValuesExecution,
  content : LocalProjectFileLookupContent,
  publication : LocalProjectFileKeyedPublication,
  lookup : @run_host.ClientKeyedLookupInput,
  capture_basis : Array[@execution.ExecutionCapacity],
  retention_bodies : Array[@publication.CapturedEffectDependencyBody],
  installation : LocalRunInstallation,
  current : () -> Bool,
) -> Unit raise ClientStop {
  guard current() &&
    installation.result_payload_bytes > 0L &&
    installation.result_payload_bytes <= 2147483647L &&
    content.effect_inputs is Some(inputs) &&
    content.result_capture is None &&
    content.result_exports.is_empty() &&
    @local_values.installed_effect_managed_publication_limits(
      managed,
      prepared,
      run.request,
      plan,
      installation.result_payload_bytes.to_int(),
    )
    is Some(limits) &&
    @builtin.configured_local_module(@builtin.configured_host_modules(host))
    is Some(installed) &&
    @local_driver.local_publication_bridge_limits(
      installed,
      @strategy.captured_effect_run_dag(captured),
    )
    is Some(bridge) else {
    stop("LocalOriginalFileEffectResultUnavailable")
  }
  let original = self.original
  let record_limit = installation
    .record_wire_bytes()
    .unwrap_or_else(() => stop("LocalOriginalFileStoreRequestUnavailable"))
  guard @strategy.captured_effect_input_at(inputs, 0) is Some(first) else {
    stop("LocalOriginalFileEffectResultUnavailable")
  }
  let stage = @strategy.captured_effect_input_stage(first)
  let operation = @local_values.retain_installed_effect_operation_construction(
      managed,
      prepared,
      run.request,
      plan,
      0,
      false,
      0,
      0,
      "files.write.capture",
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal(original)
  content.result_capture = Some(operation)
  @local_values.fund_installed_effect_capture_recipe_input(
    operation, capture_basis,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal(original)
  let construction : LocalNativeMockEffectImportConstruction = {
    operation,
    recipe: capture_basis,
    retained: 0L,
    workspace: 0L,
    source_snapshot: None,
    source_copy: None,
  }
  self.prepare_project_file_proposals(
    inputs, content, stage, construction, limits, current,
  )
  let count = @strategy.captured_effect_local_result_count(inputs)
  guard @execution.preparation_array_representation(1L, count.to_int64(), true)
    is Some(array) &&
    @execution.preparation_representation_cost({
      ..array,
      record_headers: array.record_headers + 2L * count.to_int64(),
      reference_slots: array.reference_slots + 12L * count.to_int64(),
      scalar_words: array.scalar_words + count.to_int64(),
    })
    is Some(entries) &&
    construction.prepare_body(
      original,
      @execution.execution_capacity(entries, entries),
    ) else {
    stop("LocalOriginalFileEffectResultUnavailable")
  }
  for index in 0..<count {
    let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
    if @strategy.captured_effect_local_result_stage(result) != stage {
      continue
    }
    if !current() {
      stop("LocalOriginalFileEffectResultUnavailable")
    }
    let entry : LocalProjectFileResultExport = {
      original: native_mock_effect_unit_result(index),
      public_result: None,
    }
    content.result_exports.push(entry)
    self.prepare_project_file_keyed_result(
      managed,
      prepared,
      run,
      plan,
      captured,
      execution,
      inputs,
      publication,
      construction,
      limits,
      bridge,
      entry,
      result,
      content.proposals,
      record_limit,
      current,
    )
  }
  guard !content.result_exports.is_empty() &&
    content.proposals.all(proposal => proposal.recovery is Some(_)) &&
    current() else {
    stop("LocalOriginalFileEffectResultUnavailable")
  }
  self.prepare_project_file_public_results(
    run, captured, publication, content, lookup, construction, record_limit, current,
  )
  self.prepare_project_file_effect_preview(
    prepared,
    run,
    captured,
    inputs,
    stage,
    content,
    publication,
    lookup,
    construction,
    limits.max_result_fields,
    installation,
    record_limit,
    current,
  )
  self.prepare_project_file_dependency_inventory(
    managed,
    prepared,
    run.request,
    plan,
    content,
    publication,
    lookup,
    construction,
    retention_bodies,
    record_limit,
    current,
  )
  self.prepare_project_file_captured_run(
    managed,
    prepared,
    run.request,
    plan,
    inputs,
    publication,
    content,
    construction,
    limits.max_result_fields,
    record_limit,
    current,
  )
}

///|
// The selected Native File STORE is a published command. Verify the original
// member proof and command before handing it to the existing Run issuer.
fn LocalCommandBusinessPreparation::prepare_project_file_captured_run(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  prepared : @run_host.PreparedClientEffectComputation,
  request : @run_host.ClientRequestIdentity,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  inputs : @strategy.CapturedEffectInputs,
  publication : LocalProjectFileKeyedPublication,
  content : LocalProjectFileLookupContent,
  construction : LocalNativeMockEffectImportConstruction,
  max_fields : Int,
  max_bytes : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let report = issue => {
    self.original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  guard current() &&
    content.preview is Some(preview) &&
    preview._retained_captured_run is None &&
    preview._retained_dependency_inventory is Some(inventory) &&
    preview._retained_captured_sources is Some(sources) &&
    preview._retained_local_sources is Some(local_sources) &&
    content._retained_public_results is Some(results) &&
    results._retained_receipt is Some(receipt) &&
    results.review_arguments is None else {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  let materials = publication.materials
  let limits = @run_host.client_standard_effect_computation_limits().effects
  let max_nodes = limits.max_admission_nodes
  let max_depth = limits.max_admission_depth
  let max_work = limits.max_work
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let members = @publication.effect_preview_member_count(identity)
  if members != content.proposals.length() ||
    members != sources.length() ||
    members != local_sources.length() ||
    members < 1 ||
    max_fields < 0 ||
    max_fields > 2147483634 {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  for index in 0..<members {
    if @publication.effect_preview_member_kind(identity, index) !=
      Some("command") ||
      @publication.effect_preview_member_plan_cid(identity, index) is Some(_) {
      stop("LocalOriginalEffectComputationUnavailable")
    }
  }
  let slots = 3L * results._retained_results.length().to_int64() +
    sources.length().to_int64() +
    local_sources.length().to_int64()
  if slots > 2147483647L || !current() {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  @local_values.reserve_installed_effect_dependency_capture(
    managed,
    prepared,
    request,
    plan,
    materials.run_definition,
    publication.invocation,
    slots.to_int(),
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  // The existing visitor checks the exact proof, Preview, invocation and
  // member input even with no row-plan terminal. If a mismatched checked
  // terminal ever reaches the measuring writer, back its fixed object frames
  // and field vocabulary, then refuse before writing a plan body.
  construction
  .prepare_body_result(
    @encode.measuring_writer_construction_extent(max_fields + 13, max_depth)
    .bind(shape => {
      @execution.preparation_representation_cost({
        record_headers: shape.record_headers,
        reference_slots: shape.reference_slots,
        scalar_words: shape.scalar_words,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
    })
    .bind(bytes => @execution.execution_capacity(0L, bytes)),
  )
  .native_effect_proposal_with_cause(report)
  @run_host.visit_client_effect_captured_plan_wires(
    materials,
    inputs,
    preview.inputs,
    preview._retained_proofs,
    publication.invocation,
    max_fields,
    max_work,
    max_bytes,
    max_nodes,
    max_depth,
    (_, _) => (),
    before_wire=Some((_, _, _) => false),
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::PublicCapture(issue))
  .native_effect_proposal_with_cause(report)
  if !current() {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  construction
  .yield_returned_workspace()
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  let count = results._retained_results.length().to_int64()
  guard current() &&
    @execution.preparation_array_representation(7L, 7L * count, false)
    is Some(arrays) &&
    @execution.preparation_representation_cost({
      ..arrays,
      record_headers: arrays.record_headers + 2L,
      reference_slots: arrays.reference_slots + 8L,
      scalar_words: arrays.scalar_words + 1L,
    })
    is Some(bytes) &&
    construction.prepare_body(
      self.original,
      @execution.execution_capacity(bytes, bytes),
    ) &&
    current() else {
    stop("LocalOriginalFileStoreReviewUnavailable")
  }
  let review : LocalProjectFileReviewArguments = {
    definitions: results._retained_results.map(result => result.definition),
    artifacts: results._retained_results.map(result => result.artifact),
    derivations: results._retained_results.map(result => {
      result._retained_derivation
    }),
    orderings: results._retained_results.map(result => result._retained_ordering),
    retentions: results._retained_results.map(result => {
      result._retained_retention
    }),
    schemas: results._retained_results.map(result => result._retained_schema),
    codecs: results._retained_results.map(result => result._retained_codec),
  }
  results.review_arguments = Some(review)
  let snapshots = results._retained_results.map(result => {
    result._retained_snapshot
  })
  let issuer = @local_values.begin_installed_effect_dependency_capture(
      managed,
      prepared,
      request,
      plan,
      materials.run_definition,
      publication.invocation,
      review.definitions,
      review.artifacts,
      results._retained_manifest,
      receipt,
      snapshots,
      sources,
      local_sources,
      [],
      preview._retained_authoring,
      [],
      identity,
      [],
      [],
      @publication.captured_effect_dependency_inventory_json(inventory),
      [],
      max_bytes,
      max_nodes,
      max_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal_with_cause(report)
  while true {
    if !current() {
      stop("LocalOriginalEffectComputationUnavailable")
    }
    if @local_values.advance_installed_effect_dependency_capture(
        managed, prepared, request, plan, issuer, 64,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
      .native_effect_proposal_with_cause(report) {
      break
    }
  }
  let original = @local_values.finish_installed_effect_dependency_capture(
      managed, prepared, request, plan, issuer,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal_with_cause(report)
  preview._retained_captured_run = Some(original)
  if !current() {
    stop("LocalOriginalEffectComputationUnavailable")
  }
}

///|
// The original dependency group funds the parallel Host arrays before any
// borrow is copied into those arrays. The Source and Result owners keep the
// referenced immutable protocol bodies.
fn LocalCommandBusinessPreparation::prepare_project_file_dependency_inventory(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  prepared : @run_host.PreparedClientEffectComputation,
  request : @run_host.ClientRequestIdentity,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  content : LocalProjectFileLookupContent,
  publication : LocalProjectFileKeyedPublication,
  lookup : @run_host.ClientKeyedLookupInput,
  construction : LocalNativeMockEffectImportConstruction,
  retention_bodies : Array[@publication.CapturedEffectDependencyBody],
  max_bytes : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let report = issue => {
    self.original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  let roots_count = content.proposals.length()
  guard current() &&
    content.preview is Some(preview) &&
    preview._retained_dependency_inventory is None &&
    preview._retained_local_sources is Some(local_sources) &&
    local_sources.length() == roots_count &&
    @run_host.client_effect_keyed_source_unit_cached_dependency_bodies(
      publication.source_unit,
      lookup,
    )
    is Some(source_bodies) else {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  let limits = @run_host.client_standard_effect_computation_limits().effects
  construction
  .prepare_body_result(
    mock_effect_dependency_measurement_bytes(
      limits.max_admission_nodes,
      limits.max_admission_depth,
    ).bind(bytes => @execution.execution_capacity(0L, bytes)),
  )
  .native_effect_proposal_with_cause(report)
  let policies = @run_host.prepared_client_effect_publication_policy_bodies(
      prepared,
      max_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
      retain_catalog=false,
      before_body=Some((bytes, nodes, depth) => {
        current() &&
        construction.prepare_body(
          self.original,
          native_mock_effect_canonical_body_capacity(bytes, nodes, depth),
        ) &&
        current()
      }),
    )
    .map_err(issue => {
      LocalNativeMockEffectProposalIssue::PolicyDependency(issue)
    })
    .native_effect_proposal_with_cause(report)
  // The two extra bodies are the Unit's original scope and bound retention.
  let mut entries = retention_bodies.length().to_int64() +
    source_bodies.length().to_int64() +
    policies.length().to_int64() +
    2L
  for exported in content.result_exports {
    let entry = exported.original
    if content.proposals.any(proposal => proposal.result_index == entry.index) {
      guard entry.artifact is Some(artifact) &&
        entry._retained_dependency is Some(capture) &&
        @run_host.client_effect_dependency_capture_matches_artifact(
          capture, artifact,
        ) else {
        stop("LocalOriginalEffectDependencyInventoryUnavailable")
      }
      entries += @run_host.client_effect_dependency_capture_body_count(capture).to_int64()
    }
  }
  if entries > 2147483647L - roots_count.to_int64() || !current() {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  construction
  .yield_returned_workspace()
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  @local_values.reserve_installed_effect_dependency_group(
    managed,
    prepared,
    request,
    plan,
    entries.to_int(),
    roots_count,
  )
  .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
  .native_effect_proposal_with_cause(report)
  let kinds : Array[String] = Array(capacity=entries.to_int())
  let identities : Array[String?] = Array(capacity=entries.to_int())
  let wires : Array[String] = Array(capacity=entries.to_int())
  let roots : Array[@run_host.ClientEffectLocalResultArtifact] = Array(
    capacity=roots_count,
  )
  let originals : Array[@run_host.ClientEffectLocalResultArtifact] = Array(
    capacity=roots_count,
  )
  let append = (kind, cid, wire) => {
    kinds.push(kind)
    identities.push(Some(cid))
    wires.push(wire)
  }
  let retain = body => {
    append(
      @publication.captured_effect_dependency_body_kind(body),
      @publication.captured_effect_dependency_body_cid(body),
      @publication.captured_effect_dependency_body_json(body),
    )
  }
  for body in retention_bodies {
    retain(body)
  }
  for (kind, cid, wire) in policies {
    append(kind, cid, wire)
  }
  for body in source_bodies {
    retain(body)
  }
  for
    (kind, cid, wire) in @run_host.client_effect_keyed_source_unit_metadata_bodies(
      publication.source_unit,
    ) {
    append(kind, cid, wire)
  }
  for proposal in content.proposals {
    guard content.original_result_for_proposal(proposal) is Some(entry) &&
      entry.artifact is Some(artifact) &&
      entry._retained_dependency is Some(capture) else {
      stop("LocalOriginalEffectDependencyInventoryUnavailable")
    }
    roots.push(artifact)
    if !originals.any(previous => physical_equal(previous, artifact)) {
      originals.push(artifact)
      for
        index in 0..<@run_host.client_effect_dependency_capture_body_count(
          capture,
        ) {
        guard @run_host.client_effect_dependency_capture_body_at(capture, index)
          is Some(body) else {
          stop("LocalOriginalEffectDependencyInventoryUnavailable")
        }
        retain(body)
      }
    }
  }
  if wires.length().to_int64() != entries || !current() {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  let inventory = @local_values.prepare_installed_effect_dependency_inventory_retained(
      managed,
      prepared,
      request,
      plan,
      kinds,
      identities,
      wires,
      roots,
      max_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
      original_artifacts=originals,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Managed(issue))
    .native_effect_proposal_with_cause(report)
  preview._retained_dependency_inventory = Some(inventory)
  if !current() {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
}

///|
fn LocalCommandBusinessPreparation::prepare_project_file_keyed_result(
  self : Self,
  managed : @local_values.ClientInstalledManagedRun,
  prepared : @run_host.PreparedClientEffectComputation,
  run : @local_values.ClientRequestEffectKeyedRun,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  captured : @strategy.CapturedEffectRunDAG,
  execution : @local_values.LocalValuesExecution,
  inputs : @strategy.CapturedEffectInputs,
  publication : LocalProjectFileKeyedPublication,
  construction : LocalNativeMockEffectImportConstruction,
  limits : @run_host.PublicationOutputExportLimits,
  bridge : @execution.ManagedPublicationBridgeLimits,
  result_export : LocalProjectFileResultExport,
  result : @strategy.CapturedEffectLocalResult,
  proposals : Array[LocalProjectFileEffectProposal],
  record_limit : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let original = self.original
  let entry = result_export.original
  let report = issue => {
    original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  let borrow = @strategy.captured_effect_local_result_borrow(result)
  let wire = limits.payload_wire
  guard @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) &&
    construction.prepare_result_export_workspace(
      original,
      borrow,
      rows,
      limits.max_result_workspace_entries,
      limits.max_rows,
      wire.max_nodes,
      limits.values,
    )
    is Some(schema_workspace) else {
    stop("LocalOriginalFileEffectResultUnavailable")
  }
  let exported = if @strategy.captured_any_result_borrow_requires_managed_export(
      borrow,
    ) {
    let managed_export = execution
      .prepare_effect_result_export(
        captured,
        inputs,
        entry.index,
        bridge.row,
        bridge.entries,
        bridge.name_bytes,
        limits,
        reserve_row_copy=Some((bytes, decoder) => {
          current() &&
          construction
          .reserve_row_copy(bytes, decoder)
          .retain_mock_effect_proposal_issue(report)
        }),
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::ManagedExport(issue))
      .native_effect_proposal(original)
    entry.managed_export = Some(managed_export)
    managed_export
    .captured_export()
    .unwrap_or_else(() => stop("LocalOriginalFileEffectResultUnavailable"))
  } else {
    @strategy.start_captured_effect_local_result_export(
      inputs,
      entry.index,
      {
        max_fields: limits.max_result_fields,
        max_mapping_work: limits.max_result_mapping_work,
        max_order_work: limits.max_result_order_work,
        max_workspace_entries: limits.max_result_workspace_entries,
      },
      limits.max_rows,
      limits.values,
      wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    )
    .map_err(issue => {
      LocalNativeMockEffectProposalIssue::ManagedExport(Binding(issue))
    })
    .native_effect_proposal(original)
  }
  entry.exported = Some(exported)
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  let fund_metadata = construction.export_metadata_funding(
    original, schema_workspace,
  )
  while !@execution.advance_completed_result_relation_export(
          preparation,
          31,
          before_metadata=Some(capacity => current() && fund_metadata(capacity)),
        )
        .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
        .native_effect_proposal(original).0 {
    if !current() {
      stop("LocalOriginalFileEffectResultUnavailable")
    }
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
      preparation,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
    .native_effect_proposal(original)
  entry.stream = Some(stream)
  let workspace = native_mock_effect_open_export_metadata(
    original, preparation, stream,
  )
  let (fund_wire, fund_row, row_workspace) = construction.export_row_funding(
    workspace, report,
  )
  let before_wire = capacity => current() && fund_wire(capacity)
  for proposal in proposals {
    if proposal.result_index == entry.index {
      guard @execution.preparation_array_representation(
          1L,
          rows.to_int64(),
          false,
        )
        is Some(array) &&
        @execution.preparation_representation_cost(array) is Some(bytes) &&
        construction.prepare_body(
          original,
          @execution.execution_capacity(bytes, bytes),
        ) else {
        stop("LocalOriginalFileEffectProposalsUnavailable")
      }
      proposal.rows = Array(capacity=rows)
    }
  }
  let mut consumed = 0
  while @execution.next_completed_output_export_canonical_row(
          stream,
          wire.max_nodes,
          wire.max_depth,
          wire.max_bytes,
          before_emit=Some(before_wire),
          before_measure=Some(before_wire),
          before_decode=Some((bytes, nodes, depth) => {
            current() && fund_row(bytes, nodes, depth)
          }),
        )
        .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
        .native_effect_proposal(original)
        is Some((index, _, row)) {
    for proposal in proposals {
      if proposal.result_index == entry.index {
        guard proposal.rows.length() < rows && current() else {
          stop("LocalOriginalFileEffectProposalsUnavailable")
        }
        self.project_original_file_proposal_row(
          proposal,
          construction,
          limits,
          row_workspace.val,
          row,
          index,
        )
      }
    }
    consumed += 1
  }
  for proposal in proposals {
    if proposal.result_index == entry.index {
      @strategy.finish_captured_effect_proposal_plan(proposal.plan, consumed)
      .map_err(issue => LocalNativeMockEffectProposalIssue::Proposal(issue))
      .native_effect_proposal(original)
    }
  }
  let (receipt, _) = @execution.finish_completed_relation_export(
      stream,
      before_finish=Some(before_wire),
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Completed(issue))
    .native_effect_proposal(original)
  entry.receipt = Some(receipt)
  construction.retain_export_metadata(original, preparation, receipt)
  let name = @execution.managed_result_occurrence_name(
    @strategy.captured_any_result_borrow_occurrence(borrow),
  )
  let definition = construction.issue_result_definition(
    original,
    prepared,
    @strategy.captured_effect_local_result_stage(result),
    name,
  )
  entry._retained_definition = Some(definition)
  let artifact = @local_values.prepare_installed_effect_keyed_result_artifact(
      managed,
      plan,
      run.request,
      inputs,
      exported,
      publication.source_unit,
      definition,
      receipt,
      @run_host.client_effect_allowed_run_admission(run.allowed),
      run.definition,
      publication.invocation,
      publication.observation,
      16384,
      1024,
      20,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::UnitPublication(issue))
    .native_effect_proposal(original)
  entry.artifact = Some(artifact)
  // The original export must still be readable for dependency admission.
  // Binding Command content can consume that read after the dependency is held.
  self.retain_project_file_result_dependency(
    captured, inputs, publication, result_export, construction, limits, record_limit,
    current,
  )
  for member_index, proposal in proposals {
    if proposal.result_index == entry.index {
      self.bind_original_file_store_requests(
        prepared, inputs, member_index, artifact, proposal, construction, limits,
        record_limit, current,
      )
    }
  }
}

///|
fn LocalProjectFileLookupContent::close_keyed_results(
  self : Self,
) -> Result[Bool, LocalCommandPreparationIssue] {
  self._retained_public_results = None
  if self.preview is Some(preview) {
    for verifier in preview.verifiers {
      @strategy.cancel_captured_effect_plan_verifier(verifier)
    }
    self.preview = None
  }
  while self.proposals.last() is Some(proposal) {
    @strategy.cancel_captured_effect_proposal_plan(proposal.plan)
    proposal.recovery = None
    proposal.rows.clear()
    self.proposals.pop() |> ignore
  }
  while self.result_exports.last() is Some(result) {
    result.public_result = None
    let entry = result.original
    if entry.artifact is Some(artifact) &&
      !@run_host.advance_release_client_effect_command_content_artifact(
        artifact, 4096,
      ) {
      return Ok(false)
    }
    entry.close()
    self.result_exports.pop() |> ignore
  }
  if self.effect_inputs is Some(inputs) {
    @strategy.release_captured_effect_inputs(inputs) |> ignore
    if !@strategy.captured_effect_inputs_closed(inputs) {
      return Ok(false)
    }
    self.effect_inputs = None
  }
  if self.result_capture is Some(operation) {
    match @local_values.retire_installed_effect_operation(operation, true) {
      Err(issue) => return Err(CommandBusinessEffectProposals(Managed(issue)))
      Ok(false) => return Ok(false)
      Ok(true) => self.result_capture = None
    }
  }
  Ok(true)
}
