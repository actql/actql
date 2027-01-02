///|
pub(all) suberror NativeLocalEffectPreviewIssue {
  Stage(NativeLocalEffectPreviewStage, NativeLocalEffectProposalIssue?)
  ProposalUnavailable
  DependencyInventoryUnavailable
  DependencyReservationUnavailable
  DependencyWorkspaceUnavailable
  SourceDependenciesUnavailable
  EncodingUnavailable
  InstallationUnavailable
  LookupUnavailable
  ModelProvenanceUnavailable
  PlanUnavailable
  SnapshotUnavailable
  TargetUnavailable
  DependencyInventoryPreparation(@local.ClientInstalledManagedRunIssue)
}

///|
fn native_local_effect_preview_issue_code(
  issue : NativeLocalEffectPreviewIssue,
) -> String {
  match issue {
    Stage(_, _) => "LocalOriginalEffectPreviewUnavailable"
    ProposalUnavailable => "LocalOriginalEffectProposalsUnavailable"
    EncodingUnavailable => "LocalOriginalEffectPreviewEncodingUnavailable"
    InstallationUnavailable =>
      "LocalOriginalEffectPreviewInstallationUnavailable"
    LookupUnavailable => "LocalOriginalEffectPreviewLookupUnavailable"
    ModelProvenanceUnavailable =>
      "LocalOriginalEffectPreviewModelProvenanceUnavailable"
    PlanUnavailable => "LocalOriginalEffectPreviewPlanUnavailable"
    SnapshotUnavailable => "LocalOriginalEffectPreviewSnapshotUnavailable"
    TargetUnavailable => "LocalOriginalEffectPreviewTargetUnavailable"
    DependencyInventoryUnavailable =>
      "LocalOriginalEffectDependencyInventoryUnavailable"
    DependencyInventoryPreparation(cause) =>
      native_local_effect_dependency_inventory_detail(cause)
    DependencyReservationUnavailable =>
      "LocalOriginalEffectDependencyReservationUnavailable"
    DependencyWorkspaceUnavailable =>
      "LocalOriginalEffectDependencyWorkspaceUnavailable"
    SourceDependenciesUnavailable =>
      "LocalOriginalEffectSourceDependenciesUnavailable"
  }
}

///|
/// Project the final inventory preparation error using only closed labels.
/// Other preview failures do not borrow this diagnostic.
pub fn native_local_effect_dependency_inventory_detail(
  issue : @local.ClientInstalledManagedRunIssue,
) -> String {
  let cause = match issue {
    Ledger(issue) =>
      "Ledger(" +
      @local_driver.local_managed_resource_failure_cause(issue) +
      ")"
    Resource(Resource(issue)) =>
      "Resource(" +
      @local_driver.local_managed_resource_failure_cause(issue) +
      ")"
    Preparation(Resource(issue)) =>
      "Preparation(" +
      @local_driver.local_managed_resource_failure_cause(issue) +
      ")"
    SourceAcquisition(_) => "SourceAcquisition"
    SourceRoute(_) => "SourceRoute"
    SourceInputUnavailable(_, _) => "SourceInputUnavailable"
    ForeignOriginal => "ForeignOriginal"
    Unsupported => "Unsupported"
    AlreadyBound => "AlreadyBound"
    Retired => "Retired"
    CleanupPending => "CleanupPending"
    InsufficientCapacity => "InsufficientCapacity"
    Resource(_) => "Resource"
    Preparation(_) => "Preparation"
    ModelRead(_) => "ModelRead"
    ModelLayout(_) => "ModelLayout"
    Sequence(_) => "Sequence"
    SerializationPrefix(_) => "SerializationPrefix"
    MetadataCapacityUnavailable => "MetadataCapacityUnavailable"
    ComputeStartup(_) => "ComputeStartup"
    RuntimeFragmentWorkLimit(_, _) => "RuntimeFragmentWorkLimit"
    DependencyInventory(issue) =>
      "DependencyInventory(" +
      (match issue {
        InvalidLimits => "InvalidLimits"
        EntryLimit => "EntryLimit"
        ByteLimit => "ByteLimit"
        ReferenceLimit => "ReferenceLimit"
        DepthLimit => "DepthLimit"
        DuplicateIdentity => "DuplicateIdentity"
        MissingDependency => "MissingDependency"
        WrongDependencyKind => "WrongDependencyKind"
        DependencyCycle => "DependencyCycle"
        UnusedDependency => "UnusedDependency"
        InvalidBody => "InvalidBody"
      }) +
      ")"
  }
  "LocalOriginalEffectDependencyInventoryUnavailable:Managed(" + cause + ")"
}

///|
fn[T] fail_native_local_effect_preview(
  stage : NativeLocalEffectPreviewStage,
  cause~ : NativeLocalEffectProposalIssue? = None,
) -> T raise NativeLocalEffectPreviewIssue {
  raise NativeLocalEffectPreviewIssue::Stage(stage, cause)
}

