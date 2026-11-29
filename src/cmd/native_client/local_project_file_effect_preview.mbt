///|
// This Preview borrows the exact result pins and installed collection from
// the captured operation. The original Content holder closes them.
priv struct LocalProjectFileEffectPreview {
  inputs : @strategy.CapturedEffectPreviewInputs
  verifiers : Array[@strategy.CapturedEffectPlanVerifier]
  _retained_proofs : Array[@strategy.CapturedEffectPlanProof]
  _retained_authoring : @publication.RunEvidenceValue
  _retained_wire : String
  _retained_keys : Array[Array[@effect.EffectDispatchKey]]
  _retained_sources : Array[@publication.PublicationContract]
  _retained_identities : Array[@run_host.ClientEffectLocalIdentity]
  mut _retained_local_manifest : @run_host.ClientEffectLocalManifest?
  mut _retained_captured_sources : Array[
    @publication.CapturedEffectSourceArtifact,
  ]?
  mut _retained_local_sources : Array[
    @publication.CapturedLocalEffectSourceEvidence,
  ]?
  mut _retained_dependency_inventory : @publication.CapturedEffectDependencyInventory?
  mut _retained_captured_run : @publication.PreparedCapturedEffectRun?
}

///|
fn native_project_file_preview_wire(
  value : Json,
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> (String, Int, Int, Int) raise ClientStop {
  let canonical = @canonical.from_json(
    value,
    nodes,
    depth,
    bytes,
    data_keys=true,
  ) catch {
    _ => stop("LocalOriginalFileStorePreviewUnavailable")
  }
  @canonical.stringify_value_with_usage(canonical, bytes, nodes, depth) catch {
    _ => stop("LocalOriginalFileStorePreviewUnavailable")
  }
}

///|
fn native_project_file_preview_cid(
  value : Json,
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> String raise ClientStop {
  let (wire, _, _, _) = native_project_file_preview_wire(
    value, bytes, nodes, depth,
  )
  "sha256:" +
  @sha.text_hex(wire).unwrap_or_else(() => {
    stop("LocalOriginalFileStorePreviewUnavailable")
  })
}

///|
// Same installed command, original ordered request CIDs, and runtime owner
// bind the Preview and its cold reopening. This hash grants no write.
fn native_project_file_store_capability_cid(
  store : LocalProjectFileStoreInstallation,
  request_cids : Array[Json],
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String raise ClientStop {
  native_project_file_preview_cid(
    {
      "version": "actql-installed-row-effect-capability/0.1",
      "connector_registration": "local",
      "connector_revision": "local/0.1",
      "runtime_bundle_cid": Json::string(store.runtime_cid),
      "binding_cid": Json::string(store.binding_cid),
      "connection": Json::string(store.file.name),
      "resource": "files",
      "command_cid": Json::string(store.target.command_cid),
      "operation": "files.write",
      "route": "single_serial",
      "idempotency": "unavailable",
      "request_cids": Json::array(request_cids),
    },
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
// This is the same global namespace used by the installed File STORE. The
// conservative footprint never treats distinct root spellings as disjoint.
fn native_project_file_store_footprint() -> Json raise ClientStop {
  let boundary = native_project_file_preview_cid(
    {
      "provider_namespace": "local",
      "resource_kind": "file",
      "boundary": "filesystem-directory-entries",
    },
    256,
    8,
    4,
  )
  let scheme = native_project_file_preview_cid(
    {
      "provider_namespace": "local",
      "resource_kind": "file",
      "identity": "portable-ascii-basename-casefolded",
    },
    256,
    8,
    4,
  )
  {
    "kind": "opaque",
    "provider_namespace": "local",
    "resource_kind": "file_collection",
    "provider_boundary_cid": Json::string(boundary),
    "resource_identity_scheme_cid": Json::string(scheme),
    "provider_object_identity_cids": [],
  }
}

///|
// Retain the exact command request CID alongside its admitted target and
// intended value. The physical exclusive-create guard belongs after approval.
fn LocalNativeMockEffectImportConstruction::project_file_store_preview_row(
  construction : Self,
  store : LocalProjectFileStoreInstallation,
  request : String,
  row_backing : Int64,
  pending : String,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> (Int64, Json) raise ClientStop {
  let backed = construction.fund_preview_target_row(
    request, row_backing, report,
  )
  guard native_mock_preview_json(request) is Object(fields) &&
    fields.length() == 4 &&
    json_text(fields, "binding") == Some(store.binding_cid) &&
    json_text(fields, "command") == Some(store.target.command_cid) &&
    fields.get("target") is Some(Object(_) as target) &&
    fields.get("value") is Some(Object(_) as value) else {
    stop("LocalOriginalFileStorePreviewUnavailable")
  }
  let inapplicable : Json = { "state": "not_applicable" }
  (
    backed,
    {
      "target_row_identity": target,
      "target_guard": inapplicable,
      "before": inapplicable,
      "after": inapplicable,
      "intended_changes": { "state": "present", "value": value },
      "row_preview_cid": Json::string(pending),
      "row_idempotency_key": Json::string(pending),
    },
  )
}

///|
fn LocalProjectFileLookupContent::original_result_for_proposal(
  content : Self,
  proposal : LocalProjectFileEffectProposal,
) -> LocalNativeMockEffectUnitResult? {
  content.result_exports
  .iter()
  .find_first(entry => entry.original.index == proposal.result_index)
  .map(entry => entry.original)
}

///|
// Issue the Preview from the actual capture and bind its rows by a second
// reading of the immutable, previously funded Result snapshot.
fn LocalCommandBusinessPreparation::prepare_project_file_effect_preview(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  run : @local_values.ClientRequestEffectKeyedRun,
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  stage : Int,
  content : LocalProjectFileLookupContent,
  publication : LocalProjectFileKeyedPublication,
  lookup : @run_host.ClientKeyedLookupInput,
  construction : LocalNativeMockEffectImportConstruction,
  max_fields : Int,
  installation : LocalRunInstallation,
  max_bytes : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let original = self.original
  let report = issue => {
    original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  let policy = @run_host.client_standard_effect_computation_limits()
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  let max_work = policy.effects.max_work
  guard current() &&
    content.preview is None &&
    !content.proposals.is_empty() &&
    @run_host.prepared_client_effect_request_scope(prepared, run.request)
    is Ok(scope) &&
    @run_host.client_keyed_lookup_native_completion(lookup) is Some(barrier) else {
    stop("LocalOriginalFileStorePreviewUnavailable")
  }
  let materials = publication.materials
  let (draft, authoring, sources, identities, count) = {
    let mut row_backing = construction.fund_file_store_preview_metadata(
      0L, 0, 0, report,
    )
    let definition = @run_host.prepared_client_effect_computation_definition_cid(
      prepared,
    )
    let (authoring_wire, _, _, _) = native_project_file_preview_wire(
      {
        "version": "actql-authoring-context/0.1",
        "program_definition_cid": Json::string(definition),
        "annotations": [],
      },
      512,
      8,
      3,
    )
    let authoring = @publication.seal_run_evidence_value(
      "authoring_context", authoring_wire, 512, 8, 3,
    ).unwrap_or_else(() => stop("LocalOriginalFileStorePreviewUnavailable"))
    let pending = "sha256:" + "0".repeat(64)
    let footprint = native_project_file_store_footprint()
    let headers = @checked.effect_program_static_headers(
      @run_host.prepared_client_effect_computation_candidate(prepared),
    )
    let mut row_count = 0
    let effects : Array[Json] = []
    let sources : Array[@publication.PublicationContract] = []
    let identities : Array[@run_host.ClientEffectLocalIdentity] = []
    for index, proposal in content.proposals {
      guard current() &&
        @syntax.effect_header_at(headers, index) is Some(header) &&
        content.original_result_for_proposal(proposal) is Some(entry) &&
        entry.artifact is Some(artifact) &&
        @run_host.client_effect_member_descriptor(
          prepared,
          stage,
          @syntax.effect_header_id(header),
          max_work,
        )
        is Ok(descriptor) &&
        descriptor.0 == index &&
        descriptor.2 == "command" &&
        descriptor.3 == "file_collection" &&
        descriptor.5 == proposal.store.target.command_cid &&
        descriptor.6 is Some(result_name) &&
        proposal.rows.length() <= max_work - row_count else {
        stop("LocalOriginalFileStorePreviewUnavailable")
      }
      let text = result_name.length() +
        descriptor.1.length() +
        descriptor.4.length() +
        proposal.store.file.name.length()
      row_backing = construction.fund_file_store_preview_metadata(
        row_backing,
        text,
        proposal.rows.length(),
        report,
      )
      let source = @run_host.issue_client_effect_local_source_artifact(
          materials,
          inputs,
          index,
          artifact,
          publication.invocation,
          @run_host.client_effect_local_result_retention(artifact),
          proposal.store.binding_cid,
          installation.store_authority_cid,
          max_bytes,
          max_nodes,
          max_depth,
        )
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::PreviewSource(issue)
        })
        .native_effect_proposal_with_cause(report)
      let (_, source_binding) = @publication.effect_source_artifact_preview_binding(
          source,
          @publication.publication_contract_identity(publication.invocation),
          result_name,
          installation.store_authority_cid,
        )
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::PreviewSource(Artifact(issue))
        })
        .native_effect_proposal_with_cause(report)
      sources.push(source)
      let identity = @run_host.issue_source_free_client_effect_local_identity(
          prepared, inputs, index, artifact, max_work, max_bytes, max_nodes, max_depth,
        )
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::PreviewIdentity(issue)
        })
        .native_effect_proposal_with_cause(report)
      identities.push(identity)
      let changes : Array[Json] = []
      let request_cids : Array[Json] = []
      for row in proposal.rows {
        guard current() && row is BoundFileStore(request, cid) else {
          stop("LocalOriginalFileStorePreviewUnavailable")
        }
        let (next, change) = construction.project_file_store_preview_row(
          proposal.store,
          request,
          row_backing,
          pending,
          report,
        )
        row_backing = next
        changes.push(change)
        request_cids.push(Json::string(cid))
      }
      row_count += changes.length()
      let capability = native_project_file_store_capability_cid(
        proposal.store,
        request_cids,
        max_bytes,
        max_nodes,
        max_depth,
      )
      effects.push({
        "effect_id": Json::string(descriptor.1),
        "effect_kind": "command",
        "target": Json::string(descriptor.3),
        "contract": Json::string(descriptor.4),
        "resolved_command_contract_cid": Json::string(descriptor.5),
        "effect_identity_cid": Json::string(
          @run_host.client_effect_local_identity_cid(identity),
        ),
        "source_result": Json::string(result_name),
        "result_artifact_cid": Json::string(
          @run_host.client_effect_local_result_artifact_cid(artifact),
        ),
        "preview_strength": "full_diff",
        "source_binding_cid": Json::string(source_binding),
        "capability_evidence_cid": Json::string(capability),
        "authority_scope_cid": Json::string(
          @request_scope.logical_request_scope_authority(scope),
        ),
        "required_permissions": ["files.write"],
        "on_item_failure": Json::string(descriptor.7),
        "write_footprint": footprint,
        "count": Json::number(changes.length().to_double()),
        "max_items": Json::number(changes.length().to_double()),
        "changes": Json::array(changes),
        "row_order": [],
        "effect_member_preview_cid": Json::string(pending),
        "executed": false,
      })
    }
    let draft : Json = {
      "version": "actql-effect-preview/0.1",
      "sensitivity": "private",
      "retention_class": "authority-evidence",
      "encryption_required": true,
      "program_semantics_cid": Json::string(
        @run_host.prepared_client_effect_computation_semantics_cid(prepared),
      ),
      "program_definition_cid": Json::string(definition),
      "invocation_cid": Json::string(
        @publication.publication_contract_identity(publication.invocation),
      ),
      "run_identity_cid": Json::string(
        @publication.publication_contract_identity(run.definition),
      ),
      "compiled_plan_cid": Json::string(
        @publication.publication_contract_identity(
          @run_host.client_effect_compilation_compiled_plan(
            materials.compilation,
          ),
        ),
      ),
      "check_environment_cid": Json::string(
        @run_host.prepared_client_effect_computation_environment_cid(prepared),
      ),
      "authoring_context": native_mock_preview_json(
        @publication.run_evidence_value_json(authoring),
      ),
      "barrier_provenance_cids": [
        Json::string(
          @publication.publication_contract_identity(barrier.evidence),
        ),
      ],
      "model_derived": false,
      "model_task_contract_cids": [],
      "model_invocation_evidence_cids": [],
      "model_response_artifact_cids": [],
      "effects": Json::array(effects),
      "executed": false,
      "effect_preview_cid": Json::string(pending),
    }
    construction.fund_preview_draft_encoding(
      draft, row_backing, max_bytes, max_nodes, max_depth, report,
    )
    (
      native_project_file_preview_wire(draft, max_bytes, max_nodes, max_depth),
      authoring,
      sources,
      identities,
      row_count,
    )
  }
  let run_cid = @publication.publication_contract_identity(run.definition)
  let authoring_cid = @publication.run_evidence_value_identity(authoring)
  let authored = construction.prepare_measured_effect_preview(
    draft,
    (run_cid, authoring_cid),
    count,
    (max_bytes, max_nodes, max_depth),
    true,
    report,
  )
  let (keys, key_cids) = prepare_native_effect_preview_keys(
    @publication.authored_effect_preview_identity(authored),
    scope,
    report,
  )
  let (wire, identity) = construction
    .complete_measured_effect_preview(authored, key_cids, report)
    .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewBody(issue))
    .native_effect_proposal_with_cause(report)
  @effect.check_admitted_effect_preview_apply_keys(identity, scope, keys)
  .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewKeys(issue))
  .native_effect_proposal_with_cause(report)
  let preview = @run_host.bind_admitted_captured_client_effect_preview(
      materials,
      captured,
      inputs,
      publication.invocation,
      stage,
      identity,
      authoring_cid,
      identities,
      max_work,
      { max_work, max_fields, max_bytes, max_nodes, max_depth, },
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewBinding(issue))
    .native_effect_proposal_with_cause(report)
  construction.retain_file_store_preview_evidence(
    wire, identity, authoring, sources, identities, report,
  )
  let held : LocalProjectFileEffectPreview = {
    inputs: preview,
    verifiers: [],
    _retained_proofs: [],
    _retained_authoring: authoring,
    _retained_wire: wire,
    _retained_keys: keys,
    _retained_sources: sources,
    _retained_identities: identities,
    _retained_local_manifest: None,
    _retained_captured_sources: None,
    _retained_local_sources: None,
    _retained_dependency_inventory: None,
    _retained_captured_run: None,
  }
  content.preview = Some(held)
  self.verify_project_file_effect_preview(
    content,
    held,
    (max_bytes, max_nodes, max_depth),
    max_fields,
    max_work,
    current,
  )
  self.prepare_project_file_local_effect_manifest(
    prepared,
    publication,
    content,
    held,
    construction,
    (max_bytes, max_nodes, max_depth),
    current,
  )
  self.bind_project_file_effect_capture_sources(
    prepared,
    inputs,
    content,
    held,
    publication,
    installation.store_authority_cid,
    construction,
    (max_bytes, max_nodes, max_depth),
    current,
  )
}

