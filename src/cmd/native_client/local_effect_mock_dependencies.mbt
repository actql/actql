///|
// Merge only already retained original bodies. The existing dependency Owner
// derives/checks every edge and local source root; this caller neither repairs
// missing evidence nor turns metadata into a physical Store holding.
fn LocalCommandBusinessPreparation::prepare_mock_effect_dependency_inventory(
  self : Self,
  state : LocalNativeMockEffectPlan,
  proposals : LocalNativeMockEffectProposals,
  materials : @run_host.ClientEffectRunMaterials,
  preview : LocalNativeMockEffectPreview,
  retention : Array[@publication.CapturedEffectDependencyBody],
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard proposals._retained_local_manifest is Some(manifest) &&
    proposals.invocation is Some(invocation) &&
    state._retained_local_model_observation is Some(model) &&
    state._retained_local_model_dependencies is Some(model_dependencies) &&
    preview._retained_sources.length() == proposals.members.length() &&
    preview._retained_dependency_inventory is None else {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  let policy = @run_host.client_standard_effect_computation_limits()
  let max_bytes = native_mock_effect_record_bytes(installation)
  let max_nodes = policy.effects.max_admission_nodes
  let max_depth = policy.effects.max_admission_depth
  let work = state.first._retained_models[0]._retained_limits.output_work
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
  ) -> Unit raise ClientStop {
    let result : Result[Unit, LocalNativeMockEffectProposalIssue] = Err(
      Inventory(issue),
    )
    result.native_effect_proposal(self.original)
  }
  let retain = fn(
    body : @publication.CapturedEffectDependencyBody,
  ) -> Unit raise ClientStop {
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
    capture : @run_host.ClientEffectDependencyCapture,
  ) -> Unit raise ClientStop {
    let count = @run_host.client_effect_dependency_capture_body_count(capture)
    for index in 0..<count {
      retain(
        @run_host.client_effect_dependency_capture_body_at(capture, index).unwrap(),
      )
    }
  }
  let append = fn(
    kind : String,
    cid : String?,
    wire : String,
  ) -> Unit raise ClientStop {
    let body = @publication.admit_captured_effect_dependency_body(
        kind, cid, wire, max_bytes, max_nodes, max_depth,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Inventory(issue))
      .native_effect_proposal(self.original)
    retain(body)
  }
  for body in retention {
    retain(body)
  }
  for body in proposals._retained_lookup_dependencies {
    retain(body)
  }
  // The imported producer's complete original Artifact/Manifest closure is
  // additional to the Model observation and Lookup protocol, never replaced
  // by their CIDs or the narrower contributing Source metadata.
  for source in proposals.source_imports {
    append(
      "local_computation",
      None,
      @run_host.client_effect_local_invocation_json(
        @run_host.client_effect_acquired_invocation(source.source),
      ),
    )
    if source.manifest is Some(original) {
      append(
        "local_manifest",
        None,
        @run_host.client_effect_local_manifest_json(original),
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
      @run_host.client_effect_result_import_observation_json(observed),
    )
  }
  if proposals.imports is Some(original) {
    append(
      "acquisition_scope",
      None,
      @run_host.client_effect_imported_scope_json(original),
    )
    for relation in @run_host.client_effect_imported_relation_bodies(original) {
      append("acquisition_relation", None, relation)
    }
  }
  guard proposals.acquired is Some(acquired) else {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  // The Model Artifact retains the combined imported+keyed scope. Individual
  // Source and imported scopes above are its inputs, not that original body.
  append(
    "acquisition_scope",
    None,
    @run_host.client_effect_model_acquired_scope_json(acquired),
  )
  retain(model)
  for (kind, cid, wire) in model_dependencies {
    append(kind, Some(cid), wire)
  }
  let source_evidence = if proposals.imports is Some(_) {
    proposals.source_imports.map(source => source.source)
  } else {
    proposals._retained_direct_evidence
  }
  for acquired in source_evidence {
    for
      (kind, wire) in @run_host.client_effect_acquired_dependency_bodies(
        acquired,
      ) {
      append(
        kind,
        if kind == "request_values" {
          Some(@run_host.client_effect_acquired_request_cid(acquired))
        } else {
          None
        },
        wire,
      )
    }
    let catalog = @run_host.client_effect_acquired_catalog_bodies(
        acquired, max_bytes, max_nodes, max_depth,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Source(issue))
      .native_effect_proposal(self.original)
    for (kind, cid, wire) in catalog {
      append(kind, Some(cid), wire)
    }
  }
  // Sibling Results remain retained for the COMPLETE Unit Manifest above.
  // They are not additional Effect sources or roots. Only dependencies of
  // actual consumed members belong in this exact saved Effect closure.
  let construction = proposals.construction.unwrap_or_else(() => {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  })
  // Measuring uses the existing bounded Writer frame inventory, conservatively
  // including hash state. It owns no output text. No retained body is invented.
  let measuring = @local_host.native_local_effect_dependency_measurement_bytes(
    max_nodes, max_depth,
  ).unwrap_or_else(() => {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  })
  if !construction.resize(
      self.original.report_file_effect_proposal(),
      construction.recipe,
      construction.retained,
      Int64::max(construction.workspace, measuring),
    ) {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  let policy_bodies = @run_host.prepared_client_effect_publication_policy_bodies(
      state._retained_prepared,
      max_bytes,
      max_nodes,
      max_depth,
      retained_body_keys=Some(seen),
      before_body=Some((bytes, nodes, depth) => {
        construction.prepare_canonical(
          self.original.report_file_effect_proposal(),
          bytes,
          nodes,
          depth,
        )
      }),
    )
    .map_err(issue => {
      LocalNativeMockEffectProposalIssue::PolicyDependency(issue)
    })
    .native_effect_proposal(self.original)
  for (kind, cid, wire) in policy_bodies {
    append(kind, Some(cid), wire)
  }
  for index, entry in proposals.members {
    guard entry._retained_artifact is Some(artifact) &&
      entry._retained_dependency is Some(capture) &&
      @run_host.client_effect_dependency_capture_matches_artifact(
        capture, artifact,
      ) else {
      stop("LocalOriginalEffectDependencyInventoryUnavailable")
    }
    retain_capture(capture)
    let original_artifact = @run_host.client_effect_local_result_artifact_contract(
      artifact,
    )
    project_local_file_effect_preview(() => {
      @local_host.bind_native_local_effect_dependency_source(
        proposals,
        preview,
        index,
        artifact,
        materials,
        manifest,
        invocation,
        installation.store_authority_cid,
        max_bytes,
        max_nodes,
        max_depth,
        issue => {
          self.original.retain_primary(CommandBusinessEffectProposals(issue))
        },
      )
    })
    let root = @publication.admit_publication_effect_dependency_body(
        "result_artifact",
        @publication.publication_contract_json(original_artifact),
        max_bytes,
        max_nodes,
        max_depth,
      )
      .map_err(issue => LocalNativeMockEffectProposalIssue::Inventory(issue))
      .native_effect_proposal(self.original)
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
  let graph = @local_values.installed_effect_dependency_graph_capacity(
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
  .native_effect_proposal(self.original)
  let prepared = @publication.prepare_captured_effect_dependency_inventory(
      bodies,
      roots,
      max_nodes,
      max_depth,
      _ => true,
      bounded_limits=Some(limits),
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::Inventory(issue))
    .native_effect_proposal(self.original)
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
    .native_effect_proposal(self.original)
  let geometry = @publication.prepared_captured_effect_dependency_inventory_geometry(
    prepared,
  )
  let envelope = @local_values.installed_effect_dependency_envelope_capacity(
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
  .native_effect_proposal(self.original)
  preview._retained_dependency_inventory = Some(
    @publication.issue_prepared_captured_effect_dependency_inventory(prepared, _ => {
      true
    })
    .map_err(issue => LocalNativeMockEffectProposalIssue::Inventory(issue))
    .native_effect_proposal(self.original),
  )
  if proposals.measured_model_capture {
    preview._retained_dependency_geometry = Some(geometry)
  }
}

///|
fn LocalNativeMockEffectPlan::prepare_direct_mock_effect_dependencies(
  state : Self,
  run : @local_values.ClientInstalledManagedRun,
  retention : Array[@publication.CapturedEffectDependencyBody],
  store_authority : String,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
  values_installation~ : LocalValuesInstallation? = None,
) -> Unit raise ClientStop {
  guard state.direct_sources is Some(direct) &&
    state.proposals is Some(proposals) &&
    state.preview is Some(preview) else {
    stop("LocalOriginalEffectDependencyInventoryUnavailable")
  }
  project_local_file_effect_preview(() => {
    preview.prepare_direct_effect_dependencies(
      run,
      state.first,
      state._retained_plan,
      proposals,
      direct,
      retention,
      store_authority,
      max_bytes,
      report,
      values_installation~,
    )
  })
}
