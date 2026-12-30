///|
pub fn NativeLocalEffectCaptureConstruction::bind_dependency_inventory_sources(
  self : Self,
  prepared : @publication.PreparedCapturedEffectDependencyInventory,
  sources : Array[@publication.CapturedLocalEffectSourceEvidence],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  workspace : Int64?,
) -> Result[
  @publication.PreparedCapturedEffectDependencyInventory,
  NativeLocalEffectProposalIssue,
] {
  match
    self.prepare_body_result(
      workspace.bind(bytes => @execution.execution_capacity(0L, bytes)),
    ) {
    Err(issue) => Err(issue)
    Ok(_) =>
      @publication.bind_aligned_prepared_effect_dependency_sources(
        prepared, sources, max_bytes, max_nodes, max_depth,
      ).map_err(issue => NativeLocalEffectProposalIssue::Inventory(issue))
  }
}

///|
// Feed all selected original members to the existing funded dependency owner.
// That owner checks and deduplicates the Result roots by exact original wire.
pub fn NativeLocalEffectPreview::prepare_direct_effect_dependencies(
  preview : Self,
  run : @local.ClientInstalledManagedRun,
  first : NativeLocalEffectCompilation,
  plan : @local.ClientInstalledEffectManagedPlan,
  proposals : NativeLocalEffectProposals,
  direct : NativeLocalFileEffectEvidence,
  retention : Array[@publication.CapturedEffectDependencyBody],
  store_authority : String,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  values_installation~ : @local.ClientLocalValuesInstallationData? = None,
) -> Unit raise NativeLocalEffectPreviewIssue {
  guard first._retained_models.is_empty() &&
    direct.captures.length() == direct.identities.length() &&
    proposals.materials is Some(materials) &&
    proposals._retained_local_manifest is Some(manifest) &&
    proposals.invocation is Some(invocation) &&
    proposals.construction is Some(construction) &&
    preview._retained_dependency_inventory is None &&
    preview._retained_sources.length() == proposals.members.length() &&
    preview._retained_local_sources.is_empty() &&
    preview._retained_captured_sources.is_empty() else {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  let prepared = first.materials.prepared
  let limits = @host.client_standard_effect_computation_limits().effects
  let (units, keyed, values_publication) = match proposals.origin {
    Some(CombinedSources(_, units)) if !units.is_empty() => (units, None, None)
    Some(KeyedSource(source)) => ([], Some(source), None)
    Some(SourceFree(publication)) => ([], None, Some(publication))
    _ => raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  let values_scope = if values_publication is Some(publication) {
    guard direct._retained_values_publication is Some(original) &&
      physical_equal(original, publication) &&
      !proposals.members.is_empty() else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    let mut selected = None
    let originals = match proposals.imports {
      Some(imported) =>
        proposals.unit_results
        .iter()
        .filter_map(entry => {
          entry.artifact.filter(artifact => {
            @host.client_effect_imported_contains_original_artifact(
              imported, artifact,
            )
          })
        })
      None =>
        proposals.members.iter().filter_map(entry => entry._retained_artifact)
    }
    for artifact in originals {
      guard @host.client_effect_source_free_result_original_scope(
          artifact, publication,
        )
        is Some(scope) else {
        raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
      }
      selected = Some(scope)
    }
    guard selected is Some(_) else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    selected
  } else {
    None
  }
  let measuring = native_local_effect_dependency_measurement_bytes(
    limits.max_admission_nodes,
    limits.max_admission_depth,
  ).unwrap_or_else(() => {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  })
  construction
  .resize_result(
    construction.recipe,
    construction.retained,
    Int64::max(construction.workspace, measuring),
  )
  .require_native_local_preview_proposal(report)
  // Source-free Values has no checked Source policy. Its immutable installation
  // already owns the one policy body retained at original Run acceptance.
  let values_policy = if values_scope is Some(_) {
    guard values_installation is Some(_) else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    values_installation
  } else {
    None
  }
  let policy_bodies = if values_policy is None {
    @host.prepared_client_effect_publication_policy_bodies(
      prepared,
      max_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
      retain_catalog=false,
      before_body=Some((bytes, nodes, depth) => {
        construction.prepare_body(
          report,
          @local.installed_effect_canonical_body_capacity(bytes, nodes, depth),
        )
      }),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::PolicyDependency(issue))
    .require_native_local_preview_proposal(report)
  } else {
    []
  }
  let mut entries = retention.length().to_int64() +
    policy_bodies.length().to_int64() +
    (if values_policy is Some(_) { 1L } else { 0L }) +
    (if values_scope is Some(_) { 1L } else { 0L })
  entries += if direct.keyed_publication is Some(_) {
    // The retained lookup already includes the source relations and schemas.
    proposals._retained_lookup_dependencies.length().to_int64() +
    (if keyed is Some(_) { 2L } else { 0L })
  } else {
    2L * direct.identities.length().to_int64()
  }
  for source in units {
    entries += @host.client_effect_combined_source_unit_dependency_body_count(
      source,
    )
  }
  if proposals.imports is Some(imported) {
    let count = @host.client_effect_imported_observation_count(imported)
    guard !proposals._retained_direct_source_manifests.is_empty() &&
      proposals.import_observations.length() == count else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    // One combined scope plus a Manifest, observation and at most one
    // derived Relation per checked producer.
    entries += 1L +
      proposals._retained_direct_source_manifests.length().to_int64() +
      2L * count.to_int64() +
      (if direct.keyed_publication is Some(_) { 1L } else { 0L })
    for entry in proposals.unit_results {
      guard @strategy.captured_effect_local_result_at(
          proposals.inputs,
          entry.index,
        )
        is Some(_) else {
        raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
      }
      if entry.artifact is Some(artifact) &&
        proposals._retained_direct_source_manifests.any(manifest => {
          @host.client_effect_local_manifest_contains_original(
            manifest, artifact,
          )
        }) {
        guard entry._retained_dependency is Some(capture) else {
          raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
        }
        entries += @host.client_effect_dependency_capture_body_count(capture).to_int64()
      }
    }
  }
  for index, entry in proposals.members {
    guard entry._retained_artifact is Some(artifact) &&
      entry._retained_dependency is Some(capture) &&
      @host.client_effect_dependency_capture_matches_artifact(capture, artifact) else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    entries += @host.client_effect_dependency_capture_body_count(capture).to_int64()
    bind_native_local_effect_dependency_source(
      proposals,
      preview,
      index,
      artifact,
      materials,
      manifest,
      invocation,
      store_authority,
      max_bytes,
      limits.max_admission_nodes,
      limits.max_admission_depth,
      report,
    )
  }
  // Preview and its source bindings are complete. Keep their original
  // retained bytes, and return the synchronous constructor scratch before
  // the distinct, already budgeted group enters its own work.
  match construction.yield_operation_workspace() {
    Ok(_) => ()
    Err(issue) => {
      report(Managed(issue))
      raise NativeLocalEffectPreviewIssue::DependencyWorkspaceUnavailable
    }
  }
  // The existing group owns the parallel Host vectors plus admission, graph
  // and envelope geometry. Count the actual candidates before copying them.
  if entries > 2147483647L - proposals.members.length().to_int64() {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  let request = first.request
  match
    @local.reserve_installed_effect_dependency_group(
      run,
      prepared,
      request,
      plan,
      entries.to_int(),
      proposals.members.length(),
    ) {
    Ok(_) => ()
    Err(issue) => {
      report(Managed(issue))
      raise NativeLocalEffectPreviewIssue::DependencyReservationUnavailable
    }
  }
  let kinds : Array[String] = []
  let identities : Array[String?] = []
  let wires : Array[String] = []
  let roots : Array[@host.ClientEffectLocalResultArtifact] = []
  let originals : Array[@host.ClientEffectLocalResultArtifact] = []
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
  for body in retention {
    retain(body)
  }
  for (kind, cid, wire) in policy_bodies {
    append(kind, cid, wire)
  }
  if values_policy is Some(values) {
    append("data_policy", values.result_policy_cid, values.result_policy_wire)
  }
  // The Source relations and schemas are distinct from the completed Result.
  // Borrow the preimages already backed by each original Source identity scan.
  if direct.keyed_publication is Some(_) {
    for body in proposals._retained_lookup_dependencies {
      retain(body)
    }
    if keyed is Some(source) {
      for
        (kind, cid, wire) in @host.client_effect_keyed_source_unit_metadata_bodies(
          source,
        ) {
        append(kind, cid, wire)
      }
    }
  } else {
    for index, identity in direct.identities {
      guard @execution_query.captured_source_relation_dependency_bodies(
          identity,
          direct.captures[index],
        )
        is Some((relation, schema)) else {
        raise NativeLocalEffectPreviewIssue::SourceDependenciesUnavailable
      }
      append(
        "relation_value",
        @execution_query.captured_source_relation_logical_cid(identity),
        relation,
      )
      append(
        "relation_schema",
        @execution_query.captured_source_relation_schema_cid(identity),
        schema,
      )
    }
  }
  for combined in units {
    for
      (kind, cid, wire) in @host.client_effect_combined_source_unit_dependency_bodies(
        combined,
      ) {
      append(kind, cid, wire)
    }
  }
  if values_scope is Some(scope) {
    append(
      "acquisition_scope",
      @publication.publication_contract_identity(scope),
      @publication.publication_contract_json(scope),
    )
  }
  if proposals.imports is Some(imported) {
    for manifest in proposals._retained_direct_source_manifests {
      append(
        "local_manifest",
        @host.client_effect_local_manifest_cid(manifest),
        @host.client_effect_local_manifest_json(manifest),
      )
    }
    for observed in proposals.import_observations {
      append(
        "result_import_observation",
        @host.client_effect_result_import_observation_cid(observed),
        @host.client_effect_result_import_observation_json(observed),
      )
    }
    kinds.push("acquisition_scope")
    identities.push(None)
    wires.push(@host.client_effect_imported_scope_json(imported))
    for wire in @host.client_effect_imported_relation_bodies(imported) {
      kinds.push("acquisition_relation")
      identities.push(None)
      wires.push(wire)
    }
    for entry in proposals.unit_results {
      guard @strategy.captured_effect_local_result_at(
          proposals.inputs,
          entry.index,
        )
        is Some(_) else {
        raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
      }
      if entry.artifact is Some(artifact) &&
        proposals._retained_direct_source_manifests.any(manifest => {
          @host.client_effect_local_manifest_contains_original(
            manifest, artifact,
          )
        }) {
        guard entry._retained_dependency is Some(capture) else {
          raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
        }
        originals.push(artifact)
        for body in @host.client_effect_dependency_capture_bodies(capture) {
          retain(body)
        }
      }
    }
  }
  for entry in proposals.members {
    let artifact = entry._retained_artifact.unwrap()
    roots.push(artifact)
    if !originals.any(original => physical_equal(original, artifact)) {
      originals.push(artifact)
      for
        body in @host.client_effect_dependency_capture_bodies(
          entry._retained_dependency.unwrap(),
        ) {
        retain(body)
      }
    }
  }
  match
    @local.prepare_installed_effect_dependency_inventory_retained(
      run,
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
    ) {
    Ok(inventory) => preview._retained_dependency_inventory = Some(inventory)
    Err(issue) => {
      report(Managed(issue))
      raise NativeLocalEffectPreviewIssue::DependencyInventoryPreparation(issue)
    }
  }
}

///|
// The original entry selects its checked Result and Run binding even when
// several members share its physical export. Each keeps its own source token.
pub fn bind_native_local_effect_dependency_source(
  proposals : NativeLocalEffectProposals,
  preview : NativeLocalEffectPreview,
  index : Int32,
  artifact : @host.ClientEffectLocalResultArtifact,
  materials : @host.ClientEffectRunMaterials,
  manifest : @host.ClientEffectLocalManifest,
  invocation : @host.ClientEffectLocalInvocation,
  store_authority : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectPreviewIssue {
  let original_artifact = @host.client_effect_local_result_artifact_contract(
    artifact,
  )
  let source = @publication.admit_captured_effect_source_from_result(
      @strategy.captured_effect_preview_ledger_identity(preview.inputs),
      index,
      preview._retained_invocation,
      preview._retained_sources[index],
      original_artifact,
      store_authority,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::CapturedSource(issue))
    .require_native_local_preview_proposal(report)
  preview._retained_captured_sources.push(source)
  let local_source = @host.admit_client_effect_local_source_evidence(
      materials.prepared,
      proposals.inputs,
      index,
      manifest,
      invocation,
      artifact,
      source,
      max_bytes,
      max_nodes,
      max_depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::LocalSource(issue))
    .require_native_local_preview_proposal(report)
  preview._retained_local_sources.push(local_source)
}