///|
fn[T] Result::require_native_local_preview_proposal(
  self : Result[T, NativeLocalEffectProposalIssue],
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> T raise NativeLocalEffectPreviewIssue {
  match self {
    Ok(value) => value
    Err(issue) => {
      observe_native_effect_proposal_failure(issue)
      report(issue)
      raise NativeLocalEffectPreviewIssue::ProposalUnavailable
    }
  }
}

///|
/// Data borrowed from the same checked Plan, open file rows and retained targets.
priv struct NativeLocalEffectPreviewInputs {
  captured : @strategy.CapturedEffectRunDAG
  request : @host.ClientRequestIdentity
  capture_recipes : Array[Array[@execution.ExecutionCapacity]]
  lookup : @host.ClientKeyedLookupInput?
  targets : Array[NativeLocalFileEffectTarget]
  registered_targets : Array[NativeLocalRegisteredEffectPreviewTarget]?
}

///|
/// Bounded observations from the registered Effect's own target read.
/// Each row borrows the canonical identity and proposal of the checked request.
pub(all) struct NativeLocalRegisteredEffectPreviewTarget {
  commit_policy : @installed_effect.InstalledEffectCommitPolicy
  binding : String
  connection : String
  resource : String
  permissions : Array[String]
  capability : String
  footprint : String
  rows : FixedArray[NativeLocalRegisteredEffectPreviewRow]
}

///|
pub(all) struct NativeLocalRegisteredEffectPreviewRow {
  identity_wire : String
  proposal_wire : String
  before_wire : String?
  version_cid : String?
}

///|
priv enum NativeLocalEffectPreviewMemberTarget {
  FilePreviewTarget(
    LocalProjectMockWriteInstallation,
    Map[String, Json],
    Map[String, Json],
  )
  RegisteredPreviewTarget(NativeLocalRegisteredEffectPreviewTarget)
}

///|
// Caller DATA and the existing Core verifier children. The proposals retain
// the original captured pins; this adds no Source, Model, approval or cleanup
// authority and must retire before those original pins and capture operations.
pub(all) struct NativeLocalEffectPreview {
  _retained_observation : @publication.RunEvidenceValue
  _retained_invocation : @publication.PublicationContract
  _retained_models : Array[@publication.RunEvidenceValue]
  _retained_source_observations : Array[@publication.RunEvidenceValue]
  _retained_authoring : @publication.RunEvidenceValue
  _retained_sources : Array[@publication.PublicationContract]
  _retained_identities : Array[@host.ClientEffectLocalIdentity]
  inputs : @strategy.CapturedEffectPreviewInputs
  _retained_wire : String
  _retained_keys : Array[Array[@effect.EffectDispatchKey]]
  verifiers : Array[@strategy.CapturedEffectPlanVerifier]
  proofs : Array[@strategy.CapturedEffectPlanProof]
  _retained_captured_sources : Array[@publication.CapturedEffectSourceArtifact]
  _retained_local_sources : Array[
    @publication.CapturedLocalEffectSourceEvidence,
  ]
  priv destinations : Array[NativeLocalEffectMemberDestination]
  mut _retained_dependency_inventory : @publication.CapturedEffectDependencyInventory?
  mut _retained_dependency_geometry : @encode.EncodingConstructionGeometry?
}

///|
pub fn native_local_effect_preview_json(
  wire : String,
) -> Json raise NativeLocalEffectPreviewIssue {
  @json.parse(wire) catch {
    _ => raise NativeLocalEffectPreviewIssue::EncodingUnavailable
  }
}

///|
// Closed acceptance-only labels for the original generic Preview refusal.
// No configuration, request evidence or physical ownership is observed here.
pub(all) enum NativeLocalEffectPreviewStage {
  Selection
  DirectOwner
  DirectLimits
  ModelWork
  ModelObservation
  CaptureTuple
  Construction
  Growth
  InvocationScope
  CapturedInput
  CheckedHeader
  MemberDescriptor
  TargetMapping
}

///|
// File Preview borrows the original capture's bounded metadata workspace.
fn native_local_measured_effect_preview_workspace(
  warm : Array[@execution.ExecutionCapacity],
) -> @execution.ExecutionCapacity? {
  guard warm.length() == 6 else { return None }
  @execution.execution_capacity(
    0L,
    @execution.execution_capacity_execution_bytes(warm[0]) -
    @execution.execution_capacity_retained_bytes(warm[0]),
  )
}

///|
// Retain the completed Preview beside the imported originals before
// admission. The private constructor reuses its existing peak. The recovery
// document continues to have its own original recipe on the cold path.
pub fn native_local_measured_effect_preview_recipe(
  held : Array[@execution.ExecutionCapacity],
  warm : Array[@execution.ExecutionCapacity],
  preview : @execution.ExecutionCapacity,
) -> Array[@execution.ExecutionCapacity]? {
  guard held.length() == 6 &&
    native_local_measured_effect_preview_workspace(warm) is Some(frame) else {
    return None
  }
  let previous = @execution.execution_capacity_retained_bytes(held[0])
  let workspace = Int64::max(
    @execution.execution_capacity_execution_bytes(frame),
    @execution.execution_capacity_execution_bytes(held[0]) - previous,
  )
  let preview_r = @execution.execution_capacity_retained_bytes(preview)
  guard @execution.execution_capacity_execution_bytes(preview) - preview_r <=
    workspace &&
    @execution.checked_preparation_add_product(previous, preview_r, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(retained, workspace, 1L)
    is Some(execution) &&
    @execution.execution_capacity(retained, execution) is Some(fixed) else {
    return None
  }
  let selected = held.copy()
  selected[0] = fixed
  Some(selected)
}

///|
fn native_local_effect_preview_change(
  identity : Json,
  target_guard : Json,
  before : Json,
  proposal : Json?,
  pending : String,
  command~ : Bool = false,
) -> Json {
  let (after, intended_changes) : (Json, Json) = match (command, proposal) {
    (true, Some(value)) => ({ "state": "not_applicable" }, value)
    (false, Some(value)) => (value, value)
    (_, None) => ({ "state": "absent" }, { "state": "not_applicable" })
  }
  {
    "target_row_identity": identity,
    "target_guard": target_guard,
    "before": before,
    "after": after,
    "intended_changes": intended_changes,
    "row_preview_cid": Json::string(pending),
    "row_idempotency_key": Json::string(pending),
  }
}

///|
// Compare the same physical collection even when actors use different
// installation bindings, Mapping CIDs, aliases or write permissions. The
// declared path is structural, so a key containing "/" stays one component.
fn native_file_effect_footprint(
  selected : @row_file.NativeRelationFileSelection,
  primary_identity : Json,
  row_keys : Array[Json],
  digest : (Json) -> String raise NativeLocalEffectPreviewIssue,
) -> Json raise NativeLocalEffectPreviewIssue {
  guard selected.key_path is Some(key_path) else {
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  // Consume the funded selector array in place. Both existing rows and
  // Create use their physical key. An ordered tuple stays a JSON array.
  for index, key in row_keys {
    row_keys[index] = Json::string(digest(key))
  }
  let boundary = digest({
    "backend_kind": "json_file",
    "directory": Json(selected.directory),
    "name": Json(selected.name),
    "items_path": Json::array(selected.items_path.map(item => Json(item))),
  })
  let scheme = digest({
    "version": "actql-installed-row-effect-identity-scheme/0.1",
    "key_path": Json::array(key_path.map(item => Json(item))),
    "primary_identity": primary_identity,
  })
  {
    "kind": "exact_targets",
    "provider_namespace": "json_file",
    "provider_boundary_cid": Json(boundary),
    "resource_kind": Json(selected.resource),
    "resource_identity_scheme_cid": Json(scheme),
    "provider_object_identity_cids": Json::array(row_keys),
  }
}

///|
// The exact row digests stay live with the rest of the draft until encoding.
// The binding and Mapping still belong to the original capability evidence.
fn native_file_effect_footprint_backing(count : Int32) -> Int64? {
  let rows = count.to_int64()
  guard @execution.preparation_array_representation(1L, rows, false)
    is Some(vector) else {
    return None
  }
  // One JSON string per row and a new physical boundary CID. The scheme
  // replaces the existing scheme value and the resource text is borrowed.
  let strings = rows + 1L
  @execution.compose_preparation_representation([
    vector,
    {
      record_headers: 2L * strings,
      reference_slots: strings,
      scalar_words: strings,
      owned_utf16_units: 71L * strings,
      owned_wire_bytes: 0L,
    },
  ]).bind(@execution.preparation_representation_cost)
}

///|
// Build the Preview from the original captured Result and closed target reads.
// Original Source or Model evidence is supplied by the selected caller inside
// this Request frame, after the existing construction workspace is available.
fn build_native_local_effect_preview(
  original : NativeLocalEffectPreviewInputs,
  proposals : NativeLocalEffectProposals,
  materials : @host.ClientEffectRunMaterials,
  installations : Array[LocalProjectMockWriteInstallation],
  store_authority_cid : String,
  max_bytes : Int32,
  max_fields : Int32,
  observe : () -> (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    String?,
  ) raise Error,
  retain : (NativeLocalEffectPreview) -> Unit,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> NativeLocalEffectPreview raise Error {
  let {
    captured,
    request,
    capture_recipes,
    lookup,
    targets,
    registered_targets,
  } = original
  // Target/request construction has returned its own scratch and each read
  // child acknowledged close. Re-enter this SAME capture's original warm
  // workspace before any Preview/receipt constructors, never a new slot.
  let construction = proposals.construction.unwrap_or_else(() => {
    fail_native_local_effect_preview(Construction)
  })
  let policy = @host.client_standard_effect_computation_limits()
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  let warm_preview = if construction.funding is File(_) {
    guard capture_recipes.get(1) is Some(warm) else {
      let issue = NativeLocalEffectProposalIssue::Managed(InsufficientCapacity)
      report(issue)
      fail_native_local_effect_preview(Growth, cause=Some(issue))
    }
    Some(warm)
  } else {
    None
  }
  // Draft rows, encoding, semantic authoring and dispatch each fund their
  // own construction below. A maximum-sized returned document does not
  // coexist with those constructors.
  let staged = match warm_preview {
    Some(warm) =>
      construction.prepare_body_result(
        native_local_measured_effect_preview_workspace(warm),
      )
    None => construction.rebase(construction.recipe)
  }
  match staged {
    Ok(_) => ()
    Err(issue) => {
      report(issue)
      fail_native_local_effect_preview(Growth, cause=Some(issue))
    }
  }
  let codec = policy.program.checking.compilation.artifacts
  let max_work = policy.effects.max_work
  let encode_with_usage = fn(
    value : Json,
  ) -> (String, Int32, Int32, Int32) raise NativeLocalEffectPreviewIssue {
    let original = @canonical.from_json(
      value,
      max_nodes,
      max_depth,
      max_bytes,
      data_keys=true,
    ) catch {
      _ => raise NativeLocalEffectPreviewIssue::EncodingUnavailable
    }
    @canonical.stringify_value_with_usage(
      original, max_bytes, max_nodes, max_depth,
    ) catch {
      _ => raise NativeLocalEffectPreviewIssue::EncodingUnavailable
    }
  }
  let encode = fn(value) raise NativeLocalEffectPreviewIssue {
    encode_with_usage(value).0
  }
  let digest = fn(value : Json) -> String raise NativeLocalEffectPreviewIssue {
    "sha256:" +
    @sha.text_hex(encode(value)).unwrap_or_else(() => {
      raise NativeLocalEffectPreviewIssue::EncodingUnavailable
    })
  }
  let (observation, invocation, models, source_observations, task_cid) = observe()
  guard proposals.publication_context
    is Some((original_observation, original_invocation, retention)) &&
    physical_equal(original_observation, observation) &&
    physical_equal(original_invocation, invocation) &&
    @host.prepared_client_effect_request_scope(materials.prepared, request)
    is Ok(scope) else {
    fail_native_local_effect_preview(InvocationScope)
  }
  let definition_cid = @host.prepared_client_effect_computation_definition_cid(
    materials.prepared,
  )
  let authoring_wire = encode({
    "version": "actql-authoring-context/0.1",
    "program_definition_cid": Json::string(definition_cid),
    "annotations": [],
  })
  let authoring = @publication.seal_run_evidence_value(
    "authoring_context", authoring_wire, max_bytes, max_nodes, max_depth,
  ).unwrap_or_else(() => {
    raise NativeLocalEffectPreviewIssue::EncodingUnavailable
  })
  let authoring_cid = @publication.run_evidence_value_identity(authoring)
  let run_cid = @publication.publication_contract_identity(
    materials.run_definition,
  )
  let checked_preview = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(materials.prepared),
  )
  construction
  .prepare_body_result(
    @execution.preparation_representation_cost(
      native_effect_member_destination_construction(proposals.members.length()),
    ).bind(bytes => @execution.execution_capacity(bytes, bytes)),
  )
  .require_native_local_preview_proposal(report)
  let destinations = Array(capacity=proposals.members.length())
  // Result width is a per-member limit. The static inventory spends the
  // checked selector and change fields across the entire Effect Set.
  let mut plan_fields = 0L
  let (
    draft,
    draft_bytes,
    draft_nodes,
    draft_depth,
    sources,
    identities,
    row_count,
  ) = {
    let mut draft_row_bytes = 0L
    let model_cids : Array[String] = []
    let response_cids : Array[String] = []
    for original in models {
      guard native_local_effect_preview_json(
          @publication.run_evidence_value_json(original),
        )
        is Object(fields) &&
        task_cid is Some(_) &&
        effect_preview_text(fields, "model_task_contract_cid") == task_cid &&
        effect_preview_text(fields, "structured_response_artifact_cid")
        is Some(response) else {
        raise NativeLocalEffectPreviewIssue::ModelProvenanceUnavailable
      }
      model_cids.push(@publication.run_evidence_value_identity(original))
      if !response_cids.contains(response) {
        response_cids.push(response)
      }
    }
    model_cids.sort()
    response_cids.sort()
    let barriers = if lookup is Some(lookup) {
      match @host.client_keyed_preview_provenance(lookup, retention) {
        Some(NativeLookupEvidence(evidence)) => [Json::string(evidence)]
        Some(GenericBarrierObservation(barrier, observation)) =>
          [Json::string(barrier), Json::string(observation)]
        None => raise NativeLocalEffectPreviewIssue::LookupUnavailable
      }
    } else {
      []
    }
    let effects : Array[Json] = []
    let sources : Array[@publication.PublicationContract] = []
    let identities : Array[@host.ClientEffectLocalIdentity] = []
    let pending = "sha256:" + "0".repeat(64)
    let mut target_index = 0
    let mut row_count = 0
    for index, entry in proposals.members {
      let input = @strategy.captured_effect_input_at(proposals.inputs, index).unwrap_or_else(() => {
          fail_native_local_effect_preview(CapturedInput)
        },
      )
      let stage = @strategy.captured_effect_input_stage(input)
      let header = @syntax.effect_header_at(checked_preview, index).unwrap_or_else(() => {
          fail_native_local_effect_preview(CheckedHeader)
        },
      )
      let descriptor = @host.client_effect_member_descriptor(
        materials.prepared,
        stage,
        @syntax.effect_header_id(header),
        max_work,
      ).unwrap_or_else(() => fail_native_local_effect_preview(MemberDescriptor))
      let deleting = descriptor.2 == "delete"
      let creating = descriptor.2 == "create"
      let upserting = descriptor.2 == "upsert"
      let command = descriptor.2 == "command"
      guard descriptor.0 == index &&
        descriptor.6 is Some(result_name) &&
        entry._retained_artifact is Some(artifact) else {
        fail_native_local_effect_preview(TargetMapping)
      }
      let (target, destination, permissions) = match registered_targets {
        Some(originals) => {
          guard (
              creating ||
              deleting ||
              upserting ||
              command ||
              descriptor.2 == "update"
            ) &&
            originals.get(index) is Some(selected) &&
            selected.rows.length() == entry.rows.length() else {
            fail_native_local_effect_preview(TargetMapping)
          }
          (
            RegisteredPreviewTarget(selected),
            RegisteredDestination(
              selected.binding,
              selected.connection,
              selected.resource,
              selected.commit_policy,
            ),
            Json::array(selected.permissions.map(value => Json::string(value))),
          )
        }
        None => {
          guard select_native_local_file_effect_installation(
              installations,
              descriptor.2,
              descriptor.3,
              descriptor.4,
              descriptor.5,
            )
            is Some(selected) &&
            native_local_effect_preview_json(selected.owner.1) is Object(owner) &&
            native_local_effect_preview_json(selected.write.mapping.body)
            is Object(mapping) &&
            mapping.get("required_permissions") is Some(permissions) else {
            fail_native_local_effect_preview(TargetMapping)
          }
          (
            FilePreviewTarget(selected, owner, mapping),
            FileDestination(selected),
            permissions,
          )
        }
      }
      let selected_member : NativeLocalEffectMemberDestination = {
        header,
        destination,
      }
      destinations.push(selected_member)
      let binding = selected_member.binding()
      let source = @host.issue_client_effect_local_source_artifact(
          materials,
          proposals.inputs,
          index,
          artifact,
          invocation,
          @host.client_effect_local_result_retention(artifact),
          binding,
          store_authority_cid,
          max_bytes,
          max_nodes,
          max_depth,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::PreviewSource(issue))
        .require_native_local_preview_proposal(report)
      sources.push(source)
      let identity = @host.issue_source_free_client_effect_local_identity(
          materials.prepared,
          proposals.inputs,
          index,
          artifact,
          max_work,
          max_bytes,
          max_nodes,
          max_depth,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::PreviewIdentity(issue))
        .require_native_local_preview_proposal(report)
      identities.push(identity)
      // Both growing per-member vectors remain live through their digest
      // and member construction. Keep their backing with all earlier rows.
      guard @execution.preparation_array_representation(
          2L,
          2L * entry.rows.length().to_int64(),
          true,
        )
        .bind(@execution.preparation_representation_cost)
        .bind(bytes => {
          @execution.checked_preparation_add_product(draft_row_bytes, bytes, 1L)
        })
        is Some(retained) else {
        report(Managed(InsufficientCapacity))
        raise NativeLocalEffectPreviewIssue::TargetUnavailable
      }
      draft_row_bytes = retained
      construction
      .prepare_body_result(@execution.execution_capacity(0L, draft_row_bytes))
      .require_native_local_preview_proposal(report)
      let (changes, capability, footprint) = match target {
        RegisteredPreviewTarget(selected) => {
          let changes : Array[Json] = []
          for row in selected.rows {
            draft_row_bytes = construction.fund_preview_target_row(
              row.identity_wire,
              draft_row_bytes,
              report,
            )
            draft_row_bytes = construction.fund_preview_target_row(
              row.proposal_wire,
              draft_row_bytes,
              report,
            )
            let row_identity = native_local_effect_preview_json(
              row.identity_wire,
            )
            let proposal = if deleting {
              None
            } else {
              Some(native_local_effect_preview_json(row.proposal_wire))
            }
            let (before, target_guard) : (Json, Json) = match
              (row.before_wire, row.version_cid) {
              (None, None) if command =>
                ({ "state": "not_applicable" }, { "state": "not_applicable" })
              (None, None) if creating || upserting =>
                ({ "state": "absent" }, { "state": "not_applicable" })
              (Some(wire), Some(version)) if !creating => {
                draft_row_bytes = construction.fund_preview_target_row(
                  wire, draft_row_bytes, report,
                )
                (
                  {
                    "state": "present",
                    "value": native_local_effect_preview_json(wire),
                  },
                  { "state": "version", "version_cid": Json::string(version) },
                )
              }
              _ => raise NativeLocalEffectPreviewIssue::TargetUnavailable
            }
            changes.push(
              native_local_effect_preview_change(
                row_identity,
                target_guard,
                before,
                proposal,
                pending,
                command~,
              ),
            )
          }
          draft_row_bytes = construction.fund_preview_target_row(
            selected.footprint,
            draft_row_bytes,
            report,
          )
          (
            changes,
            selected.capability,
            native_local_effect_preview_json(selected.footprint),
          )
        }
        FilePreviewTarget(selected, owner, mapping) => {
          guard selected.target_row() is Some(row_binding) &&
            mapping.get("primary_identity") is Some(primary_identity) else {
            raise NativeLocalEffectPreviewIssue::TargetUnavailable
          }
          guard native_file_effect_footprint_backing(entry.rows.length())
            is Some(backing) &&
            @execution.checked_preparation_add_product(
              draft_row_bytes, backing, 1L,
            )
            is Some(retained) else {
            report(Managed(InsufficientCapacity))
            raise NativeLocalEffectPreviewIssue::TargetUnavailable
          }
          draft_row_bytes = retained
          construction
          .prepare_body_result(
            @execution.execution_capacity(0L, draft_row_bytes),
          )
          .require_native_local_preview_proposal(report)
          let row_keys : Array[Json] = Array(capacity=entry.rows.length())
          let (changes, requests) = if creating {
            let (changes, requests, retained) = construction.prepare_file_create_preview(
              selected.codec,
              entry.rows,
              row_keys,
              {
                run_definition_cid: run_cid,
                installation_cid: selected.binding,
                effect_identity_cid: @host.client_effect_local_identity_cid(
                  identity,
                ),
                mapping_cid: descriptor.5,
              },
              pending,
              { max_wire_bytes: max_bytes, max_nodes, max_depth, },
              draft_row_bytes,
              report,
            )
            draft_row_bytes = retained
            (changes, requests)
          } else {
            let changes : Array[Json] = []
            let requests : Array[Json] = []
            for _ in 0..<entry.rows.length() {
              guard targets.get(target_index) is Some(target) &&
                target.prepared_request() is Some((request_wire, request_cid)) else {
                raise NativeLocalEffectPreviewIssue::TargetUnavailable
              }
              draft_row_bytes = construction.fund_preview_target_row(
                request_wire, draft_row_bytes, report,
              )
              guard native_local_effect_preview_json(request_wire)
                is Object(request) &&
                request.get("target") is Some(target_value) &&
                (!upserting || target_value is Array(_)) &&
                effect_preview_text(request, "binding") ==
                Some(selected.binding) &&
                effect_preview_text(request, "mapping") == Some(descriptor.5) else {
                raise NativeLocalEffectPreviewIssue::TargetUnavailable
              }
              let (before, target_guard, fields) : (Json, Json, Int32) = match
                (request.get("before"), effect_preview_text(request, "version")) {
                (Some(before), Some(version)) if !version.is_empty() =>
                  (
                    { "state": "present", "value": before },
                    { "state": "version", "version_cid": Json::string(version) },
                    5,
                  )
                (None, None) if upserting &&
                  target_value is Array(_) &&
                  request.get("version") is None =>
                  ({ "state": "absent" }, { "state": "not_applicable" }, 3)
                _ => raise NativeLocalEffectPreviewIssue::TargetUnavailable
              }
              let value = match request.get("value") {
                None if deleting && request.length() == fields => Json::null()
                Some(value) if !deleting &&
                  request.length() == fields + 1 &&
                  value is Object(_) => value
                _ => raise NativeLocalEffectPreviewIssue::TargetUnavailable
              }
              target_index += 1
              requests.push(Json::string(request_cid))
              row_keys.push(target_value)
              let proposal : Json? = if deleting {
                None
              } else {
                Some({ "state": "present", "value": value })
              }
              changes.push(
                native_local_effect_preview_change(
                  target_value, target_guard, before, proposal, pending,
                ),
              )
            }
            (changes, requests)
          }
          // Wire projection of the existing installed row-driver contract: the
          // selected implementation is single-serial without provider idempotency.
          // This identity is not an Account decision, claim or send permission.
          let registration = effect_preview_text(
            owner, "connector_registration",
          ).unwrap_or_else(() => {
            raise NativeLocalEffectPreviewIssue::InstallationUnavailable
          })
          guard effect_preview_text(owner, "connector_revision")
            is Some(revision) &&
            effect_preview_text(owner, "runtime_bundle_cid") is Some(runtime) &&
            effect_preview_text(owner, "connection") is Some(connection) else {
            raise NativeLocalEffectPreviewIssue::InstallationUnavailable
          }
          let capability = digest(
            @installed_effect.installed_row_effect_capability_value(
              registration,
              revision,
              runtime,
              selected.binding,
              connection,
              selected.write.mapping.resource,
              descriptor.5,
              descriptor.2,
              requests,
            ),
          )
          let footprint = native_file_effect_footprint(
            row_binding._retained_selection,
            primary_identity,
            row_keys,
            digest,
          )
          (changes, capability, footprint)
        }
      }
      if changes.length() > max_nodes - row_count {
        raise NativeLocalEffectPreviewIssue::TargetUnavailable
      }
      row_count += changes.length()
      let body : Map[String, Json] = {
        "effect_id": Json::string(descriptor.1),
        "effect_kind": Json::string(descriptor.2),
        "target": Json::string(descriptor.3),
        "effect_identity_cid": Json::string(
          @host.client_effect_local_identity_cid(identity),
        ),
        "source_result": Json::string(result_name),
        "result_artifact_cid": Json::string(
          @host.client_effect_local_result_artifact_cid(artifact),
        ),
        // The Command contract selects exact scope and payload. The
        // sealed Preview records a targeted operation without a row diff.
        "preview_strength": if command {
          Json("targeted")
        } else {
          Json("full_diff")
        },
        "source_binding_cid": Json::string(binding),
        "capability_evidence_cid": Json::string(capability),
        "authority_scope_cid": Json::string(
          @scope.logical_request_scope_authority(scope),
        ),
        "required_permissions": permissions,
        "on_item_failure": Json::string(descriptor.7),
        "write_footprint": footprint,
        "count": Json::number(changes.length().to_double()),
        "max_items": Json::number(changes.length().to_double()),
        "changes": Json::array(changes),
        "row_order": [],
        "effect_member_preview_cid": Json::string(pending),
        "executed": false,
      }
      if command {
        body["contract"] = Json(descriptor.4)
        body["resolved_command_contract_cid"] = Json(descriptor.5)
      } else {
        body["mapping"] = Json(descriptor.4)
        body["resolved_mapping_contract_cid"] = Json(descriptor.5)
        body["approval"] = Json("required")
        let rules = @stage_results.effect_static_candidate_mapping_rules(
          @checked.effect_program_static_effects(
            @host.prepared_client_effect_computation_candidate(
              materials.prepared,
            ),
          ),
        )
        let terminal = @stage_results.effect_plan_terminal_for_member(
          rules, index, max_fields, max_work,
        ).unwrap_or_else(() => {
          raise NativeLocalEffectPreviewIssue::PlanUnavailable
        })
        if terminal is Some(terminal) {
          plan_fields += @stage_results.effect_plan_terminal_field_count(
            terminal,
          ).to_int64()
          guard plan_fields <= 2147483647L else {
            raise NativeLocalEffectPreviewIssue::PlanUnavailable
          }
          let cid = @stage_results.effect_plan_pipeline_cid(
            terminal, max_bytes, max_nodes, max_depth,
          ) catch {
            _ => raise NativeLocalEffectPreviewIssue::PlanUnavailable
          }
          body["effect_plan_logical_cid"] = Json::string(cid)
        }
      }
      effects.push(Json::object(body))
    }
    if target_index != targets.length() {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    let draft_json : Json = {
      "version": "actql-effect-preview/0.1",
      "sensitivity": "private",
      "retention_class": "authority-evidence",
      "encryption_required": true,
      "program_semantics_cid": Json::string(
        @host.prepared_client_effect_computation_semantics_cid(
          materials.prepared,
        ),
      ),
      "program_definition_cid": Json::string(definition_cid),
      "invocation_cid": Json::string(
        @publication.publication_contract_identity(invocation),
      ),
      "run_identity_cid": Json::string(run_cid),
      "compiled_plan_cid": Json::string(
        @publication.publication_contract_identity(
          @host.client_effect_compilation_compiled_plan(materials.compilation),
        ),
      ),
      "check_environment_cid": Json::string(
        @host.prepared_client_effect_computation_environment_cid(
          materials.prepared,
        ),
      ),
      "authoring_context": native_local_effect_preview_json(
        @publication.run_evidence_value_json(authoring),
      ),
      "barrier_provenance_cids": Json::array(barriers),
      "model_derived": Json::boolean(task_cid is Some(_)),
      "model_task_contract_cids": Json::array(
        match task_cid {
          Some(task) => [Json::string(task)]
          None => []
        },
      ),
      "model_invocation_evidence_cids": Json::array(
        model_cids.map(cid => Json::string(cid)),
      ),
      "model_response_artifact_cids": Json::array(
        response_cids.map(cid => Json::string(cid)),
      ),
      "effects": Json::array(effects),
      "executed": false,
      "effect_preview_cid": Json::string(pending),
    }
    construction.fund_preview_draft_encoding(
      draft_json, draft_row_bytes, max_bytes, max_nodes, max_depth, report,
    )
    let (draft, draft_bytes, draft_nodes, draft_depth) = encode_with_usage(
      draft_json,
    )
    (
      draft, draft_bytes, draft_nodes, draft_depth, sources, identities, row_count,
    )
  }
  // Member/row/digest placeholders use the same 71 ASCII units as their
  // issued CIDs. The emitted shape adds only row_order strings to this
  // draft; row_count includes both authored inserts and observed targets.
  construction
  .prepare_body_result(
    @publication.effect_preview_semantic_authoring_construction_inventory(
      draft_bytes, draft_nodes, draft_depth, row_count, max_bytes, max_nodes,
    ).bind(inventory => {
      @execution.preparation_representation_cost({
        // The authored and later completion carriers stay paid here.
        record_headers: inventory.record_headers + 5L,
        reference_slots: inventory.reference_slots + 7L,
        scalar_words: inventory.scalar_words + 9L,
        owned_utf16_units: inventory.owned_utf16_units +
        draft.length().to_int64(),
        owned_wire_bytes: inventory.owned_wire_bytes,
      }).bind(bytes => @execution.execution_capacity(0L, bytes))
    }),
  )
  .require_native_local_preview_proposal(report)
  let authored = @publication.prepare_authored_effect_preview(
      draft, run_cid, authoring_cid, max_bytes, max_nodes, max_depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PreviewBody(issue))
    .require_native_local_preview_proposal(report)
  let identity = @publication.authored_effect_preview_identity(authored)
  let (_, _, correlation_depth) = @effect.effect_dispatch_key_codec_limits()
  construction
  .prepare_body_result(
    native_local_effect_key_scan_capacity(correlation_depth).bind(layout => {
      @execution.execution_capacity(0L, layout.0)
    }),
  )
  .require_native_local_preview_proposal(report)
  let capacity = @local.installed_effect_preview_dispatch_capacity(identity)
    .map_err(issue => {
      match issue {
        CapacityExceeded =>
          NativeLocalEffectProposalIssue::Managed(InsufficientCapacity)
        _ => NativeLocalEffectProposalIssue::PreviewDispatch(issue)
      }
    })
    .require_native_local_preview_proposal(report)
  construction
  .prepare_body_result(Some(capacity))
  .require_native_local_preview_proposal(report)
  let dispatch = @local.prepare_installed_effect_preview_dispatch_keys(
      identity, scope,
    )
    .map_err(issue => {
      match issue {
        Identity(cause) =>
          NativeLocalEffectProposalIssue::PreviewDispatch(cause)
        CapacityExceeded =>
          NativeLocalEffectProposalIssue::Managed(InsufficientCapacity)
      }
    })
    .require_native_local_preview_proposal(report)
  let prepared = @local.prepare_installed_effect_preview_dispatch_completion(
      authored, dispatch,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PreviewBody(issue))
    .require_native_local_preview_proposal(report)
  let usage = @publication.prepared_effect_preview_dispatch_usage(prepared)
  if warm_preview is Some(warm) {
    let (bytes, nodes, depth) = usage
    guard @local.installed_physical_write_preview_capacity(bytes, nodes, depth)
      is Some(document) &&
      native_local_measured_effect_preview_recipe(
        construction.recipe,
        warm,
        document,
      )
      is Some(recipe) else {
      let issue = NativeLocalEffectProposalIssue::Managed(InsufficientCapacity)
      report(issue)
      fail_native_local_effect_preview(Growth, cause=Some(issue))
    }
    construction.rebase(recipe).require_native_local_preview_proposal(report)
  }
  construction
  .prepare_body_result(
    @local.installed_effect_preview_completion_capacity(usage, dispatch),
  )
  .require_native_local_preview_proposal(report)
  let (completed, completed_identity) = @publication.admit_prepared_effect_preview_dispatch(
      prepared,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PreviewBody(issue))
    .require_native_local_preview_proposal(report)
  let keys = @local.confirm_installed_effect_preview_dispatch_keys(
      completed_identity, dispatch,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PreviewKeys(issue))
    .require_native_local_preview_proposal(report)
  let preview = match
    @host.bind_admitted_captured_client_effect_preview(
      materials,
      captured,
      proposals.inputs,
      invocation,
      @strategy.captured_effect_input_stage(
        @strategy.captured_effect_input_at(proposals.inputs, 0).unwrap(),
      ),
      completed_identity,
      authoring_cid,
      identities,
      max_work,
      {
        max_work,
        max_fields: plan_fields.to_int(),
        max_bytes,
        max_nodes,
        max_depth,
      },
    ) {
    Ok(preview) => preview
    Err(Footprint(OverlappingTarget | UnprovenIndependence)) =>
      raise NativeLocalFileEffectTargetIssue::RejectedTarget
    Err(Footprint(CapacityExceeded)) =>
      raise NativeLocalFileEffectTargetIssue::Managed(Ledger(ExecutionLimit))
    Err(issue) => {
      report(NativeLocalEffectProposalIssue::PreviewBinding(issue))
      raise NativeLocalEffectPreviewIssue::ProposalUnavailable
    }
  }
  // Keep the eventual geometry and destination array on this Preview record.
  construction
  .prepare_body_result(
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 3L,
      scalar_words: 2L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).bind(bytes => @execution.execution_capacity(bytes, bytes)),
  )
  .require_native_local_preview_proposal(report)
  let held : NativeLocalEffectPreview = {
    _retained_observation: observation,
    _retained_invocation: invocation,
    _retained_models: models,
    _retained_source_observations: source_observations,
    _retained_authoring: authoring,
    _retained_sources: sources,
    _retained_identities: identities,
    inputs: preview,
    _retained_wire: completed,
    _retained_keys: keys,
    verifiers: [],
    proofs: [],
    _retained_captured_sources: [],
    _retained_local_sources: [],
    destinations,
    _retained_dependency_inventory: None,
    _retained_dependency_geometry: None,
  }
  // Retain before the verifier or the enclosing original-current callback
  // can fail. Its borrowed pins remain owned by the same proposals record.
  retain(held)
  for index, entry in proposals.members {
    if @publication.effect_preview_member_kind(completed_identity, index) ==
      Some("create") {
      // Common validates CREATE content and occurrence IDs in Preview.
      // The verifier below belongs to version-guarded Effect terminals.
      continue
    }
    let verifier = @strategy.prepare_captured_effect_plan_verifier(
        held.inputs,
        index,
        max_fields,
        max_work,
        published_target=@strategy.captured_effect_proposal_original_command_target(
          entry.plan,
        ),
      )
      .map_err(issue => NativeLocalEffectProposalIssue::PreviewPlan(issue))
      .require_native_local_preview_proposal(report)
    held.verifiers.push(verifier)
    guard entry._retained_artifact is Some(artifact) &&
      entry._retained_dependency is Some(capture) &&
      @host.client_effect_dependency_capture_relation_rows(
        capture,
        artifact,
        max_bytes,
        codec.nodes,
        codec.depth,
      )
      is Some(rows) else {
      raise NativeLocalEffectPreviewIssue::SnapshotUnavailable
    }
    for row_index in 0..<@canonical.array_count(rows) {
      let row = @canonical.array_at(rows, row_index).unwrap()
      @strategy.check_captured_effect_plan_row(
        verifier, row, row_index, max_fields, max_work, max_bytes, max_nodes, max_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::PreviewPlan(issue))
      .require_native_local_preview_proposal(report)
      |> ignore
    }
    held.proofs.push(
      @strategy.finish_captured_effect_plan_verifier(verifier)
      .map_err(issue => NativeLocalEffectProposalIssue::PreviewPlan(issue))
      .require_native_local_preview_proposal(report),
    )
  }
  held
}

///|
fn NativeLocalEffectCaptureConstruction::fund_create_row_inventory(
  self : Self,
  rows : Array[(String, String)],
  limits : @checkpoint.WireLimits,
  prior : Int64,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (Array[(Int32, String)], Int64) raise NativeLocalEffectPreviewIssue {
  let count = rows.length()
  if count == 0 || count > limits.max_nodes {
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  guard native_local_effect_key_scan_capacity(limits.max_depth)
    is Some((scan, _)) else {
    report(Managed(InsufficientCapacity))
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  self
  .prepare_body_result(@execution.execution_capacity(0L, scan))
  .require_native_local_preview_proposal(report)
  let mut remaining = limits.max_wire_bytes
  let mut largest = 128
  let mut largest_keys = 0
  let mut largest_key = 0
  for (selector, wire) in rows {
    guard selector == "null" &&
      @source.preflight_json_source_with_key_extent(wire, {
        max_input_bytes: remaining,
        max_nodes: limits.max_nodes,
        max_depth: limits.max_depth,
      })
      is Some((geometry, keys, key)) else {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    }
    remaining -= geometry.input_bytes
    largest = Int32::max(largest, geometry.input_bytes)
    largest_keys = Int32::max(largest_keys, keys)
    largest_key = Int32::max(largest_key, key)
  }
  let nodes = Int32::min(limits.max_nodes, largest + 2)
  let depth = Int32::min(limits.max_depth, nodes)
  guard @local.installed_effect_normalized_dependency_capacity_with_key_extent(
      largest, nodes, depth, largest_keys, largest_key,
    )
    is Some(codec) &&
    @encode.hash_writer_construction_inventory(nodes, depth) is Some(hash) &&
    @execution.preparation_representation_cost({
      // Source wires, sortable digest/index pairs, occurrence wire pairs,
      // and the returned draft and request vectors share a live prefix.
      record_headers: hash.record_headers + 24L + 12L * count.to_int64(),
      reference_slots: hash.reference_slots + 64L + 30L * count.to_int64(),
      scalar_words: hash.scalar_words + 16L + 8L * count.to_int64(),
      owned_utf16_units: hash.owned_utf16_units + 320L * count.to_int64(),
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(control) &&
    @execution.checked_preparation_add_product(prior, control, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      @execution.execution_capacity_execution_bytes(codec),
      1L,
    )
    is Some(peak) else {
    report(Managed(InsufficientCapacity))
    raise NativeLocalEffectPreviewIssue::TargetUnavailable
  }
  self
  .prepare_body_result(@execution.execution_capacity(0L, peak))
  .require_native_local_preview_proposal(report)
  let inventory = @publication.derive_effect_create_row_inventory(
      rows.map(row => row.1),
      count,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PreviewBody(issue))
    .require_native_local_preview_proposal(report)
  (inventory, retained)
}

///|
// Common assigns an occurrence to each original proposed value, including
// repeated values. Only the physical request uses the derived storage key.
fn NativeLocalEffectCaptureConstruction::prepare_file_create_preview(
  self : Self,
  codec : @installed_effect.InstalledFileEffectCodec,
  rows : Array[(String, String)],
  row_keys : Array[Json],
  create_identity : @installed_effect.InstalledFileEffectCreateIdentity,
  pending : String,
  limits : @checkpoint.WireLimits,
  prior : Int64,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (Array[Json], Array[Json], Int64) raise NativeLocalEffectPreviewIssue {
  let (inventory, retained) = self.fund_create_row_inventory(
    rows, limits, prior, report,
  )
  let changes : Array[Json] = []
  let requests : Array[Json] = []
  let mut retained = retained
  for (index, correlation_wire) in inventory {
    let wire = rows[index].1
    retained = self.fund_preview_target_row(wire, retained, report)
    let request = native_file_effect_request_json_capacity(
      "",
      wire,
      "",
      create_identity.installation_cid,
      create_identity.mapping_cid,
      "",
    )
    self
    .prepare_body_result(
      request.bind(capacity => {
        @execution.checked_preparation_add_product(
          retained,
          @execution.execution_capacity_execution_bytes(capacity),
          1L,
        ).bind(peak => @execution.execution_capacity(0L, peak))
      }),
    )
    .require_native_local_preview_proposal(report)
    let { change, request_cid, storage_key, } = (codec.create_preview)(
      native_local_effect_preview_json(wire),
      native_local_effect_preview_json(correlation_wire),
      create_identity,
      pending,
      limits,
    ).unwrap_or_else(() => {
      raise NativeLocalEffectPreviewIssue::TargetUnavailable
    })
    changes.push(change)
    requests.push(Json::string(request_cid))
    // The create correlation is a logical receipt identity. Compare the
    // allocated physical key with the same selectors as update and delete.
    row_keys.push(Json::string(storage_key))
  }
  (changes, requests, retained)
}

///|
// Keep the actual Native @json.parse route. The closed producer's original
// request limits also bound this size-only scan, which returns no grammar
// tree or authority. Both phases use the same capture reservation.
pub fn NativeLocalEffectCaptureConstruction::fund_preview_target_row(
  self : Self,
  wire : String,
  prior : Int64,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Int64 raise NativeLocalEffectPreviewIssue {
  let preflight = @source.json_source_preflight_control_extent()
  self
  .prepare_body_result(
    @execution.preparation_representation_cost({
      record_headers: preflight.record_headers,
      reference_slots: preflight.reference_slots,
      scalar_words: preflight.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    .bind(bytes => @execution.checked_preparation_add_product(prior, bytes, 1L))
    .bind(bytes => @execution.execution_capacity(0L, bytes)),
  )
  .require_native_local_preview_proposal(report)
  let geometry = native_local_effect_preview_target_geometry(wire)
  let capacity = native_local_effect_preview_target_row_capacity(geometry)
  let result = match capacity {
    Some((retained, workspace)) =>
      @execution.checked_preparation_add_product(prior, retained, 1L).bind(held => {
        @execution.checked_preparation_add_product(held, workspace, 1L).map(peak => {
          (held, peak)
        })
      })
    None => None
  }
  self
  .prepare_body_result(
    result.bind(value => @execution.execution_capacity(0L, value.1)),
  )
  .require_native_local_preview_proposal(report)
  result.unwrap().0
}

///|
pub fn native_local_effect_preview_target_geometry(
  wire : String,
) -> @source.JsonSourceGeometry raise NativeLocalEffectPreviewIssue {
  let cursor = @source.start_json_source_preflight(
    wire,
    {
      max_input_bytes: local_project_mock_relation_wire_bytes,
      max_nodes: local_project_mock_relation_wire_nodes,
      max_depth: local_project_mock_relation_wire_depth,
    },
    data_keys=true,
  ).unwrap_or_else(() => {
    raise NativeLocalEffectPreviewIssue::EncodingUnavailable
  })
  defer @source.cancel_json_source_preflight(cursor)
  while true {
    match @source.advance_json_source_preflight(cursor, 4096) {
      Ok(@source.JsonSourceReady(value, ..)) => break value
      Ok(@source.JsonSourceContinue(..)) => ()
      _ => raise NativeLocalEffectPreviewIssue::EncodingUnavailable
    }
  } nobreak {
    raise NativeLocalEffectPreviewIssue::EncodingUnavailable
  }
}

///|
// Native Json retains Map and Array backing. A row adds five objects and
// fifteen fields (row, guard, three presence alternatives) and one request
// CID entry. The parsed request's whole tree bounds the retained subtrees.
// One lexical token, including the pinned 800-byte decimal fallback, is
// temporary. Its scratch coexists with every preceding row prefix.
pub fn native_local_effect_preview_target_row_capacity(
  geometry : @source.JsonSourceGeometry,
) -> (Int64, Int64)? {
  let nodes = geometry.node_upper.to_int64()
  let fields = geometry.fields.to_int64()
  let depth = geometry.depth_upper.to_int64()
  let text = geometry.input_utf16_units.to_int64()
  guard @shape.collection_construction_extent({
      records: nodes + geometry.quoted_tokens.to_int64() + 20L,
      record_references: 2L * nodes + 24L,
      record_words: 3L * nodes + 20L,
      reference_arrays: geometry.arrays.to_int64(),
      reference_items: Int64::max(0L, nodes - fields - 1L),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: geometry.objects.to_int64() + 5L,
      map_entries: fields + 15L,
    })
    is Some(tree) &&
    @execution.preparation_representation_cost({
      record_headers: tree.record_headers,
      reference_slots: tree.reference_slots,
      scalar_words: tree.scalar_words,
      owned_utf16_units: text,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      // One Native parser context, lexer result and views, string builder
      // controls, active property/array tokens and failed token controls.
      record_headers: 16L + 2L * depth,
      reference_slots: 22L + 3L * depth,
      scalar_words: 32L + 4L * depth,
      owned_utf16_units: 16L + 4L * text,
      owned_wire_bytes: 800L,
    })
    is Some(workspace) else {
    return None
  }
  Some((retained, workspace))
}

///|
// Counts the input seen by the existing from_json converter. Repeated edges
// are visited again: the same value used for "after" and "intended_changes"
// is converted twice. No output tree or detached field vector is allocated.
pub(all) struct NativeLocalEffectPreviewDraftGeometry {
  mut nodes : Int32
  mut fields : Int32
  mut objects : Int32
  mut arrays : Int32
  mut depth : Int32
  mut text : Int64
}

///|
pub fn NativeLocalEffectPreviewDraftGeometry::observe(
  self : Self,
  value : Json,
  level : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_bytes : Int32,
) -> Bool {
  if self.nodes >= max_nodes {
    return false
  }
  self.nodes += 1
  match value {
    Object(values) => {
      if level >= max_depth || values.length() > max_nodes - self.nodes {
        return false
      }
      self.objects += 1
      self.fields += values.length()
      self.depth = Int32::max(self.depth, level + 1)
      for key, child in values {
        self.text += key.length().to_int64()
        if !self.observe(child, level + 1, max_nodes, max_depth, max_bytes) {
          return false
        }
      }
    }
    Array(values) => {
      if level >= max_depth || values.length() > max_nodes - self.nodes {
        return false
      }
      self.arrays += 1
      self.depth = Int32::max(self.depth, level + 1)
      for child in values {
        if !self.observe(child, level + 1, max_nodes, max_depth, max_bytes) {
          return false
        }
      }
    }
    String(text) => self.text += text.length().to_int64()
    _ => ()
  }
  self.text <= max_bytes.to_int64()
}

///|
fn NativeLocalEffectCaptureConstruction::fund_preview_draft_encoding(
  self : Self,
  draft : Json,
  row_backing : Int64,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectPreviewIssue {
  let depth = max_depth.to_int64()
  let scan = @execution.preparation_representation_cost({
      // One scalar geometry and the active Map/Array iterators of a bounded
      // traversal. The source Json and original borrowed Strings stay live.
      record_headers: 2L + 8L * depth,
      reference_slots: 15L * depth,
      scalar_words: 12L + 12L * depth,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    .bind(bytes => {
      @execution.checked_preparation_add_product(row_backing, bytes, 1L)
    })
    .bind(bytes => @execution.execution_capacity(0L, bytes))
  self.prepare_body_result(scan).require_native_local_preview_proposal(report)
  let geometry = {
    nodes: 0,
    fields: 0,
    objects: 0,
    arrays: 0,
    depth: 0,
    text: 0L,
  }
  if !geometry.observe(draft, 0, max_nodes, max_depth, max_bytes) {
    raise NativeLocalEffectPreviewIssue::EncodingUnavailable
  }
  self
  .prepare_body_result(
    native_local_effect_preview_draft_capacity(geometry, row_backing, max_bytes),
  )
  .require_native_local_preview_proposal(report)
}

///|
pub fn native_local_effect_preview_draft_capacity(
  geometry : NativeLocalEffectPreviewDraftGeometry,
  row_backing : Int64,
  max_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  let nodes = geometry.nodes.to_int64()
  let fields = geometry.fields.to_int64()
  let depth = geometry.depth.to_int64()
  guard @canonical.source_conversion_construction_extent(
      geometry.nodes,
      geometry.fields,
      geometry.objects,
      geometry.arrays,
      geometry.depth,
      geometry.text.to_int(),
    )
    is Some(conversion) &&
    @shape.collection_construction_extent({
      // Retain the current Native Json tree, not unused parse tokens from
      // earlier calls. Counting shared subtrees twice is conservative.
      records: 2L * nodes + fields,
      record_references: 2L * nodes + fields,
      record_words: 3L * nodes + fields,
      reference_arrays: geometry.arrays.to_int64(),
      reference_items: Int64::max(0L, nodes - fields - 1L),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: geometry.objects.to_int64(),
      map_entries: fields,
    })
    is Some(input) &&
    @execution.preparation_representation_cost({
      record_headers: input.record_headers,
      reference_slots: input.reference_slots,
      scalar_words: input.scalar_words,
      owned_utf16_units: geometry.text,
      owned_wire_bytes: 0L,
    })
    is Some(native) else {
    return None
  }
  let output_bytes = Int64::min(
    max_bytes.to_int64(),
    6L * conversion.retained_utf16_units + 32L * nodes + 4L * fields,
  ).to_int()
  // Ordered canonical objects have no unordered-key Map in this writer.
  guard @encode.text_writer_live_key_inventory(output_bytes, 0, geometry.depth)
    is Some(writer) &&
    @shape.collection_construction_extent({
      // from_json's pending BuildFrames, active iterators and sort of one
      // object's field vector. The shared envelope includes normalization and
      // the seen Map inventory. The emission cursor uses the same depth bound.
      records: 12L + nodes + 14L * depth,
      record_references: 20L + 26L * depth,
      record_words: 16L + nodes + 18L * depth,
      reference_arrays: 2L,
      reference_items: 3L * depth + 1L + fields,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(frames) &&
    @execution.preparation_representation_cost({
      record_headers: frames.record_headers +
      conversion.retained.record_headers +
      conversion.scratch.record_headers +
      writer.record_headers,
      reference_slots: frames.reference_slots +
      conversion.retained.reference_slots +
      conversion.scratch.reference_slots +
      writer.reference_slots,
      scalar_words: frames.scalar_words +
      conversion.retained.scalar_words +
      conversion.scratch.scalar_words +
      writer.scalar_words,
      owned_utf16_units: conversion.retained_utf16_units +
      conversion.scratch_utf16_units +
      writer.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(encoding) else {
    return None
  }
  // The draft's reachable rows are the same prior prefix. Remain
  // conservative about that old peak while the new tree/writer is live.
  @execution.checked_preparation_add_product(
    Int64::max(row_backing, native),
    encoding,
    1L,
  ).bind(bytes => @execution.execution_capacity(0L, bytes))
}

///|
fn effect_preview_text(fields : Map[String, Json], name : String) -> String? {
  match fields.get(name) {
    Some(String(value)) => Some(value)
    _ => None
  }
}
