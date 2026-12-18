///|
// Exact public selection only. It neither grants resolution nor supplies a
// signing use, and it never aliases a Run ID or discovers a Checkpoint.
fn local_checkpoint_action_selected(
  matches : @argparse.Matches,
  operation : String,
) -> Bool raise ClientStop {
  guard (operation == "approve" || operation == "reject") &&
    matches.subcommand is Some((actual, child)) &&
    actual == operation else {
    return false
  }
  match optional(child, "checkpoint-id") {
    Some(id) => !id.is_empty() && id.length() <= 65536
    None => false
  }
}

///|
// The exact public selector reaches only the original Host-owned Checkpoint.
// No caller-supplied body, resolution ID, key, Boolean or signature is accepted.
fn LocalCommandPreparationOriginal::answer_checkpoint_by_id_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  operation : String,
  child : @argparse.Matches,
  model_resume : Ref[@local_host.NativeLocalCheckpointSelection?],
) -> String raise ClientStop {
  if operation != "approve" && child.flags.get("wait").unwrap_or(false) {
    stop("LocalCheckpointContinuationUnavailable")
  }
  let settings = configuration.settings
  let id = required(child, "checkpoint-id")
  let lookup = local_host_result(
    capture.lookup_original_checkpoint_by_id_in_original_read(
      settings.principal,
      settings.connection,
      id,
      @env.now().to_double(),
    ),
  )
  let selected = match lookup {
    Ok(Some(value)) => value
    Ok(None) => stop("LocalOriginalCheckpointUnavailable")
    Err(_) => stop("LocalCheckpointReadUnavailable")
  }
  let signer = optional(child, "signer")
  if selected.checkpoint_kind() == @checkpoint.ModelInvocation {
    return self.answer_model_checkpoint_in_original_read(
      capture,
      configuration,
      selected,
      signer,
      operation == "approve",
      model_resume,
    )
  }
  if signer is Some(_) {
    stop("LocalConfiguredCheckpointSignerUnavailable")
  }
  self.restore_checkpoint_review(
    capture,
    configuration,
    selected,
    bind_project_writes=operation == "approve",
  )
  self.resolve_checkpoint_review(capture, configuration, operation)
}

///|
fn LocalCommandPreparationOriginal::answer_model_checkpoint_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  signer : String?,
  approve : Bool,
  model_resume : Ref[@local_host.NativeLocalCheckpointSelection?],
) -> String raise ClientStop {
  guard configuration.model_authorization is Some(authorization) &&
    self.run_observation is Some(observation) &&
    self.host is Some(host) &&
    self.pair is Some(pair) else {
    stop("LocalModelAuthorizationOriginalNotSelected")
  }
  let (run, managed) = local_original_model_store_selection(
    capture, configuration,
  )
  let library = host
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCheckpointReadUnavailable"))
  let store = self.open_run_observation_store(library, managed, run)
  let settings = configuration.settings
  let answered = observation.operation.with_original_checkpoint_read(
    _ => {
      capture
      .answer_registered_model_checkpoint(
        selected,
        authorization,
        settings.principal,
        settings.connection,
        run.namespace_id,
        store,
        signer,
        approve,
      )
      .map_err(issue => {
        match issue {
          @local_host.RegisteredModelAnswerOriginal(original)
          | @local_host.RegisteredModelAnswerCommitUnconfirmed(original) =>
            self.retain_primary(CommandAdoption(original))
          _ => ()
        }
        "LocalCheckpointResolutionUnavailable"
      })
    },
    _ => "LocalCheckpointReadUnavailable",
    issue => {
      self.retain_primary(CommandStoreOperation(issue))
      "LocalCheckpointReadReturnUnavailable"
    },
  )
  let answer = match answered {
    Ok(value) => value
    Err(message) => stop(message)
  }
  let (_, continuation) = local_host_result(
    selected.project_configured_answer(answer),
  )
  model_resume.val = continuation
  if continuation is Some(_) {
    return ""
  }
  match answer {
    @run_host.CommittedCheckpointAnswer(decision) => decision.state.wire
    @run_host.DuplicateCheckpointAnswer(_, _, _, _, _, _) =>
      stop("LocalCheckpointAlreadyAnswered")
    @run_host.ConflictingCheckpointAnswer =>
      stop("LocalCheckpointAnswerConflict")
    @run_host.ExpiredCheckpointAnswer => stop("LocalCheckpointExpired")
  }
}

