///|
// Merge only already retained original bodies. The existing dependency Owner
// derives/checks every edge and local source root; this caller neither repairs
// missing evidence nor turns metadata into a physical Store holding.
fn NativeLocalFileEffectWork::prepare_model_effect_dependency_inventory(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  proposals : NativeLocalEffectProposals,
  materials : @host.ClientEffectRunMaterials,
  preview : NativeLocalEffectPreview,
  retention : Array[@publication.CapturedEffectDependencyBody],
  store_authority_cid : String,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  guard proposals._retained_local_manifest is Some(manifest) &&
    proposals.invocation is Some(invocation) &&
    self._retained_local_model_observation is Some(model) &&
    self._retained_local_model_dependencies is Some(model_dependencies) &&
    proposals.construction is Some(construction) &&
    preview._retained_sources.length() == proposals.members.length() &&
    preview._retained_dependency_inventory is None else {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  let policy = @host.client_standard_effect_computation_limits()
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  let work = self.first._retained_models[0]._retained_limits.output_work
  let limits : @publication.CapturedEffectDependencyLimits = {
    max_entries: Int32::min(4096, work),
    max_total_bytes: max_bytes,
    max_depth: 64,
    max_references: Int32::min(65536, work),
  }
  let bodies : Array[@publication.CapturedEffectDependencyBody] = []
  let roots : Array[@publication.CapturedEffectDependencyBody] = []
  let seen : Map[String, String] = Map([])
  let mut remaining = max_bytes
  let refuse = fn(
    issue : @publication.CapturedEffectDependencyIssue,
  ) -> Unit raise Error {
    let result : Result[Unit, NativeLocalEffectProposalIssue] = Err(
      Inventory(issue),
    )
    result.require_native_local_effect_proposal(report)
  }
  let retain = fn(
    body : @publication.CapturedEffectDependencyBody,
  ) -> Unit raise Error {
    let key = @publication.captured_effect_dependency_body_kind(body) +
      "\u0000" +
      @publication.captured_effect_dependency_body_cid(body)
    let wire = @publication.captured_effect_dependency_body_json(body)
    if seen.get(key) is Some(original) {
      if original != wire {
        refuse(DuplicateIdentity)
      }
      return
    }
    if bodies.length() >= limits.max_entries {
      refuse(EntryLimit)
    }
    let bytes = @publication.captured_effect_dependency_body_bytes(body)
    if bytes > remaining {
      refuse(ByteLimit)
    }
    remaining -= bytes
    bodies.push(body)
    seen[key] = wire
  }
  let retain_capture = fn(
    capture : @host.ClientEffectDependencyCapture,
  ) -> Unit raise Error {
    let count = @host.client_effect_dependency_capture_body_count(capture)
    for index in 0..<count {
      retain(
        @host.client_effect_dependency_capture_body_at(capture, index).unwrap(),
      )
    }
  }
  let append = fn(
    kind : String,
    cid : String?,
    wire : String,
  ) -> Unit raise Error {
    let body = @publication.admit_captured_effect_dependency_body(
        kind, cid, wire, max_bytes, max_nodes, max_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Inventory(issue))
      .require_native_local_effect_proposal(report)
    retain(body)
  }
  let append_originals = fn(
    bodies : Array[(String, String, String)],
  ) -> Unit raise Error {
    for (kind, cid, wire) in bodies {
      append(kind, Some(cid), wire)
    }
  }
  let append_source = fn(
    acquired : @host.ClientEffectAcquiredEvidence,
  ) -> Unit raise Error {
    for (kind, wire) in @host.client_effect_acquired_dependency_bodies(acquired) {
      append(
        kind,
        if kind == "request_values" {
          Some(@host.client_effect_acquired_request_cid(acquired))
        } else {
          None
        },
        wire,
      )
    }
    let catalog = @host.client_effect_acquired_catalog_bodies(
        acquired, max_bytes, max_nodes, max_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Source(issue))
      .require_native_local_effect_proposal(report)
    append_originals(catalog)
  }
  let append_model_scope = fn(
    acquired : @host.ClientEffectModelAcquiredEvidence,
  ) -> Unit raise Error {
    append(
      "acquisition_scope",
      None,
      @host.client_effect_model_acquired_scope_json(acquired),
    )
    append_originals(
      @host.client_effect_model_acquired_scope_import_bodies(acquired),
    )
  }
  for body in retention {
    retain(body)
  }
  for item in self.model_lookups {
    guard item.identity is Some(_) && item.dependencies is Some(dependencies) else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    for body in dependencies {
      retain(body)
    }
  }
  // The imported producer's complete original Artifact/Manifest closure is
  // additional to the Model observation and Lookup protocol, never replaced
  // by their CIDs or the narrower contributing Source metadata.
  for source in proposals.source_imports {
    append(
      "local_computation",
      None,
      @host.client_effect_local_invocation_json(
        @host.client_effect_acquired_invocation(source.source),
      ),
    )
    if source.manifest is Some(original) {
      append(
        "local_manifest",
        None,
        @host.client_effect_local_manifest_json(original),
      )
    }
    for capture in source.captures {
      retain_capture(capture)
    }
  }
  for observed in proposals.import_observations {
    append(
      "result_import_observation",
      None,
      @host.client_effect_result_import_observation_json(observed),
    )
  }
  let append_imports = fn(
    original : @host.ClientEffectImportedEvidence,
  ) -> Unit raise Error {
    append(
      "acquisition_scope",
      None,
      @host.client_effect_imported_scope_json(original),
    )
    for relation in @host.client_effect_imported_relation_bodies(original) {
      append("acquisition_relation", None, relation)
    }
  }
  guard proposals.origin is Some(ModelAcquired(acquired)) else {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  if proposals.imports is Some(original) {
    append_imports(original)
  }
  if proposals.model_result_import is Some((producer, consumer)) {
    let original = @host.client_effect_model_acquired_invocation(acquired)
    append(
      "local_computation",
      None,
      @host.client_effect_local_invocation_json(original),
    )
    append(
      "local_manifest",
      None,
      @host.client_effect_local_manifest_json(producer),
    )
    for entry in proposals.unit_results {
      guard entry.artifact is Some(artifact) &&
        entry._retained_dependency is Some(capture) &&
        @host.client_effect_dependency_capture_matches_artifact(
          capture, artifact,
        ) else {
        raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
      }
      if physical_equal(
          @host.client_effect_local_artifact_invocation(artifact),
          original,
        ) {
        retain_capture(capture)
      }
    }
    append_imports(consumer)
  }
  // The Model Artifact retains the combined imported+keyed scope. Individual
  // Source and imported scopes above are its inputs, not that original body.
  append_model_scope(acquired)
  retain(model)
  append_originals(model_dependencies)
  // The first Read also owns the relations used by an inline Model. Its
  // dependency closure needs those originals even without a producer Unit.
  let captured_source = self.model_read.map_or(false, read => {
    !read.captures.is_empty()
  })
  if proposals.source_imports.is_empty() &&
    (captured_source || !self.model_source_units.is_empty()) {
    guard self.model_read is Some(read) &&
      read.identities.length() == read.captures.length() else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    for index, identity in read.identities {
      guard @execution_query.captured_source_relation_dependency_bodies(
          identity,
          read.captures[index],
        )
        is Some((relation, schema)) else {
        raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
      }
      append(
        "relation_value",
        Some(@execution_query.captured_source_relation_logical_cid(identity)),
        relation,
      )
      append(
        "relation_schema",
        Some(@execution_query.captured_source_relation_schema_cid(identity)),
        schema,
      )
    }
    let limits = self.first._retained_models[0]._retained_limits
    for unit in self.model_source_units {
      guard unit.manifest is Some(manifest) && unit.original is Some(original) else {
        raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
      }
      append(
        "local_manifest",
        None,
        @host.client_effect_local_manifest_json(manifest),
      )
      match original {
        AcquiredSource(combined) => {
          guard @strategy.captured_effect_local_unit_inputs_match_inputs(
            unit.inputs,
            proposals.inputs,
          ) else {
            raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
          }
          append_originals(
            @host.client_effect_combined_source_unit_dependency_bodies(combined),
          )
          let catalog = @local.prepare_installed_effect_model_source_unit_catalog(
              run,
              self._retained_plan,
              self.first.request,
              @host.client_effect_combined_source_unit_original_inputs(combined),
              combined,
              remaining,
              max_nodes,
              max_depth,
              retained_body_keys=Some(seen),
            )
            .map_err(issue => {
              NativeLocalEffectProposalIssue::UnitPublication(issue)
            })
            .require_native_local_effect_proposal(report)
          append_originals(catalog)
        }
        ComputedResult(scope, imported) =>
          if imported is Some(original) {
            append_imports(original)
            for
              wire in @host.client_effect_imported_observation_bodies(original) {
              append("result_import_observation", None, wire)
            }
          } else {
            append(
              "acquisition_scope",
              Some(@publication.publication_contract_identity(scope)),
              @publication.publication_contract_json(scope),
            )
          }
        CompletedModel(evidence, previous, scan) => {
          guard @infer.preconsumer_model_unit_acquired_evidence(evidence)
            is Some(original) &&
            physical_equal(original, previous) &&
            @infer.preconsumer_model_unit_dependency_bodies(
              evidence,
              outcome_scan=Some(scan),
            )
            is Some(previous_bodies) else {
            raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
          }
          append_model_scope(original)
          for
            source in @host.client_effect_model_acquired_direct_sources(
              original,
            ) {
            append_source(source)
          }
          append_originals(previous_bodies)
        }
      }
      for entry in unit.results {
        construction.begin_source_snapshot()
        let capture = entry.capture_original_effect_model_dependency(
          materials,
          proposals.inputs,
          unit.inputs,
          construction,
          limits,
          max_bytes,
          report,
        )
        retain_capture(capture)
        construction.return_source_snapshot()
      }
    }
  }
  let source_evidence = if proposals.imports is Some(_) {
    proposals.source_imports.map(source => source.source)
  } else {
    proposals._retained_direct_evidence
  }
  for acquired in source_evidence {
    append_source(acquired)
  }
  // Sibling Results remain retained for the COMPLETE Unit Manifest above.
  // They are not additional Effect sources or roots. Only dependencies of
  // actual consumed members belong in this exact saved Effect closure.
  // Measuring uses the existing bounded Writer frame inventory, conservatively
  // including hash self. It owns no output text. No retained body is invented.
  let measuring = native_local_effect_dependency_measurement_bytes(
    max_nodes, max_depth,
  ).unwrap_or_else(() => {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  })
  if !construction.resize(
      report,
      construction.recipe,
      construction.retained,
      Int64::max(construction.workspace, measuring),
    ) {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  if self.first.model_compiled is Some(compiled) &&
    @host.client_compiled_run_source_free_result_policy_body(compiled)
    is Some(original) {
    retain(original)
  } else {
    let policy_bodies = @host.prepared_client_effect_publication_policy_bodies(
        self._retained_prepared,
        max_bytes,
        max_nodes,
        max_depth,
        retained_body_keys=Some(seen),
        before_body=Some((bytes, nodes, depth) => {
          construction.prepare_canonical(report, bytes, nodes, depth)
        }),
      )
      .map_err(issue => NativeLocalEffectProposalIssue::PolicyDependency(issue))
      .require_native_local_effect_proposal(report)
    for (kind, cid, wire) in policy_bodies {
      append(kind, Some(cid), wire)
    }
  }
  for index, entry in proposals.members {
    guard entry._retained_artifact is Some(artifact) &&
      entry._retained_dependency is Some(capture) &&
      @host.client_effect_dependency_capture_matches_artifact(capture, artifact) else {
      raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
    }
    retain_capture(capture)
    let original_artifact = @host.client_effect_local_result_artifact_contract(
      artifact,
    )
    bind_native_local_effect_dependency_source(
      proposals, preview, index, artifact, materials, manifest, invocation, store_authority_cid,
      max_bytes, max_nodes, max_depth, report,
    )
    let root = @publication.admit_publication_effect_dependency_body(
        "result_artifact",
        @publication.publication_contract_json(original_artifact),
        max_bytes,
        max_nodes,
        max_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Inventory(issue))
      .require_native_local_effect_proposal(report)
    roots.push(root)
  }
  // The original capture holds the live collector. Keep that backing
  // alongside the graph census, copied root/body arrays and measured writer.
  let mut references = roots.length().to_int64()
  let mut key_units = 0L
  for body in bodies {
    let (count, units) = @publication.captured_effect_dependency_body_index_geometry(
      body,
    )
    references += count.to_int64()
    key_units += units
  }
  if references > limits.max_references.to_int64() {
    refuse(ReferenceLimit)
  }
  let graph = @local.installed_effect_dependency_graph_capacity(
    bodies.length(),
    roots.length(),
    references.to_int(),
    key_units,
  )
  let held_roots = @execution.preparation_array_representation(
    1L,
    roots.length().to_int64(),
    false,
  ).bind(@execution.preparation_representation_cost)
  // The preparation's body copy, record, limits and measured geometry
  // stay live until the returned inventory takes the root copy.
  let held_bodies = @execution.preparation_array_representation(
    1L,
    bodies.length().to_int64(),
    false,
  ).bind(view => {
    @execution.preparation_representation_cost({
      ..view,
      record_headers: view.record_headers + 3L,
      reference_slots: view.reference_slots + 4L,
      scalar_words: view.scalar_words + 13L,
    })
  })
  let depth = max_depth.to_int64()
  // Each open canonical container owns a cursor and parent variant.
  // The growing parent array coexists with the Writer's own frame array.
  // The fixed margin covers the geometry sink/state, returned nine-word
  // geometry, prepared limits/result and the synchronous work carrier.
  let census_stack = @shape.collection_construction_extent({
    records: 12L + 2L * depth,
    record_references: 16L + 2L * depth,
    record_words: 20L + 2L * depth,
    reference_arrays: 1L,
    reference_items: depth,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  }).bind(stack => {
    @execution.preparation_representation_cost({
      record_headers: stack.record_headers,
      reference_slots: stack.reference_slots,
      scalar_words: stack.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
  })
  let prepare_capacity = match (graph, held_roots, held_bodies, census_stack) {
    (Some(graph), Some(roots), Some(bodies), Some(stack)) =>
      @execution.checked_preparation_add_product(roots, bodies, 1L)
      .bind(held => {
        @execution.checked_preparation_add_product(held, measuring, 1L)
      })
      .bind(frame => {
        @execution.checked_preparation_add_product(frame, stack, 1L)
      })
      .bind(frame => {
        // The graph validator has returned before the census starts.
        @execution.execution_capacity(
          roots,
          Int64::max(
            @execution.execution_capacity_execution_bytes(graph),
            frame,
          ),
        )
      })
    _ => None
  }
  construction
  .prepare_body_result(prepare_capacity)
  .require_native_local_effect_proposal(report)
  let prepared = @publication.prepare_captured_effect_dependency_inventory(
      bodies,
      roots,
      max_nodes,
      max_depth,
      _ => true,
      bounded_limits=Some(limits),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Inventory(issue))
    .require_native_local_effect_proposal(report)
  // The original prepared vectors and a growing filtered root array can
  // coexist with the comparison Writer, or with another graph validation
  // after the comparison has returned. No emitted inventory exists yet.
  let selected_roots = @execution.preparation_array_representation(
    1L,
    roots.length().to_int64(),
    true,
  ).bind(@execution.preparation_representation_cost)
  let bind_workspace = match
    (graph, held_bodies, selected_roots, held_roots, census_stack) {
    (Some(graph), Some(bodies), Some(roots), Some(copy), Some(stack)) =>
      @execution.checked_preparation_add_product(measuring, stack, 1L)
      .bind(compare => {
        @execution.checked_preparation_add_product(
          Int64::max(
            @execution.execution_capacity_execution_bytes(graph),
            compare,
          ),
          bodies,
          1L,
        )
      })
      .bind(frame => {
        @execution.checked_preparation_add_product(frame, roots, 1L)
      })
      // A filtered result returns a fixed-size copy. Until it has returned,
      // keep the original root vector, growing selection and final copy paid.
      .bind(frame => @execution.checked_preparation_add_product(frame, copy, 1L))
    _ => None
  }
  let prepared = construction
    .bind_dependency_inventory_sources(
      prepared,
      preview._retained_local_sources,
      max_bytes,
      max_nodes,
      max_depth,
      bind_workspace,
    )
    .require_native_local_effect_proposal(report)
  let geometry = @publication.prepared_captured_effect_dependency_inventory_geometry(
    prepared,
  )
  let envelope = @local.installed_effect_dependency_envelope_capacity(
    geometry,
    bodies.length(),
    key_units,
  )
  // The prepared body vector is still borrowed by the issuer. Its root
  // vector was charged above and is the same array returned by issuance.
  let issue_capacity = match (envelope, held_bodies) {
    (Some(envelope), Some(view)) =>
      @execution.execution_capacity(0L, view).bind(view => {
        @execution.add_execution_capacity(envelope, view)
      })
    _ => None
  }
  construction
  .prepare_body_result(issue_capacity)
  .require_native_local_effect_proposal(report)
  preview._retained_dependency_inventory = Some(
    @publication.issue_prepared_captured_effect_dependency_inventory(prepared, _ => {
      true
    })
    .map_err(issue => NativeLocalEffectProposalIssue::Inventory(issue))
    .require_native_local_effect_proposal(report),
  )
  if proposals.measured_model_capture {
    preview._retained_dependency_geometry = Some(geometry)
  }
}