///|
// All checked Unit results participate, including a private Result on which
// an Effect depends. The public Manifest binds a different result inventory.
fn LocalCommandBusinessPreparation::prepare_project_file_local_effect_manifest(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  publication : LocalProjectFileKeyedPublication,
  content : LocalProjectFileLookupContent,
  preview : LocalProjectFileEffectPreview,
  construction : LocalNativeMockEffectImportConstruction,
  limits : (Int, Int, Int),
  current : () -> Bool,
) -> Unit raise ClientStop {
  let (max_bytes, max_nodes, max_depth) = limits
  let report = issue => {
    self.original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  guard current() &&
    content.preview is Some(original) &&
    physical_equal(original, preview) &&
    preview._retained_local_manifest is None else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let count = content.result_exports.length()
  let view = @execution.preparation_array_representation(
      1L,
      count.to_int64(),
      false,
    )
    .bind(@execution.preparation_representation_cost)
    .bind(bytes => @execution.execution_capacity(0L, bytes))
  construction
  .prepare_body_result(view)
  .native_effect_proposal_with_cause(report)
  if !current() {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let artifacts : Array[@run_host.ClientEffectLocalResultArtifact] = Array(
    capacity=count,
  )
  for result in content.result_exports {
    guard result.original.artifact is Some(artifact) else {
      stop("LocalOriginalFileStoreResultEvidenceUnavailable")
    }
    artifacts.push(artifact)
  }
  let invocation = @run_host.client_effect_keyed_source_unit_invocation(
    publication.source_unit,
  )
  let mut workspace = 0L
  let fund_inventory = fn(results, headers, supplied) {
    let capacity = native_mock_effect_manifest_inventory(
      results, headers, supplied, max_nodes, max_depth,
    ).bind(inventory => {
      @execution.add_execution_capacity(view.unwrap(), inventory)
    })
    if !current() ||
      !construction.prepare_body(self.original, capacity) ||
      !current() {
      return false
    }
    let funded = capacity.unwrap()
    workspace = @execution.execution_capacity_execution_bytes(funded) -
      @execution.execution_capacity_retained_bytes(funded)
    true
  }
  let fund_body = fn(shape) {
    current() &&
    construction.prepare_body(
      self.original,
      @local_values.installed_effect_imported_model_evidence_body_capacity(
        "local_manifest",
        shape,
        @run_host.client_effect_local_invocation_cid(invocation),
        workspace,
      ),
    ) &&
    current()
  }
  let manifest = @run_host.issue_client_effect_local_manifest(
      prepared,
      invocation,
      artifacts,
      max_bytes,
      max_nodes,
      max_depth,
      funding=Some((fund_inventory, fund_body)),
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Manifest(issue))
    .native_effect_proposal_with_cause(report)
  preview._retained_local_manifest = Some(manifest)
  if !current() {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
}

///|
// Each member keeps one binding to the same Run and its checked Result.
// Only the holding CID is newly owned data. The fixed five-field hash and
// sequential lookups share one workspace across all members.
fn project_file_captured_source_capacity(
  count : Int,
) -> @execution.ExecutionCapacity? {
  let members = count.to_int64()
  guard @execution.preparation_array_representation(2L, 2L * members, false)
    is Some(slots) &&
    @encode.hash_writer_live_key_inventory(5, 2) is Some(hash) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained: {
      // Preview's two held arrays and each four-reference Source binding.
      // Local evidence and its Canonical value are funded before final parse.
      record_headers: slots.record_headers + 2L + members,
      reference_slots: slots.reference_slots + 2L + 4L * members,
      scalar_words: slots.scalar_words,
      owned_utf16_units: 71L * members,
      owned_wire_bytes: 0L,
    },
    workspace: {
      // Fixed Result iterator, original membership/fact lookups, their
      // option/result carriers and the four-field comparison array.
      record_headers: hash.record_headers + 32L,
      reference_slots: hash.reference_slots + 32L,
      scalar_words: hash.scalar_words + 16L,
      owned_utf16_units: hash.owned_utf16_units,
      owned_wire_bytes: hash.owned_wire_bytes,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
fn LocalCommandBusinessPreparation::bind_project_file_effect_capture_sources(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  content : LocalProjectFileLookupContent,
  preview : LocalProjectFileEffectPreview,
  publication : LocalProjectFileKeyedPublication,
  store_authority : String,
  construction : LocalNativeMockEffectImportConstruction,
  limits : (Int, Int, Int),
  current : () -> Bool,
) -> Unit raise ClientStop {
  let report = issue => {
    self.original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let count = @publication.effect_preview_member_count(identity)
  guard current() &&
    content.preview is Some(original) &&
    physical_equal(original, preview) &&
    preview._retained_captured_sources is None &&
    preview._retained_local_sources is None &&
    preview._retained_local_manifest is Some(manifest) &&
    count == content.proposals.length() &&
    count == preview._retained_proofs.length() &&
    count == preview._retained_sources.length() else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  construction
  .prepare_body_result(project_file_captured_source_capacity(count))
  .native_effect_proposal_with_cause(report)
  guard current() else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
  let sources : Array[@publication.CapturedEffectSourceArtifact] = Array(
    capacity=count,
  )
  let local_sources : Array[@publication.CapturedLocalEffectSourceEvidence] = Array(
    capacity=count,
  )
  preview._retained_captured_sources = Some(sources)
  preview._retained_local_sources = Some(local_sources)
  let invocation = @run_host.client_effect_keyed_source_unit_invocation(
    publication.source_unit,
  )
  let (max_bytes, max_nodes, max_depth) = limits
  let fund = fn(retained, workspace) {
    let capacity = project_file_source_inventory_bytes(retained).bind(owned => {
      project_file_source_inventory_bytes(workspace).bind(working => {
        @execution.checked_preparation_add_product(owned, working, 1L).bind(peak => {
          @execution.execution_capacity(owned, peak)
        })
      })
    })
    current() && construction.prepare_body(self.original, capacity) && current()
  }
  for index, proposal in content.proposals {
    guard current() &&
      content.original_result_for_proposal(proposal) is Some(entry) &&
      entry.artifact is Some(artifact) else {
      stop("LocalOriginalFileStoreResultEvidenceUnavailable")
    }
    let source = @publication.admit_captured_effect_source_from_result(
        identity,
        index,
        publication.invocation,
        preview._retained_sources[index],
        @run_host.client_effect_local_result_artifact_contract(artifact),
        store_authority,
      )
      .map_err(issue => {
        LocalNativeMockEffectProposalIssue::CapturedSource(issue)
      })
      .native_effect_proposal_with_cause(report)
    sources.push(source)
    let local_source = @run_host.admit_client_effect_local_source_evidence(
        prepared,
        inputs,
        index,
        manifest,
        invocation,
        artifact,
        source,
        max_bytes,
        max_nodes,
        max_depth,
        funding=Some(fund),
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::LocalSource(issue))
      .native_effect_proposal_with_cause(report)
    local_sources.push(local_source)
  }
  guard current() else {
    stop("LocalOriginalFileStoreResultEvidenceUnavailable")
  }
}

///|
fn project_file_source_inventory_bytes(
  inventory : @publication.EffectPreviewIdentityConstructionInventory,
) -> Int64? {
  @execution.preparation_representation_cost({
    record_headers: inventory.record_headers,
    reference_slots: inventory.reference_slots,
    scalar_words: inventory.scalar_words,
    owned_utf16_units: inventory.owned_utf16_units,
    owned_wire_bytes: inventory.owned_wire_bytes,
  })
}

///|
fn LocalCommandBusinessPreparation::verify_project_file_effect_preview(
  self : Self,
  content : LocalProjectFileLookupContent,
  held : LocalProjectFileEffectPreview,
  limits : (Int, Int, Int),
  max_fields : Int,
  max_work : Int,
  current : () -> Bool,
) -> Unit raise ClientStop {
  let (max_bytes, max_nodes, max_depth) = limits
  let report = issue => {
    self.original.retain_primary(CommandBusinessEffectProposals(issue))
  }
  for index, proposal in content.proposals {
    guard current() &&
      content.original_result_for_proposal(proposal) is Some(entry) &&
      entry.artifact is Some(artifact) &&
      entry._retained_dependency is Some(dependency) &&
      @run_host.client_effect_dependency_capture_relation_rows(
        dependency, artifact, max_bytes, max_nodes, max_depth,
      )
      is Some(rows) &&
      @canonical.array_count(rows) == proposal.rows.length() else {
      stop("LocalOriginalFileStorePreviewUnavailable")
    }
    let verifier = @strategy.prepare_captured_effect_plan_verifier(
        held.inputs,
        index,
        max_fields,
        max_work,
        published_target=Some(proposal.target),
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewPlan(issue))
      .native_effect_proposal_with_cause(report)
    held.verifiers.push(verifier)
    for ordinal in 0..<@canonical.array_count(rows) {
      if !current() {
        stop("LocalOriginalFileStorePreviewUnavailable")
      }
      @strategy.check_captured_effect_plan_row(
        verifier,
        @canonical.array_at(rows, ordinal).unwrap(),
        ordinal,
        max_fields,
        max_work,
        max_bytes,
        max_nodes,
        max_depth,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewPlan(issue))
      .native_effect_proposal_with_cause(report)
      |> ignore
    }
    held._retained_proofs.push(
      @strategy.finish_captured_effect_plan_verifier(verifier)
      .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewPlan(issue))
      .native_effect_proposal_with_cause(report),
    )
  }
}

///|
// Closed Preview headers, authoring/identity/source facts, and the per-member
// capability. The fixed portion is the ASCII tags, member/result fields,
// digests and numeric scalars. The original names need escaped UTF-8; each
// capability entry adds one existing 71-byte CID with quotes and separator.
fn LocalNativeMockEffectImportConstruction::fund_file_store_preview_metadata(
  construction : Self,
  prior : Int64,
  name_units : Int,
  rows : Int,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Int64 raise ClientStop {
  let extent = 4096L + 6L * name_units.to_int64() + 74L * rows.to_int64()
  let charge = @execution.preparation_array_representation(
      2L,
      2L * rows.to_int64() + 12L,
      true,
    )
    .bind(values => {
      @execution.preparation_representation_cost({
        ..values,
        record_headers: values.record_headers + 100L,
        reference_slots: values.reference_slots + 240L,
        scalar_words: values.scalar_words + 100L,
        owned_utf16_units: extent,
      })
    })
    .bind(retained => {
      if extent > 2147483647L {
        return None
      }
      @run_host.client_protocol_metadata_construction_bytes(
        extent.to_int(),
        96L,
        copies=3,
      ).bind(temporary => {
        @execution.checked_preparation_add_product(prior, retained, 1L).bind(backed => {
          @execution.checked_preparation_add_product(backed, temporary.0, 1L).map(peak => {
              (backed, peak)
            },
          )
        })
      })
    })
  construction
  .prepare_body_result(
    charge.bind(value => @execution.execution_capacity(0L, value.1)),
  )
  .native_effect_proposal_with_cause(report)
  charge.unwrap().0
}

///|
// The validator has returned its temporary parser and draft forest. Fund
// the output wire, the admitted row strings and the accompanying evidence
// before the next original row verification uses its own writer.
fn LocalNativeMockEffectImportConstruction::retain_file_store_preview_evidence(
  construction : Self,
  wire : String,
  identity : @publication.EffectPreviewIdentity,
  authoring : @publication.RunEvidenceValue,
  sources : Array[@publication.PublicationContract],
  identities : Array[@run_host.ClientEffectLocalIdentity],
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  let count = @publication.effect_preview_member_count(identity)
  let members = count.to_int64()
  let mut rows = 0L
  let mut source_nodes = 0L
  // The Rendered Preview already bounds borrowed member strings, including
  // their resource, contract and footprint fields. Wires and separately
  // owned row projections are charged alongside those strings.
  let mut units = 2L * wire.length().to_int64() +
    2L * @publication.run_evidence_value_json(authoring).length().to_int64()
  for source in sources {
    guard @publication.publication_contract_wire_usage(source)
      is Some((_, nodes, _)) else {
      stop("LocalOriginalFileStorePreviewUnavailable")
    }
    source_nodes += nodes.to_int64()
    units += 2L *
      @publication.publication_contract_json(source).length().to_int64()
  }
  for effect in identities {
    units += @run_host.client_effect_local_identity_json(effect)
      .length()
      .to_int64() +
      71L
  }
  for member_index in 0..<count {
    guard @publication.effect_preview_row_count(identity, member_index)
      is Some(length) else {
      stop("LocalOriginalFileStorePreviewUnavailable")
    }
    rows += length.to_int64()
    for ordinal in 0..<length {
      guard @publication.effect_preview_row_correlation_wire(
          identity, member_index, ordinal,
        )
        is Some(target) &&
        @publication.effect_preview_row_intended_value_wire(
          identity, member_index, ordinal,
        )
        is Some(value) else {
        stop("LocalOriginalFileStorePreviewUnavailable")
      }
      units += target.length().to_int64() + value.length().to_int64() + 3L * 71L
    }
  }
  // The admitted Preview's ordered arrays alias the same row strings. The
  // per-member row-index map and the evidence carriers remain live as well.
  construction
  .prepare_body_result(
    @shape.collection_construction_extent({
      // Quote the new Preview fields and the Manifest/CapturedRun Some
      // carriers. The vectors, dependency inventory and captured body are
      // funded separately before their own constructors.
      records: 12L + 12L * members + 3L * rows + 2L * source_nodes,
      record_references: 65L + 37L * members + 5L * rows + 5L * source_nodes,
      record_words: 20L + 12L * members + 4L * rows + 3L * source_nodes,
      reference_arrays: 34L + 14L * members,
      reference_items: 28L * members + 16L * rows + 3L * source_nodes,
      scalar_arrays: 1L + members,
      scalar_items: 2L * members + rows,
      maps: members,
      map_entries: rows,
    })
    .bind(backing => {
      @execution.preparation_representation_cost({
        record_headers: backing.record_headers,
        reference_slots: backing.reference_slots,
        scalar_words: backing.scalar_words,
        owned_utf16_units: units,
        owned_wire_bytes: 0L,
      })
    })
    .bind(bytes => @execution.execution_capacity(bytes, bytes)),
  )
  .native_effect_proposal_with_cause(report)
}