///|
// The existing public ref commits only matched already-held publication
// evidence. A ref supplies identity and never approves or dispatches a row.
fn LocalCommandPreparationOriginal::reconcile_saved_file_by_ref(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  input_root : String,
  child : @argparse.Matches,
  model_resume : Ref[@local_host.NativeLocalCheckpointSelection?],
) -> String raise ClientStop {
  let reference = json_file(input_root, required(child, "ref-file"), 4096L)
  guard wire_run_ref_shape(reference) &&
    reference is Object(fields) &&
    json_text(fields, "namespaceId") is Some(namespace_id) &&
    json_text(fields, "authorityScopeCid") is Some(scope) &&
    json_text(fields, "runDefinitionCid") is Some(definition) &&
    configuration.settings.run_file is Some(run_file) else {
    stop("LocalOriginalRunReferenceMismatch")
  }
  let run = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  if run.namespace_id != namespace_id {
    stop("LocalOriginalRunReferenceMismatch")
  }
  if self.reconcile_cancelled_effect_save(
      capture, configuration, scope, namespace_id, definition,
    )
    is Some(wire) {
    return wire
  }
  let settings = configuration.settings
  let selected = local_host_result(
    capture.lookup_resuming_checkpoint_for_run_in_original_read(
      settings.principal,
      settings.connection,
      scope,
      definition,
      @env.now().to_double(),
    ),
  )
  if selected.checkpoint_kind() == @checkpoint.ModelInvocation {
    model_resume.val = Some(selected)
    return ""
  }
  guard selected.checkpoint_kind() == @checkpoint.EffectSet else {
    stop(local_host_issue(Journal(ForeignRun)))
  }
  self.restore_checkpoint_review(
    capture,
    configuration,
    selected,
    bind_project_writes=false,
  )
  self.resolve_checkpoint_review(capture, configuration, "reconcile")
}

