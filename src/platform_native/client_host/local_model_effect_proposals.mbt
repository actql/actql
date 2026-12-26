///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_model_effect_proposals(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  selected_files : Array[LocalProjectMockFileSource]?,
  retention : @publication.PublicationContract,
  max_capture_bytes : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  guard self.effect_capture is Some(captured) &&
    self.effect_host is Some(host) &&
    self.model_use is Some(_) &&
    self.proposals is None else {
    raise NativeLocalEffectProposalStop::Unavailable
  }
  let report = ports.report_proposal
  let has_result_imports = @host.client_infer_occurrence_result_import_count(
      work.graph.occurrence,
    ) >
    0
  ports.with_request(journal, () => {
    // The SAME installed parent admits the actual completed entry/row controls
    // before its new callback/index/row holders are constructed.
    @local.begin_installed_effect_operation_controls(
      run,
      self._retained_prepared,
      self.first.request,
      self._retained_plan,
    )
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
    let create_codec = @local.installed_effect_registered_capture_codec(
      self._retained_plan,
    )
    let registered = create_codec is Some(_)
    if registered && @strategy.captured_effect_inputs_count(inputs) != 1 {
      refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
    }
    for entry in 0..<@strategy.captured_effect_inputs_count(inputs) {
      let plan = @strategy.prepare_captured_effect_proposal_plan(
          inputs,
          entry,
          wire.max_columns,
          limits.output_work,
          create_max_fields=create_codec.map(codec => codec.max_nodes),
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
        .require_native_local_effect_proposal(report)
      let staged_rows = if entry == 0 {
        @strategy.captured_effect_proposal_plan_staged_rows(plan)
      } else {
        None
      }
      let current = native_local_effect_proposal_member(plan)
      held.members.push(current)
      // Retain the original member capture before its fallible semantic
      // constructors. The existing capture recipe backs Artifact/Preview
      // metadata; this does not consume another Model or Source allowance.
      if registered {
        held.construction = Some(
          NativeLocalEffectCaptureConstruction::registered(
            run,
            self._retained_prepared,
            self.first.request,
            self._retained_plan,
            inputs,
          ),
        )
      } else {
        let capture_operation = native_local_effect_capture_operation(
            run,
            self._retained_prepared,
            self.first.request,
            self._retained_plan,
            entry,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
          .require_native_local_effect_proposal(report)
        current.capture_operation = Some(capture_operation)
        if entry == 0 {
          guard self._retained_import_recipes.length() == 2 else {
            refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
          }
          // The first extent is staged. Retain its original before beginning
          // input, then enter the constructor before any metadata callback.
          @local.prepare_installed_effect_capture_recipe_extent(
            "native.mock.file.capture",
            self._retained_import_recipes[0],
          )
          .bind(input => {
            @local.begin_installed_effect_operation_input(
              capture_operation, input,
            )
          })
          .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
          .require_native_local_effect_proposal(report)
          held.construction = Some(
            NativeLocalEffectCaptureConstruction::new(
              capture_operation,
              self._retained_import_recipes[0],
            ),
          )
        }
      }
      if entry == 0 && self.lookup is Some(lookup) {
        // The SAME completed lookup retains actual typed requests. Its key
        // identity is shared by all members; no rows are checked or fetched
        // again and no key/ref or static request is synthesized.
        held._retained_keyed_identity = Some(
          @host.client_keyed_lookup_request_identity(lookup, 16384, 1024, 20)
          .map_err(issue => NativeLocalEffectProposalIssue::Keyed(issue))
          .require_native_local_effect_proposal(report),
        )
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
        if has_result_imports &&
          self.lookup is Some(lookup) &&
          physical_equal(work.graph, self.model_graph()) &&
          @host.client_infer_plan_native_keyed_read_profile(work.graph)
          is Some(_) {
          self.prepare_keyed_model_effect_source_imports(held, lookup, report)
        }
        let construction = held.construction.unwrap()
        let measured = staged_rows is Some(_) &&
          (has_result_imports || registered)
        if registered && !measured {
          refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
        }
        held.measured_model_capture = measured
        if measured {
          construction
          .yield_source_import_workspace()
          .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
          .require_native_local_effect_proposal(report)
        } else if has_result_imports {
          if !construction.finish(report, self._retained_import_recipes[1]) {
            refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
          }
        }
        let acquired = {
          let mut inventory_workspace = 0L
          let before_inventory = if measured {
            Some(source_slots => {
              let frame = @local.installed_effect_imported_model_evidence_frame_capacity(
                source_slots, 1024, 20,
              )
              if construction.prepare_body(report, frame) {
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
          } else {
            None
          }
          let before_body = if measured {
            let cid = @publication.publication_contract_identity(
              self.first.definition,
            )
            Some((kind, geometry) => {
              construction.prepare_body(
                report,
                @local.installed_effect_imported_model_evidence_body_capacity(
                  kind, geometry, cid, inventory_workspace,
                ),
              )
            })
          } else {
            None
          }
          work
          .local_effect_model_acquired_evidence(
            retention,
            16384,
            1024,
            20,
            imports=held.imports,
            before_inventory~,
            before_body~,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Source(issue))
          .require_native_local_effect_proposal(report)
        }
        // Keep the actual returned originals before any later export/target
        // constructor. All members reuse this one semantic Invocation.
        held.acquired = Some(acquired)
        held.invocation = Some(
          @host.client_effect_model_acquired_invocation(acquired),
        )
        held._retained_direct_evidence = @host.client_effect_model_acquired_direct_sources(
          acquired,
        )

        // This proposal path has its own export, row, dependency and Manifest
        // quotes below. Keep the measured Model originals on this operation;
        // its Preview and recovery envelope is used when Preview begins.
        if measured && !registered && !held.uses_measured_model_proposal() {
          let capture = self._retained_import_recipes[1].copy()
          capture[1] = @execution.execution_capacity(0L, 0L).unwrap()
          if !construction.finish(report, capture) {
            refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
          }
        }

        if self.lookup is Some(lookup) {
          guard selected_files is Some(files) &&
            @host.client_infer_plan_native_keyed_read_profile(
              self.model_graph(),
            )
            is Some(profile) else {
            refuse_model_effect_input("LocalOriginalModelKeyedPlanUnavailable")
          }
          let mut physical_source = None
          for file in files {
            for (_, binding) in file._retained_listings {
              if physical_equal(
                  binding._retained_read_profile.contract(),
                  profile,
                ) {
                guard physical_source is None &&
                  binding._retained_read_profile.physical_source_body()
                  is Some(body) else {
                  refuse_model_effect_input(
                    "LocalOriginalModelKeyedPlanUnavailable",
                  )
                }
                physical_source = Some(body)
              }
            }
          }
          guard physical_source is Some(_) else {
            refuse_model_effect_input("LocalOriginalModelKeyedPlanUnavailable")
          }
          let mut table_workspace = 0L
          let before_tables = if measured {
            Some((entries, keys, wires) => {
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
          } else {
            None
          }
          let prepare = fn(capacity : @execution.ExecutionCapacity?) {
            let quote = capacity.bind(value => {
              @execution.execution_capacity(0L, table_workspace).bind(tables => {
                @execution.add_execution_capacity(value, tables)
              })
            })
            construction.prepare_body(report, quote)
          }
          let before_body = if measured {
            Some((bytes, nodes, depth) => {
              prepare(
                native_local_effect_canonical_body_capacity(bytes, nodes, depth),
              )
            })
          } else {
            None
          }
          let before_emit = if measured {
            Some((bytes, nodes, depth, digest) => {
              prepare(
                native_local_effect_lookup_emit_workspace(
                  bytes, nodes, depth, digest,
                ),
              )
            })
          } else {
            None
          }
          let before_measure = if measured {
            Some((live_keys, depth) => {
              prepare(
                native_local_effect_lookup_measure_workspace(live_keys, depth),
              )
            })
          } else {
            None
          }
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
          held._retained_lookup_dependencies = dependencies
          if measured &&
            !construction.retain_lookup_dependency_array(
              report,
              dependencies.capacity(),
            ) {
            refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
          }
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
      let index = selected.unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
      })
      let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap_or_else(() => {
          refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
        },
      )
      let measure_proposal_rows = staged_rows is Some(_) &&
        (has_result_imports || registered)
      let proposal_wire = registered_effect_proposal_wire(
        plan, wire, create_codec, max_capture_bytes,
      )
      let before_metadata = if measure_proposal_rows {
        let construction = held.construction.unwrap()
        guard construction.fund_proposal_export_order(
          report,
          limits,
          staged_rows.unwrap(),
        ) else {
          refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
        }
        Some(construction.export_metadata_funding(report))
      } else {
        None
      }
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
      let construction = if entry == 0 && (has_result_imports || registered) {
        held.construction
      } else {
        None
      }
      let projection_workspace = if measure_proposal_rows {
        let fields = if registered {
          @strategy.captured_effect_create_proposal_assignment_count(plan)
        } else {
          @strategy.captured_effect_proposal_plan_field_only_count(plan)
        }
        fields
        .bind(fields => {
          @local.installed_effect_capture_field_projection_workspace(
            fields,
            proposal_wire.max_depth,
          )
        })
        .map(@execution.execution_capacity_execution_bytes)
      } else {
        None
      }
      // Unknown projectors still need the original fixed scratch alongside
      // the observed export. Field-only projections reserve at their actual
      // entry, after the decoder returns its row and before the first pair.
      let fixed_workspace = if !registered &&
        measure_proposal_rows &&
        projection_workspace is None {
        let fixed = self._retained_import_recipes[1][0]
        @execution.execution_capacity_execution_bytes(fixed) -
        @execution.execution_capacity_retained_bytes(fixed)
      } else {
        0L
      }
      let metadata_workspace = if before_metadata is Some(_) {
        native_local_effect_open_export_metadata(preparation, stream).require_native_local_effect_proposal(
          report,
        )
      } else {
        0L
      }
      let export_funding = construction.map(original => {
        original.export_row_funding(fixed_workspace + metadata_workspace, issue => {
          report(issue)
        })
      })
      let before_emit = if measure_proposal_rows {
        export_funding.map(funding => funding.0)
      } else {
        None
      }
      let before_decode = export_funding.map(funding => funding.1)
      let fund_references = export_funding.map(funding => funding.3)
      let before_encode = construction.map(construction => {
        let row_decode_workspace = export_funding.unwrap().2
        fn(bytes, nodes, depth, prior_text_units) {
          // The exported bytes and decoded row are still held here. Keep
          // their conservative decoder envelope beside the next writer and
          // the changes String when constructing the selector.
          construction.prepare_body(
            report,
            native_effect_proposal_write_workspace(
              row_decode_workspace.val,
              projection_workspace.unwrap_or(0L),
              bytes,
              nodes,
              depth,
              prior_text_units,
            ),
          )
        }
      })
      // The row and its encoded batch are local to this synchronous return.
      // Only the selector/changes pair crosses into the growing member array.
      let next_proposal = fn() raise Error {
        guard @execution.next_completed_output_export_canonical_row(
            stream,
            wire.max_nodes,
            wire.max_depth,
            limits.output_work,
            before_decode~,
            before_emit~,
            before_measure=export_funding.map(funding => funding.0),
            fund_references~,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
          is Some((row_index, _, row)) else {
          return None
        }
        if projection_workspace is Some(workspace) {
          construction
          .unwrap()
          .reserve_proposal_projection(export_funding.unwrap().2.val, workspace)
          .require_native_local_effect_proposal(report)
        }
        Some(
          @strategy.project_captured_effect_proposal_row(
            plan,
            row,
            row_index,
            proposal_wire.max_columns,
            limits.output_work,
            proposal_wire.max_bytes,
            proposal_wire.max_nodes,
            proposal_wire.max_depth,
            before_encode~,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
          .require_native_local_effect_proposal(report),
        )
      }
      while next_proposal() is Some(proposal) {
        if measure_proposal_rows {
          construction
          .unwrap()
          .append_proposal_row(current.rows, proposal)
          .require_native_local_effect_proposal(report)
        } else {
          current.rows.push(proposal)
        }
      }
      let (receipt, _) = @execution.finish_completed_relation_export(
          stream,
          before_finish=before_emit,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report)
      current.receipt = Some(receipt)
      if before_metadata is Some(_) {
        construction
        .unwrap()
        .retain_export_metadata(preparation, receipt)
        .require_native_local_effect_proposal(report)
      }
      if !@strategy.captured_effect_local_result_export_matches_receipt(
          inputs, exported, receipt,
        ) {
        refuse_model_effect_input("LocalOriginalEffectResultUnavailable")
      }
      if measure_proposal_rows {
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
        .unwrap()
        .fund_result_definition(
          self._retained_prepared,
          @strategy.captured_effect_input_stage(input),
          @execution.managed_result_occurrence_name(
            @strategy.captured_effect_input_occurrence(input),
          ),
        )
        .require_native_local_effect_proposal(report)
      }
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
      let funding = if measure_proposal_rows {
        Some(
          construction
          .unwrap()
          .model_result_artifact_funding(report, definition),
        )
      } else {
        None
      }
      let artifact = work
        .local_effect_model_artifact(
          held.materials.unwrap(),
          inputs,
          exported,
          held.acquired.unwrap(),
          definition,
          receipt,
          16384,
          1024,
          20,
          funding~,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
        .require_native_local_effect_proposal(report)
      current._retained_artifact = Some(artifact)
      // The returned row text is live through Relation admission only.
      // Preview borrows its admitted canonical rows, not a second text/tree.
      let snapshot_owner = held.construction.unwrap()
      if measure_proposal_rows {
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
      if measure_proposal_rows {
        // The bare text and its writer are no longer borrowed. On failure
        // the original command retains the temporary extent until cleanup.
        snapshot_owner.return_source_snapshot()
      }
      @strategy.finish_captured_effect_proposal_plan(
        plan,
        current.rows.length(),
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Proposal(issue))
      .require_native_local_effect_proposal(report)
    }
    // The owner requires every declared Result and Effect-consumed Table of
    // the Unit. A consumed subset must not be presented as a whole Manifest.
    self.prepare_model_effect_unit_results(
      held,
      work,
      max_capture_bytes,
      report,
      measure_results=held.measured_model_capture,
    )
    let manifest_funding = if held.measured_model_capture {
      let construction = held.construction.unwrap()
      // The caller's temporary collection coexists with the original
      // issuer's private copy. Reserve it before collecting the borrows.
      let items = held.members.length().to_int64() +
        held.unit_results.length().to_int64()
      let view = @execution.preparation_array_representation(1L, items, true)
        .bind(@execution.preparation_representation_cost)
        .bind(bytes => @execution.execution_capacity(0L, bytes))
      if !construction.prepare_body(report, view) {
        refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
      }
      let mut workspace = 0L
      let fund_inventory = fn(results, headers, artifacts) {
        let capacity = native_local_effect_manifest_inventory(
          results,
          headers,
          artifacts,
          wire.max_nodes,
          wire.max_depth,
        ).bind(inventory => {
          @execution.add_execution_capacity(view.unwrap(), inventory)
        })
        if !construction.prepare_body(report, capacity) {
          return false
        }
        let capacity = capacity.unwrap()
        workspace = @execution.execution_capacity_execution_bytes(capacity) -
          @execution.execution_capacity_retained_bytes(capacity)
        true
      }
      let invocation = held.invocation.unwrap()
      let fund_wire = fn(shape) {
        construction.prepare_body(
          report,
          @local.installed_effect_imported_model_evidence_body_capacity(
            "local_manifest",
            shape,
            @host.client_effect_local_invocation_cid(invocation),
            workspace,
          ),
        )
      }
      Some((fund_inventory, fund_wire))
    } else {
      None
    }
    let artifacts = held.members.map(entry => entry._retained_artifact.unwrap())
    for result in held.unit_results {
      artifacts.push(result.artifact.unwrap())
    }
    held._retained_local_manifest = Some(
      @host.issue_client_effect_local_manifest(
        self._retained_prepared,
        held.invocation.unwrap(),
        artifacts,
        max_capture_bytes,
        wire.max_nodes,
        wire.max_depth,
        funding=manifest_funding,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Manifest(issue))
      .require_native_local_effect_proposal(report),
    )
  })
  self.yield_model_effect_proposal_workspace(journal, has_result_imports, ports)
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::yield_model_effect_proposal_workspace(
  self : Self,
  journal : NativeLocalJournalCapture,
  has_result_imports : Bool,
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
    let yielded = if has_result_imports {
      // The imported Model path has independently selected the warm recipe
      // used by Preview. Its prior proposal scratch has no remaining alias.
      construction.yield_returned_workspace()
    } else {
      construction.yield_operation_workspace()
    }
    yielded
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
