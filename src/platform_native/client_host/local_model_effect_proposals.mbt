///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_model_effect_proposals(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  model_unit : Array[@infer.LocalModelObservation],
  retention : @publication.PublicationContract,
  max_capture_bytes : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  published_target_for~ : (@strategy.CapturedEffectInputs, Int32) -> @strategy.CapturedEffectCommandTarget?,
) -> Unit raise Error {
  guard self.effect_capture is Some(captured) &&
    self.effect_host is Some(host) &&
    self.model_use is Some(_) &&
    self.proposals is None else {
    raise NativeLocalEffectProposalStop::Unavailable
  }
  let report = ports.report_proposal
  ports.with_request(journal, () => {
    guard work.local_observation is Some(selected) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    // Check the Unit and borrow its imports within the same original Request.
    let unit_observation = @infer.prepare_original_local_model_unit_observation(
        selected,
        model_unit,
        work._retained_limits.identity.wire.max_nodes,
      )
      .map_err(issue => {
        observe_native_model_unit_observation_failure(issue)
        NativeLocalEffectProposalIssue::Source(issue)
      })
      .require_native_local_effect_proposal(report)
    let root = @infer.original_local_model_unit_acquisition_root(
      unit_observation,
    )
    guard root.held.owner.call_scope is Some(root_scope) &&
      models
      .iter()
      .find_first(model => {
        model.local_observation is Some(value) && physical_equal(value, root)
      })
      is Some(acquisition_root) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    let producer = match self.store_content {
      Some(content) => {
        guard content.model_producer(models) is Some(original) else {
          raise NativeLocalFileEffectModelIssue::WorkUnavailable
        }
        original
      }
      None => work
    }
    let own_lookup = self
      .model_lookup(acquisition_root.graph)
      .bind(item => item.holding.val)
    let has_lookup_imports = @host.client_infer_occurrence_result_import_count(
        acquisition_root.graph.occurrence,
      ) >
      0
    // Keep the original control inventory while the registered target read
    // borrows its own workspace. The proposal and Preview constructors fund
    // their scratch at their respective entry points.
    self.first
    .retain_original_operation_controls(run, self._retained_plan)
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
    |> ignore
    let limits = self.first._retained_models[0]._retained_limits
    let wire = limits.identity.wire
    // The producer's installed IO decoder is distinct from the Model Result
    // identity codec. Borrow this SAME sealed module/DAG policy once; no bound
    // is clamped, replaced by a default or inferred from public Result names.
    let installed = @builtin.configured_local_module(
      @builtin.configured_host_modules(host),
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
    })
    let bridge_limits = @local_driver.local_publication_bridge_limits(
      installed,
      @strategy.captured_effect_run_dag(captured),
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
    })
    let inputs = @strategy.pin_captured_effect_sources(
        captured,
        limits.input.rows.metadata_entries,
        max_dependency_work=limits.output_work,
        max_dependency_depth=wire.max_depth,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Capture(issue))
      .require_native_local_effect_proposal(report)
    // The initial Host frame holds this record's borrowed references, its
    // measured-capture flag and six empty Arrays within the fixed4096 call frame.
    // Import bodies/producer exports begin only after the first capture borrow.
    let held = native_local_effect_proposals(inputs, bridge_limits)
    self.proposals = Some(held)
    @local.retain_installed_effect_captured_input_inventory(
      run,
      self._retained_prepared,
      self.first.request,
      self._retained_plan,
      inputs,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
    let registered = @local.installed_effect_registered_capture_codec(
        self._retained_plan,
      )
      is Some(_)
    guard @strategy.captured_effect_input_at(inputs, 0) is Some(first) else {
      refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
    }
    let (_, producer_unit, _) = @host.client_infer_plan_graph_coordinates(
      producer.graph,
    )
    let effect_unit = @strategy.captured_effect_input_stage(first)
    let member_count = @strategy.captured_effect_inputs_count(inputs)
    let member_inventory = @execution.preparation_array_representation(
        1L,
        member_count.to_int64(),
        false,
      )
      .bind(array => {
        // The Result index and the checked codec travel in one tuple per
        // member. An adjusted registered codec owns five scalar bounds.
        let count = member_count.to_int64()
        @execution.preparation_representation_cost({
          ..array,
          record_headers: array.record_headers + 2L * count,
          reference_slots: array.reference_slots + count,
          scalar_words: array.scalar_words + 6L * count,
        })
      })
      .bind(bytes => @execution.execution_capacity(bytes, bytes))
      .unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      })
    @local.reserve_effect_unit_publication_capacity(
      run,
      self._retained_plan,
      self.first.request,
      member_inventory,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
    let member_results = Array(capacity=member_count)
    let mut projection_workspace = 0L
    for entry in 0..<member_count {
      guard @strategy.captured_effect_input_at(inputs, entry) is Some(input) &&
        @strategy.captured_effect_input_stage(input) == effect_unit else {
        refuse_model_effect_input("LocalOriginalEffectInvocationUnavailable")
      }
      let codec = @local.installed_effect_registered_capture_codec(
        self._retained_plan,
        member_index=entry,
      )
      if registered && codec is None {
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      let plan = @strategy.prepare_captured_effect_proposal_plan(
          inputs,
          entry,
          wire.max_columns,
          limits.output_work,
          published_target=published_target_for(inputs, entry),
          create_max_fields=codec.map(codec => codec.max_nodes),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
        .require_native_local_effect_proposal(report)
      let proposal_wire = registered_effect_proposal_wire(
        plan, wire, codec, max_capture_bytes,
      )
      guard native_local_effect_proposal_projection_workspace(
          plan, proposal_wire,
        )
        is Some(workspace) else {
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      let mut selected = None
      for index in 0..<@strategy.captured_effect_local_result_count(inputs) {
        if @strategy.captured_effect_local_result_matches_member(
            inputs, index, entry,
          ) {
          if selected is Some(_) {
            refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
          }
          selected = Some(index)
        }
      }
      guard selected is Some(index) else {
        refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
      }
      member_results.push((index, proposal_wire))
      projection_workspace = Int64::max(projection_workspace, workspace)
      held.members.push(native_local_effect_proposal_member(plan))
    }
    let construction = if registered {
      NativeLocalEffectCaptureConstruction::registered(
        run,
        self._retained_prepared,
        self.first.request,
        self._retained_plan,
        inputs,
      )
    } else {
      guard self._retained_import_recipes is [recipe, _] else {
        refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
      }
      NativeLocalEffectCaptureConstruction::open_file(
        run,
        self._retained_prepared,
        self.first.request,
        self._retained_plan,
        held.members[0],
        recipe,
        report,
      )
    }
    held.construction = Some(construction)
    for item in self.model_lookups {
      guard item.holding.val is Some(lookup) else {
        refuse_model_effect_input("LocalOriginalModelKeyedPlanUnavailable")
      }
      // Borrow the original checked requests once for the shared capture.
      item.identity = Some(
        @host.client_keyed_lookup_request_identity(lookup, 16384, 1024, 20)
        .map_err(issue => NativeLocalEffectProposalIssue::Keyed(issue))
        .require_native_local_effect_proposal(report),
      )
    }
    for entry, current in held.members {
      if current._retained_artifact is Some(_) {
        continue
      }
      if held.invocation is None {
        guard held.publication_context is None &&
          work.completed_observation_originals(limits.output_rows)
          is Some((observation, invocation, _, _)) else {
          refuse_model_effect_input("LocalOriginalEffectInvocationUnavailable")
        }
        // Resolve this admitted tuple before selecting its publication policy.
        // Keep every original custody/clock/time field; the contributing Source
        // policies remain independent, and no policy or extension is granted.
        let (_, policy, _) = @publication.resolve_run_local_result_context(
            @host.client_effect_allowed_run_admission(self.first.allowed),
            self.first.definition,
            invocation,
            observation,
          )
          .map_err(issue => {
            NativeLocalEffectProposalIssue::Artifact(Context(issue))
          })
          .require_native_local_effect_proposal(report)
        let retention = @publication.issue_result_retention_for_data_policy(
            retention, policy, 16384, 1024, 20,
          )
          .map_err(issue => {
            NativeLocalEffectProposalIssue::Artifact(Scope(issue))
          })
          .require_native_local_effect_proposal(report)
        held.publication_context = Some((observation, invocation, retention))
        held.construction
        .unwrap()
        .retain_wire(@publication.publication_contract_json(retention))
        .require_native_local_effect_proposal(report)
        held.materials = Some(self.first.materials)
        // The completed native Lookup owns its typed request evidence. Keep
        // that original only for the consumer whose graph opened the lookup.
        if has_lookup_imports &&
          own_lookup is Some(lookup) &&
          @host.client_infer_plan_native_keyed_read_profile(
            acquisition_root.graph,
          )
          is Some(_) {
          self.prepare_keyed_model_effect_source_imports(
            held,
            acquisition_root.graph.occurrence,
            lookup,
            report,
          )
        }
        held.measured_model_capture = true
        construction
        .yield_source_import_workspace()
        .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
        .require_native_local_effect_proposal(report)
        let (_, observed_unit, _) = @host.client_infer_plan_graph_coordinates(
          work.graph,
        )
        let reused = self
          .retained_model_source_unit(observed_unit)
          .bind(unit => {
            match unit.original {
              Some(CompletedModel(evidence, _)) => Some((unit, evidence))
              _ => None
            }
          })
        let acquired = if reused is Some((unit, evidence)) {
          guard @strategy.captured_effect_local_unit_inputs_match_inputs(
              unit.inputs,
              held.inputs,
            ) &&
            @infer.preconsumer_model_unit_acquisition(evidence)
            is Some(original) else {
            refuse_model_effect_input(
              "LocalOriginalEffectInvocationUnavailable",
            )
          }
          original
        } else {
          let report_funding = issue => {
            observe_native_model_unit_funding_failure(issue)
            report(issue)
          }
          let occurrence = acquisition_root.graph.occurrence
          let declared = @host.client_infer_occurrence_result_import_bound(
            occurrence,
          )
          let saved = root.held.owner.saved_call_scope
          if held.imports is None &&
            declared > 0 &&
            (
              saved is Some(_) ||
              @host.client_infer_occurrence_result_import_count(occurrence) <
              declared
            ) {
            self.prepare_original_model_effect_result_imports(
              held,
              @host.client_infer_plan_graph_coordinates(acquisition_root.graph).1,
              work._retained_limits.output_work,
              report_funding,
            )
            guard held.imports is Some(_) else {
              raise NativeLocalEffectProposalStop::ImportsUnavailable
            }
            // The synchronous import writers have returned. Keep their issued
            // evidence on the same loan, and reuse its workspace for the Unit.
            construction
            .yield_returned_workspace()
            .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
            .require_native_local_effect_proposal(report)
          }
          let imports : @infer.ModelResultImports = match
            (saved, held.imports) {
            (Some(saved), Some(bound)) => RestoredImports(saved, bound)
            _ => LiveImports(held.imports)
          }
          let mut inventory_workspace = 0L
          let before_inventory = Some(source_slots => {
            let frame = @local.installed_effect_imported_model_evidence_frame_capacity(
              source_slots, 1024, 20,
            )
            if construction.prepare_body(report_funding, frame) {
              let capacity = frame.unwrap()
              inventory_workspace = @execution.execution_capacity_execution_bytes(
                  capacity,
                ) -
                @execution.execution_capacity_retained_bytes(capacity)
              true
            } else {
              false
            }
          })
          let cid = @publication.publication_contract_identity(
            self.first.definition,
          )
          let before_body = Some((kind, geometry) => {
            construction.prepare_body(
              report_funding,
              @local.installed_effect_imported_model_evidence_body_capacity(
                kind, geometry, cid, inventory_workspace,
              ),
            )
          })
          acquisition_root
          .local_effect_model_unit_acquired_evidence(
            unit_observation,
            retention,
            wire.max_bytes,
            wire.max_nodes,
            wire.max_depth,
            imports~,
            before_inventory~,
            before_body~,
          )
          .map_err(issue => {
            observe_native_model_unit_acquisition_failure(issue)
            NativeLocalEffectProposalIssue::Source(issue)
          })
          .require_native_local_effect_proposal(report)
        }
        // Retain the Model Invocation on its original Unit. A downstream
        // Effect must obtain its own Invocation through the checked imports.
        guard root.held.owner.call_scope is Some(current_scope) &&
          physical_equal(root_scope, current_scope) &&
          acquired.for_scope(root_scope) is Some(root_evidence) else {
          refuse_model_effect_input("LocalOriginalEffectInvocationUnavailable")
        }
        held.origin = Some(
          ModelAcquired(root_evidence, acquired, unit_observation),
        )
        held.invocation = Some(
          @host.client_effect_model_acquired_invocation(root_evidence),
        )
        held._retained_direct_evidence = @host.client_effect_model_acquired_direct_sources(
          root_evidence,
        )

        for item in self.model_lookups {
          guard item.holding.val is Some(lookup) else {
            refuse_model_effect_input("LocalOriginalModelKeyedPlanUnavailable")
          }
          let physical_source = item.physical
          guard physical_source is Some(_) else {
            refuse_model_effect_input("LocalOriginalModelKeyedPlanUnavailable")
          }
          let mut table_workspace = 0L
          let before_tables = Some((entries, keys, wires) => {
            let tables = native_local_effect_lookup_table_workspace(
              entries, keys, wires,
            )
            let quote = tables.bind(bytes => {
              @execution.execution_capacity(0L, bytes)
            })
            // Only the first table callback enters after the entire Model
            // census has returned. Keep its adopted bodies and reuse its
            // absolute execution reservation for the lookup's live data.
            let funded = construction.prepare_body(
              report,
              quote,
              previous_workspace_returned=table_workspace == 0L,
            )
            if !funded {
              return false
            }
            table_workspace = tables.unwrap()
            true
          })
          let prepare = fn(capacity : @execution.ExecutionCapacity?) {
            let quote = capacity.bind(value => {
              @execution.execution_capacity(0L, table_workspace).bind(tables => {
                @execution.add_execution_capacity(value, tables)
              })
            })
            construction.prepare_body(report, quote)
          }
          let before_body = Some((bytes, nodes, depth) => {
            prepare(
              @local.installed_effect_canonical_body_capacity(
                bytes, nodes, depth,
              ),
            )
          })
          let before_emit = Some((bytes, nodes, depth, digest) => {
            prepare(
              native_local_effect_lookup_emit_workspace(
                bytes, nodes, depth, digest,
              ),
            )
          })
          let before_measure = Some((live_keys, depth) => {
            prepare(
              native_local_effect_lookup_measure_workspace(live_keys, depth),
            )
          })
          let dependencies = @host.client_keyed_lookup_native_dependency_bodies(
              lookup,
              retention,
              {
                max_entries: Int32::min(4096, limits.output_work),
                max_total_bytes: max_capture_bytes,
                max_depth: Int32::min(64, wire.max_depth),
                max_references: Int32::min(65536, limits.output_work),
              },
              wire.max_nodes,
              wire.max_depth,
              physical_source~,
              before_body~,
              before_emit~,
              before_tables~,
              before_measure~,
            )
            .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
            .require_native_local_effect_proposal(report)
          item.dependencies = Some(dependencies)
          if !construction.retain_lookup_dependency_array(
              report,
              dependencies.capacity(),
            ) {
            refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
          }
        }
        if producer_unit != effect_unit {
          self.import_completed_model_results(
            held, work, producer, models, effect_unit, max_capture_bytes, report,
          )
        }
      }
      let invocation = held.invocation.unwrap()
      guard @strategy.captured_effect_input_at(inputs, entry) is Some(input) &&
        @host.client_effect_local_invocation_matches(
          invocation,
          self._retained_prepared,
          @strategy.captured_effect_input_stage(input),
        ) else {
        refuse_model_effect_input("LocalOriginalEffectInvocationUnavailable")
      }
      current._retained_invocation = Some(invocation)
      let index = member_results[entry].0
      let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap_or_else(() => {
          refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
        },
      )
      let borrow = @strategy.captured_effect_local_result_borrow(result)
      let rows = @strategy.captured_any_result_borrow_row_count(borrow).unwrap_or(
        limits.output_workspace,
      )
      if !construction.fund_proposal_export_order(report, limits, rows) {
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      let before_metadata = Some(construction.export_metadata_funding(report))
      let exported = if !@strategy.captured_any_result_borrow_requires_managed_export(
          @strategy.captured_effect_local_result_borrow(result),
        ) {
        self.prepare_model_effect_direct_result_export(held, index, report)
      } else {
        let managed = self.prepare_model_effect_local_result_export(
          held, index, report,
        )
        current.managed_export = Some(managed)
        managed
        .captured_export()
        .unwrap_or_else(() => {
          refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
        })
      }
      current.exported = Some(exported)
      let preparation = @strategy.captured_effect_local_result_export_preparation(
        exported,
      )
      while !@execution.advance_completed_result_relation_export(
              preparation,
              31,
              before_metadata~,
            )
            .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
            .require_native_local_effect_proposal(report).0 {
        continue
      }
      let stream = @execution.finish_completed_result_relation_export_preparation(
          preparation,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      current.stream = Some(stream)
      let metadata_workspace = native_local_effect_open_export_metadata(
        preparation, stream,
      ).require_native_local_effect_proposal(report)
      let (before_emit, before_decode, decoded, fund_references) = construction.export_row_funding(
        metadata_workspace, report,
      )
      // Each member projects from the same original decoded Result row.
      while @execution.next_completed_output_export_canonical_row(
              stream,
              wire.max_nodes,
              wire.max_depth,
              limits.output_work,
              before_decode=Some(before_decode),
              before_emit=Some(before_emit),
              before_measure=Some(before_emit),
              fund_references=Some(fund_references),
            )
            .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
            .require_native_local_effect_proposal(report)
            is Some((row_index, _, row)) {
        for member_index, proposal in held.members {
          if member_results[member_index].0 == index {
            construction.project_proposal_row(
              proposal,
              row_index,
              row,
              member_results[member_index].1,
              limits.output_work,
              decoded.val,
              projection_workspace,
              report,
            )
          }
        }
      }
      let (receipt, _) = @execution.finish_completed_relation_export(
          stream,
          before_finish=Some(before_emit),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      current.receipt = Some(receipt)
      construction
      .retain_export_metadata(preparation, receipt)
      .require_native_local_effect_proposal(report)
      if !@strategy.captured_effect_local_result_export_matches_receipt(
          inputs, exported, receipt,
        ) {
        refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
      }
      // Validate the captured pin before measuring. The issuer below
      // rechecks it after the original Ledger growth can observe current.
      if !@strategy.captured_effect_inputs_match_computation(
          inputs,
          @host.prepared_client_effect_computation_graph(
            self._retained_prepared,
          ),
        ) {
        report(Definition(ForeignCapturedInput))
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      guard @strategy.captured_effect_input_at(inputs, entry) is Some(input) else {
        report(Definition(MissingCapturedInput))
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      construction
      .fund_result_definition(
        self._retained_prepared,
        @strategy.captured_effect_input_stage(input),
        @execution.managed_result_occurrence_name(
          @strategy.captured_effect_input_occurrence(input),
        ),
      )
      .require_native_local_effect_proposal(report)
      let definition = @host.issue_captured_client_effect_local_result_definition(
          self._retained_prepared,
          inputs,
          entry,
          16384,
          1024,
          20,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Definition(issue))
        .require_native_local_effect_proposal(report)
      current._retained_definition = Some(definition)
      let funding = Some(
        construction.model_result_artifact_funding(report, definition),
      )
      let artifact = self
        .issue_model_effect_unit_artifact(
          held, work, models, exported, definition, receipt, funding,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
        .require_native_local_effect_proposal(report)
      current._retained_artifact = Some(artifact)
      // The returned row text is live through Relation admission only.
      // Preview borrows its admitted canonical rows, not a second text/tree.
      let snapshot_owner = held.construction.unwrap()
      let (bytes, nodes, _, depth) = @execution.completed_relation_export_snapshot_extent(
          stream, receipt,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      if snapshot_owner.source_snapshot is Some(_) ||
        snapshot_owner.source_copy is Some(_) {
        report(Managed(InsufficientCapacity))
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      snapshot_owner.begin_source_snapshot()
      if !snapshot_owner.prepare_snapshot(
          report,
          Int32::max(1, bytes),
          Int32::max(1, nodes),
          Int32::max(1, depth),
        ) {
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      let dependency = {
        let snapshot = @execution.start_completed_relation_export_snapshot(
            stream,
            receipt,
            wire.max_bytes,
            wire.max_nodes,
            wire.max_depth,
            limits.output_workspace,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
        current.snapshot = Some(snapshot)
        while !snapshot
              .advance(256)
              .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
              .require_native_local_effect_proposal(report).0 {
          ()
        }
        let (rows_wire, _) = snapshot
          .finish()
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
        snapshot.cancel()
        current.snapshot = None
        @host.admit_client_effect_dependency_capture(
          held.materials.unwrap(),
          inputs,
          artifact,
          index,
          exported,
          receipt,
          rows_wire,
          max_capture_bytes,
          wire.max_nodes,
          wire.max_depth,
          before_body=Some((bytes, nodes, depth) => {
            snapshot_owner.prepare_canonical(report, bytes, nodes, depth)
          }),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
        .require_native_local_effect_proposal(report)
      }
      current._retained_dependency = Some(dependency)
      // The bare text and its writer are no longer borrowed. On failure
      // the original command retains the temporary extent until cleanup.
      snapshot_owner.return_source_snapshot()
      for member_index, proposal in held.members {
        if member_results[member_index].0 == index {
          guard proposal._retained_artifact is None || member_index == entry else {
            refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
          }
          proposal._retained_invocation = Some(invocation)
          proposal._retained_artifact = Some(artifact)
          proposal._retained_dependency = Some(dependency)
          @strategy.finish_captured_effect_proposal_plan(
            proposal.plan,
            proposal.rows.length(),
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
          .require_native_local_effect_proposal(report)
        }
      }
    }
    held._retained_local_manifest = Some(
      self.complete_model_effect_manifest(
        held,
        work,
        models,
        effect_unit,
        max_capture_bytes,
        report,
        include_members=true,
      ),
    )
  })
  self.yield_model_effect_proposal_workspace(journal, ports)
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::yield_model_effect_proposal_workspace(
  self : Self,
  journal : NativeLocalJournalCapture,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  let report = ports.report_proposal
  // The entire proposal/Manifest constructor frame has returned. Its owned
  // originals remain on `held`; only that phase's private scratch can return
  // before the separate target reader. No physical child is acknowledged.
  ports.with_request(journal, () => {
    guard self.proposals is Some(held) &&
      held.construction is Some(construction) else {
      refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
    }
    construction
    .yield_returned_workspace()
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
  })
}

///|
// Add the observed output writer to the still-live row/projection workspace.
// prior_text_units is the length of the co-held returned changes wire.
fn native_effect_proposal_write_workspace(
  row_decode_workspace : Int64,
  projection_workspace : Int64,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  prior_text_units : Int32,
) -> @execution.ExecutionCapacity? {
  guard @encode.text_writer_construction_inventory(bytes, nodes, depth)
    is Some(writer) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: writer.record_headers + 3L,
    reference_slots: writer.reference_slots + 2L,
    scalar_words: writer.scalar_words + 6L,
    owned_utf16_units: writer.owned_utf16_units + prior_text_units.to_int64(),
    owned_wire_bytes: 0L,
  })
  .bind(workspace => {
    @execution.checked_preparation_add_product(
      row_decode_workspace, projection_workspace, 1L,
    ).bind(coheld => {
      @execution.checked_preparation_add_product(coheld, workspace, 1L)
    })
  })
  .bind(workspace => @execution.execution_capacity(0L, workspace))
}