///|
// The actual cold command retains its original reader BEFORE restoration. It
// opens only the already existing bound Store, never Program/Model inputs or
// a replacement Run. Signing/admission remain separate from this read step.
fn LocalCommandPreparationOriginal::restore_checkpoint_review(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  bind_project_writes~ : Bool = true,
) -> Unit raise ClientStop {
  native_timing_begin(38)
  defer native_timing_end(38)
  guard self.journal is Some(actual) &&
    physical_equal(actual, capture) &&
    self.run_observation is Some(observation) &&
    observation.saved_effect_review is None &&
    self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.runtime is Some(runtime) &&
    self.saved_observation_business_disjoint() &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed else {
    stop("LocalCheckpointReadUnavailable")
  }
  let settings = configuration.settings
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  local_host_result(
    capture.bind_packaged_runtime_in_original_read(
      runtime,
      settings.principal,
      settings.connection,
      configuration.environment_name,
      run_file,
      "runtime.json",
    ),
  )
  |> ignore
  // Only current implementation metadata is selected here. The Saved
  // Program/Model/Result is restored independently below, never recomputed.
  // The original Runtime/Read/authority supplies the actual installation.
  if bind_project_writes {
    self.bind_project_mock_runtime(runtime, capture, settings.principal)
  }
  let body = local_host_result(
    capture.selected_configuration_in_original_read(run_file),
  )
  let installation = configuration.run_installation(run_file, body)
  let managed = local_host_result(capture.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  let sqlite = host
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCheckpointReadUnavailable"))
  let store = self.open_run_observation_store(sqlite, managed, installation)
  local_host_result(
    capture.recover_expired_effect_review_in_original_read(
      store,
      installation.namespace_id,
      @env.now().reinterpret_as_int64(),
      selected,
    ),
  )
  |> ignore
  let reader = local_host_result(
    capture.prepare_saved_effect_review(
      store,
      selected,
      settings.principal,
      settings.connection,
      installation.namespace_id,
    ),
  )
  observation.saved_effect_review = Some(reader)
  local_host_result(reader.restore_in_original_read(@env.now().to_double()))
  |> ignore
}

///|
// One existing command, Request and captured Read. No Program/Model replay,
// new Root, supplied permission or standalone signing/Store owner is created.
fn LocalCommandPreparationOriginal::resolve_checkpoint_review(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  operation : String,
) -> String raise ClientStop {
  guard self.journal is Some(actual) &&
    physical_equal(actual, capture) &&
    self.run_observation is Some(observation) &&
    observation.saved_effect_review is Some(review) &&
    observation.effect_resume is None &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed else {
    stop("LocalCheckpointReadUnavailable")
  }
  let journal = observation.operation
  let settings = configuration.settings
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  let body = local_host_result(
    capture.selected_configuration_in_original_read(run_file),
  )
  let installation = configuration.run_installation(run_file, body)
  let policy = @run_host.client_standard_effect_computation_limits()
  let compilation = policy.program.checking.compilation
  let sequence = @run_host.client_standard_values_sequence_limits()
  let wire_limits : @checkpoint.WireLimits = {
    max_wire_bytes: native_mock_effect_record_bytes(installation),
    max_nodes: policy.effects.max_admission_nodes,
    max_depth: policy.effects.max_admission_depth,
  }
  let retain = fn(issue : @local_host.NativeSavedEffectApprovalCaptureIssue) {
    match issue {
      CheckpointObservation(original) | Restore(original) =>
        self.retain_primary(CommandAdoption(original))
      BeginRead(original) | ReturnRead(original) =>
        self.retain_primary(CommandStoreOperation(original))
    }
  }
  let capacity = match
    review.prepare_saved_approval_capture_in_original_read(
      journal,
      () => @env.now().to_double(),
      wire_limits,
      retain,
    ) {
    Ok(value) => value
    Err(CheckpointObservation(issue)) => local_host_result(Err(issue))
    Err(BeginRead(issue)) =>
      command_preparation_result(Err(CommandStoreOperation(issue)))
    Err(Restore(_) as issue) => {
      retain(issue)
      stop("LocalCheckpointOriginalUnavailable")
    }
    Err(ReturnRead(_) as issue) => {
      retain(issue)
      stop("LocalCheckpointReadReturnUnavailable")
    }
  }
  command_preparation_result(
    self.prepare_saved_effect_construction_capacity(capture, capacity),
  )
  review
  .prepare_saved_effect_file_entry_in_original_read()
  .map_err(issue => CommandSavedFileResume(issue))
  |> command_preparation_result
  self.prepare_saved_effect_file_entry(capacity)
  let work = self.business.unwrap().saved_effect_files.unwrap()
  let material_limits : @run_host.ClientValuesRunMaterialsLimits = {
    preparation: policy.program,
    sequence,
    max_sequence_steps: compilation.structure.steps,
    max_sequence_work: compilation.work,
    max_evidence_bytes: compilation.artifacts.bytes,
    max_evidence_nodes: compilation.artifacts.nodes,
    max_evidence_depth: compilation.artifacts.depth,
  }
  self.with_business_request(capture, () => {
    let constructed = review.construct_approval_in_entered_constructor(
      work.entry.unwrap(),
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      native_request_manifests,
      material_limits,
      policy,
      wire_limits,
      input => {
        self.prepare_saved_effect_compiler_placement(
          work, input, material_limits,
        )
      },
      request_value_policies=match self.project {
        Some(project) =>
          project.mock_declarations.map(original => {
            computation => {
              local_saved_effect_request_value_policies(
                computation,
                compilation,
                inventory => {
                  self.reserve_saved_effect_policy_inventory(work, inventory)
                },
                subject => {
                  original.verify_restored_static_request_policy(subject)
                },
              )
            }
          })
        None => None
      },
      publication_required=operation == "approve" || operation == "reconcile",
    )
    if review.restored_material_issue() is Some(issue) {
      self.retain_primary(CommandBusinessEffectAcceptance(issue))
    }
    if constructed is Err(issue) {
      self.retain_primary(CommandAdoption(issue))
    }
  })
  local_host_result(review.observe_checkpoint_before_approval_read(journal))
  |> ignore
  let answer = journal.with_original_checkpoint_read(
    approval_read => {
      try {
        match
          review.complete_approval_restoration_in_original_read(
            @env.now().to_double(),
            approval_read,
          ) {
          Ok(_) => ()
          Err(issue) => {
            self.retain_primary(CommandAdoption(issue))
            stop("LocalCheckpointOriginalUnavailable")
          }
        }
        if operation == "reconcile" {
          match review.restore_effect_settlement_in_original_read("host.json") {
            Ok(continuation) => observation.effect_resume = Some(continuation)
            Err(issue) => {
              self.retain_primary(CommandSavedResolution(issue))
              stop("LocalPublicationNeedsReconciliation")
            }
          }
          Ok(None)
        } else {
          let record = if operation == "approve" {
            match review.resolve_initial_resume_in_original_read("host.json") {
              Ok((record, continuation)) => {
                // This is the SAME acknowledged Resolution and retained Saved
                // original. Keep the continuation on the existing command before
                // any fallible subsequent claim, request projection or physical IO.
                observation.effect_resume = Some(continuation)
                record
              }
              Err(issue) => {
                self.retain_primary(CommandSavedResolution(issue))
                stop("LocalCheckpointResolutionUnavailable")
              }
            }
          } else {
            match
              review.resolve_initial_in_original_read(operation, "host.json") {
              Ok(value) => value
              Err(issue) => {
                self.retain_primary(CommandSavedResolution(issue))
                stop("LocalCheckpointResolutionUnavailable")
              }
            }
          }
          let state = @local_host.native_client_run_checkpoint_state(record).unwrap_or_else(() => {
              stop("LocalCheckpointStateUnavailable")
            },
          )
          Ok(Some(state.wire))
        }
      } catch {
        ClientStop(message) => Err(message)
      }
    },
    issue => {
      let _ : Unit = command_preparation_result(
        Err(CommandStoreOperation(issue)),
      ) catch {
        ClientStop(message) => return message
      }
      "LocalCheckpointReadUnavailable"
    },
    issue => {
      self.retain_primary(CommandStoreOperation(issue))
      "LocalCheckpointReadReturnUnavailable"
    },
  )
  match answer {
    Ok(None) => {
      guard observation.effect_resume is Some(continuation) &&
        observation.store is Some(store) &&
        observation.selected_namespace == Some(installation.namespace_id) &&
        observation.root_bridge is Some(bridge) &&
        store.matches_original_operation(bridge) &&
        capture.original_host() is Some(host) &&
        self.business is Some(business) else {
        stop("LocalPublicationNeedsReconciliation")
      }
      let materials = continuation
        .application_original_in_original_read()
        .unwrap_or_else(() => stop("LocalPublicationNeedsReconciliation"))
        .run_materials()
      let identity = materials.request.unwrap_or_else(() => {
        stop("LocalPublicationNeedsReconciliation")
      })
      let publisher = match
        host.bind_original_run_publisher(
          observation.operation,
          settings.principal,
          settings.connection,
          identity,
          materials.run_definition,
          run_file,
          store,
          journal_operation=Some(observation.operation),
        ) {
        Ok(value) => value
        Err(issue) => {
          self.retain_primary(CommandSavedEffectPublication(Publisher(issue)))
          stop("LocalPublicationNeedsReconciliation")
        }
      }
      business.publication_publisher = Some(publisher)
      match
        continuation.settle_recovered_file_effect_in_original_read(
          publisher,
          local_utc_now(),
        ) {
        Ok(value) => value.wire()
        Err(issue) => {
          self.retain_primary(CommandSavedEffectPublication(issue))
          stop("LocalPublicationNeedsReconciliation")
        }
      }
    }
    Ok(Some(wire)) => {
      if operation == "approve" &&
        self.business is Some(business) &&
        business.profile.kind == SavedEffectApply {
        let continuation = observation.effect_resume.unwrap_or_else(() => {
          stop("LocalCheckpointOriginalUnavailable")
        })
        let original = continuation
          .application_original_in_original_read()
          .unwrap_or_else(() => stop("LocalCheckpointOriginalUnavailable"))
        let completed = @publication.client_run_approved_effect(
          next => {
            let progress : @publication.ClientEffectDispatchProgress[String] = try {
              if self.saved_effect_file_constructor_capacity(original)
                is Some((capacity, raw)) {
                let capacity = saved_effect_file_application_capacity(
                  business.saved_effect_rows.length(),
                  capacity,
                  0L,
                ).unwrap_or_else(() => {
                  stop("LocalOriginalEffectCapacityUnavailable")
                })
                command_preparation_result(
                  self.prepare_saved_effect_capacity(capture, capacity),
                )
                // Retain the one physical Store and its exact Read/SQLite route.
                // The publisher separately binds this resumed Run's current Account;
                // observation custody itself supplies no publication authority.
                guard observation.effect_resume is Some(actual) &&
                  physical_equal(actual, continuation) &&
                  observation.selected_namespace ==
                  Some(installation.namespace_id) &&
                  observation.store is Some(store) &&
                  observation.root_bridge is Some(bridge) &&
                  store.matches_original_operation(bridge) &&
                  store.retained_data_current() is Ok(_) else {
                  stop("LocalSavedEffectPublicationUnavailable")
                }
                local_host_result(capture.check_current_in_original_read())
                |> ignore
                self.apply_saved_effect_files(
                  capture, continuation, capacity, raw,
                )
              }
              @publication.ExecutionAdvanced
            } catch {
              ClientStop(message) => @publication.ExecutionInterrupted(message)
            }
            next(progress)
          },
          {
            read_receipts: () => {
              business.saved_effect_files.unwrap_or_else(() => {
                stop("LocalSavedEffectPublicationUnavailable")
              })
            },
            settle_unpublished: None,
            publish: work => {
              self.publish_saved_effect_files(
                capture, configuration, installation, continuation, work,
              )
            },
          },
          None,
          outcome => outcome,
        ) catch {
          ClientStop(message) => stop(message)
          _ => stop("LocalSavedEffectPublicationUnavailable")
        }
        return match completed {
          @publication.Completed(value) => value
          @publication.DispatchFailed(message) => stop(message)
          @publication.CompletionFailed(_, _) | @publication.RepeatDeferral =>
            stop("LocalSavedEffectPublicationUnavailable")
        }
      }
      wire
    }
    Err(message) => stop(message)
  }
}

///|
// Select only the already declared current implementation of the exact Saved
// member. No Program text classifier, new Mapping, copied key, grant or IO.
// This is the file constructor prefix only. The actual application must add
// retained requests/ACKs/receipts and publication overlap before activation;
// it cannot expose this prefix as a complete Run or physical backing proof.
fn LocalCommandPreparationOriginal::saved_effect_file_constructor_capacity(
  self : Self,
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
) -> (@execution.ExecutionCapacity, Int64)? raise ClientStop {
  guard self.project is Some(project) &&
    project.mock_declarations is Some(mock) &&
    !mock.closing &&
    !mock.retired &&
    mock.model_failure is None &&
    mock.write_installations is Some(installations) &&
    self.business is Some(business) &&
    business.profile.kind == SavedEffectApply &&
    business.saved_effect_rows.is_empty() &&
    self.run_observation is Some(observation) &&
    observation.effect_resume is Some(continuation) else {
    stop("LocalOriginalEffectInstallationUnavailable")
  }
  let materials = original.run_materials()
  let preview = original.effect_preview()
  let headers = @checked.effect_program_static_headers(
    @run_host.prepared_client_effect_computation_candidate(materials.prepared),
  )
  let policy = @run_host.client_standard_effect_computation_limits()
  let mut demand : (@execution.ExecutionCapacity, Int64)? = None
  for member_index in 0..<@publication.effect_preview_member_count(preview) {
    guard @publication.effect_preview_member_effect_id(preview, member_index)
      is Some(effect_id) &&
      @syntax.effect_header_at(headers, member_index) is Some(header) &&
      @syntax.effect_header_id(header) == effect_id &&
      @publication.effect_preview_row_count(preview, member_index) is Some(rows) else {
      stop("LocalOriginalEffectInstallationUnavailable")
    }
    let descriptor = @run_host.client_effect_member_descriptor(
      materials.prepared,
      @syntax.effect_header_stage(header),
      effect_id,
      policy.effects.max_work,
    ).unwrap_or_else(() => stop("LocalOriginalEffectInstallationUnavailable"))
    let deleting = descriptor.2 == "delete"
    guard descriptor.0 == member_index &&
      @publication.effect_preview_member_kind(preview, member_index) ==
      Some(descriptor.2) &&
      @publication.effect_preview_member_source_binding_cid(
        preview, member_index,
      )
      is Some(binding_cid) &&
      @publication.effect_preview_member_resolved_contract(
        preview, member_index,
      )
      is Some(@publication.Mapping(reference, mapping_cid)) &&
      reference == descriptor.4 &&
      mapping_cid == descriptor.5 &&
      installations
      .iter()
      .find_first(value => {
        value.matches_file_operation(descriptor.2) &&
        value.binding == binding_cid &&
        value.target == descriptor.3 &&
        value.write.mapping.mapping_ref == reference &&
        value.write.mapping.mapping_cid == mapping_cid
      })
      is Some(installation) &&
      installation._retained_source._retained_rows
      .iter()
      .find_first(value => {
        value.view.resource == installation.write.mapping.resource
      })
      is Some(row_binding) else {
      stop("LocalOriginalEffectInstallationUnavailable")
    }
    if rows == 0 {
      continue
    }
    for row_ordinal in 0..<rows {
      let mut retained_units = 0L
      for prior in business.saved_effect_rows {
        for
          text in [
            prior.request_wire,
            prior.request_cid,
            prior.target_cid,
            prior.outcome_template,
            prior.identity,
            prior.changes_wire,
            prior.version,
          ] {
          retained_units = @execution.checked_preparation_add_product(
            retained_units,
            text.length().to_int64(),
            1L,
          ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
        }
      }
      let (request_wire, request_cid, identity, changes_wire, version) = continuation
        .prepare_application_file_request_in_original_read(
          member_index,
          row_ordinal,
          installation.binding,
          installation.write.mapping.mapping_cid,
          retained_units,
          business.saved_effect_rows.length(),
          {
            max_wire_bytes: @local_host.local_project_mock_relation_wire_bytes,
            max_nodes: @local_host.local_project_mock_relation_wire_nodes,
            max_depth: @local_host.local_project_mock_relation_wire_depth,
          },
          ordered_key=row_binding.provider.has_ordered_key(),
        )
        .unwrap_or_else(() => stop("LocalOriginalEffectRequestUnavailable"))
      // Prepare every immutable response/target frame BEFORE the durable
      // dispatch and physical Writer. Oversized DATA cannot first fail to
      // encode only after a real file replacement.
      let original_row = original
        .ordered_row_original(member_index, row_ordinal)
        .unwrap_or_else(() => stop("LocalOriginalEffectRowUnavailable"))
      let selected_fields = installation.write.mapping.write_fields
      if deleting {
        guard selected_fields.is_empty() && changes_wire.is_empty() else {
          stop("LocalOriginalEffectRequestUnavailable")
        }
      } else {
        guard @canonical.object_field(original_row, "intended_changes")
          is Some(intended) &&
          @canonical.object_field(intended, "value") is Some(changes) &&
          @canonical.object_field_count(changes) ==
          Some(selected_fields.length()) &&
          selected_fields.all(name => {
            @canonical.object_field(changes, name) is Some(_)
          }) else {
          stop("LocalOriginalEffectRequestUnavailable")
        }
      }
      let target = @canonical.object_field(original_row, "target_row_identity")
      let selector = if descriptor.2 == "create" {
        // The restored key is the fixed ASCII digest derived from this same
        // Preview. Its content/occurrence remains the logical row identity.
        "\"" + identity + "\""
      } else if row_binding.provider.has_ordered_key() {
        // The approved ordered correlation is already a canonical tuple.
        identity
      } else {
        @canonical.stringify_value(
          target.unwrap_or_else(() => stop("LocalOriginalEffectRowUnavailable")),
          @local_host.local_project_mock_relation_wire_bytes,
          @local_host.local_project_mock_relation_wire_nodes,
          @local_host.local_project_mock_relation_wire_depth,
        ) catch {
          _ => stop("LocalOriginalEffectRowUnavailable")
        }
      }
      let selected = row_binding._retained_selection
      let target_cid = @publication.effect_file_target_cid(
        installation.binding,
        selected.directory,
        selected.name,
        selected.resource,
        selector,
        row_binding.limits.page.max_bytes,
        row_binding.limits.page.max_nodes,
        row_binding.limits.page.max_depth,
      ).unwrap_or_else(() => stop("LocalOriginalEffectTargetUnavailable"))
      let outcome_template = saved_effect_file_outcome_wire(
        identity,
        if row_binding.provider.has_ordered_key() {
          target
        } else {
          None
        },
        row_binding.limits.page,
      ).unwrap_or_else(() => stop("LocalOriginalEffectOutcomeUnavailable"))
      // Retain before any later constructor or scope return can fail.
      let prepared_row : LocalNativeSavedEffectFileRow = {
        _retained_member_index: member_index,
        _retained_row_ordinal: row_ordinal,
        _retained_installation: installation,
        _retained_row_binding: row_binding,
        request_wire,
        request_cid,
        target_cid,
        outcome_template,
        identity,
        changes_wire,
        version,
      }
      business.saved_effect_rows.push(prepared_row)
      let (physical, raw) = prepared_row
        .file_write_construction(None)
        .unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
      demand = Some(
        match demand {
          None => (physical, raw)
          Some((prior, prior_raw)) =>
            (
              native_mock_effect_capacity_envelope(prior, physical).unwrap_or_else(() => {
                  stop("LocalOriginalEffectCapacityUnavailable")
                },
              ),
              Int64::max(prior_raw, raw),
            )
        },
      )
    }
  }
  // Explicit no-file-call inventory, not a successful missing constructor.
  // Zero rows still require the later original Set/Run/publication chain.
  demand
}
