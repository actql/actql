///|
struct NativeLocalSourceAcquisitionFailure {
  managed : @local.ClientInstalledManagedRun
  mut managed_return : Result[Unit, @local.ClientInstalledManagedRunIssue]?
  finish : (Result[Unit, @local.ClientInstalledManagedRunIssue]) -> Bool
}

///|
fn retire_late_source_acquisition(
  pending : NativeLocalSourceAcquisitionFailure?,
) -> Unit {
  if pending is Some(failure) {
    failure.managed_return = Some(
      @local.retire_installed_managed_run(failure.managed),
    )
  }
}

///|
fn original_local_source_failure_pending(
  resident : NativeLocalResidentSourceRun,
  file : NativeLocalFileRun,
) -> Bool {
  resident.acquisition_failure is Some(_) || file.acquisition_failure is Some(_)
}

///|
fn finish_late_source_acquisition(
  pending : NativeLocalSourceAcquisitionFailure?,
  clear : () -> Unit,
) -> Bool {
  guard pending is Some(failure) else { return true }
  guard failure.managed_return is Some(returned) && (failure.finish)(returned) else {
    return false
  }
  clear()
  true
}

///|
/// The caller has returned the execution scope and still holds the Store.
fn finish_original_local_source_failure(
  resident : NativeLocalResidentSourceRun,
  file : NativeLocalFileRun,
) -> Bool {
  finish_late_source_acquisition(resident.acquisition_failure, () => {
    resident.acquisition_failure = None
  }) &&
  finish_late_source_acquisition(file.acquisition_failure, () => {
    file.acquisition_failure = None
  })
}

///|
/// Resume only the original failed work after its physical close.
/// Placed tasks retain the same owner until the terminal Write is confirmed.
fn NativeLocalJournalCapture::defer_late_source_failure(
  self : Self,
  operation : NativeLocalStoreOperation,
  managed : @local.ClientInstalledManagedRun,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : () -> String,
  placed~ : Bool = false,
) -> NativeLocalSourceAcquisitionFailure {
  let cancelled = operation.receiver.source_control
    .map(control => control.stop_requested)
    .unwrap_or(false)
  let attempted = Ref(false)
  let finish = returned => {
    if attempted.val {
      return true
    }
    self.with_original_read(_ => {
      if finish_stopped_source_execution(operation, managed, returned) {
        if placed {
          return self.finish_returned_placed_source_in_original_read(
            start,
            publisher,
            reference,
            compiled,
            now(),
          )
        }
        attempted.val = true
        if cancelled {
          self.finish_original_pure_cancelled(publisher, reference, compiled)
          |> ignore
        } else {
          self.retain_original_work_failure_in_original_read(
            start,
            publisher,
            reference,
            @host.client_compiled_run_result_names(compiled),
            now(),
          )
          |> ignore
        }
        true
      } else {
        false
      }
    })
    is Ok(true)
  }
  { managed, managed_return: None, finish, }
}

///|
priv enum NativeReturnedPlacedSource {
  AlreadyTerminal
  Cancelled
  Failed
}

///|
/// The failed Work and its managed loan have both returned. Observe the same
/// original Submission again because cancellation or a terminal Write may
/// have committed while its Remote Site was returning custody.
fn NativeLocalJournalCapture::finish_returned_placed_source_in_original_read(
  self : Self,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : String,
) -> Bool {
  let observation = self.with_original_journal_queries((host, queries) => {
    let journal = host.journal
    let reads = queries.operation_access().reads
    self
    .current_original_adoption_material(host, queries)
    .bind(material => {
      guard publisher.authority.current_with_material_for(
        journal,
        start.request,
        material,
      ) else {
        return Err(Journal(AuthorizationDenied))
      }
      queries.with_original_journal_snapshot(reads, () => {
        journal
        .observe_returned_placed_source(
          start,
          reference,
          publisher.store_binding,
          reads,
        )
        .map_err(issue => Journal(issue))
      })
    })
  })
  match observation {
    Ok(AlreadyTerminal) => true
    Ok(Cancelled) =>
      self.finish_original_pure_cancelled(publisher, reference, compiled)
      is Ok(_)
    Ok(Failed) =>
      self.retain_original_work_failure_in_original_read(
        start,
        publisher,
        reference,
        @host.client_compiled_run_result_names(compiled),
        now,
      )
      is Ok(_)
    Err(_) => false
  }
}

///|
fn NativeClientRunJournal::observe_returned_placed_source(
  self : Self,
  start : NativeClientWorkFirstStart,
  reference : NativeClientSubmissionReference,
  store_binding : String,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeReturnedPlacedSource, NativeClientRunJournalIssue] {
  guard physical_equal(start.journal, self) else { return Err(ForeignRun) }
  self.invalidate_operation_run()
  self.invalidate_operation_submission()
  let (original, run) = match
    self.saved_run_state_locked(reference, start.request, reads=Some(reads)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.physical_start_claimed &&
    run.revision >= start.observed_revision &&
    @publication.publication_contract_identity(run.definition) ==
    start.definition_cid &&
    run.publication_binding == Some(store_binding) else {
    return Err(CustodyLost)
  }
  if original.restored_state_original is Some(saved) &&
    saved.resolve() is Ok(state) &&
    state.is_unpublished_terminal() {
    Ok(AlreadyTerminal)
  } else if run.cancellation_requested() {
    Ok(Cancelled)
  } else {
    Ok(Failed)
  }
}

///|
/// Retain the original unpublished Run observation. A pending return keeps
/// physical stop unknown. The Store has returned Business before this Write.
fn NativeLocalJournalCapture::retain_original_work_failure_in_original_read(
  self : Self,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  result_names : Array[String],
  observed_at : String,
  execution_unknown~ : Bool = false,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  let max_wire = 65536
  let max_nodes = 8192
  let max_depth = 64
  self
  .prepare_unpublished_terminal_state_construction(
    max_wire, max_nodes, max_depth,
  )
  .bind(_ => {
    self.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => {
      let journal = host.journal
      let reads = Some(operations.reads)
      // A cleanup Read has its own admitted material. Keep the same publisher,
      // request and Store while using the material from this Read.
      let publisher = {
        ..publisher,
        authority: { ..publisher.authority, material: Some(material), },
      }
      journal
      .transaction_with_reads(
        () => {
          journal.invalidate_operation_record()
          let current = () => {
            publisher.current_in_owned_transaction() &&
            self.operation_account(host, material, {
              principal: publisher.authority.principal,
              connection: publisher.authority.connection,
              resource: "run",
              operation: "submit",
            })
            is Ok(@authorization.Allow(_))
          }
          let (original, run) = match
            journal.saved_run_state_locked(reference, start.request, reads~) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          // A saved terminal can change the Submission without advancing
          // the Run's control revision, so both originals matter here.
          guard run.revision == start.observed_revision &&
            run.work_control(!execution_unknown) is Some(control) &&
            original.run_state_original is None &&
            original.run_state_observation == Some((0L, None)) else {
            return Err(CustodyLost)
          }
          let publication = match
            install_native_client_cancellation_publication(
              publisher.store,
              publisher.namespace_id,
              max_wire,
              max_nodes,
              max_depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard publication.binding == run.publication_binding else {
            return Err(CustodyLost)
          }
          match (publication.observe)(run, operations) {
            Ok(false) => ()
            Ok(true) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          guard @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
            @publication.issue_effect_free_unpublished_run_state_wire(
              run_id,
              observed_at,
              result_names,
              run.dispatch_reserved,
              false,
              max_wire,
              max_nodes,
              max_depth,
              observed_terminal_outcome=if execution_unknown {
                None
              } else {
                Some(Failed)
              },
              execution_unknown~,
            )
            is Ok(wire) else {
            return Err(CustodyLost)
          }
          journal.retain_run_state_locked(
            original,
            run,
            wire,
            None,
            current,
            operations~,
            control=Some(control),
          )
        },
        reads~,
      )
      .map_err(issue => Journal(issue))
    })
  })
}

///|
/// Publish the failed observation on the same started Run. Preserve a Model
/// transport outcome before returning the physical children that prove it.
fn[ScopeIssue] NativeLocalFileEffectWork::retain_failed_file_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  start : NativeClientWorkFirstStart,
  run : @local.ClientInstalledManagedRun,
  models : Array[NativeClientMockModelWork],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit {
  self.read_lifetime.stop()
  let (principal, connection) = policy.subjects()
  guard journal.opening is JournalAcquired(host) &&
    host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      self.first.request,
      self.first.definition,
      policy.run_installation_name(),
      store,
      sdk_policy=policy.sdk_publication_store().map(_ => policy),
    )
    is Ok(publisher) else {
    return
  }
  let at = (ports.clock)()
  let model = models.get(0)
  let observed_model = match (model, @values.timestamp_epoch_milliseconds(at)) {
    (Some(work), Some(now)) =>
      work.observe_original_http_terminal(
        Some(publisher),
        reference,
        connection,
        () => at,
        () => now.to_double(),
        _ => (),
        observe => observe(),
      )
      is Some(Ok(_))
    _ => false
  }
  // A stopped receiver without an acknowledged settlement is still an
  // entered call whose outcome may be unknown.
  let unsettled_call = model is Some(work) &&
    work.entry_recorded &&
    !(work.active is Some(active) &&
    @infer.execution_stopped(active) &&
    !@infer.unknown_calls(active))
  let returned = ports.with_request(journal, () => {
    self.close_request(Some(run), models) is Ok(true)
  }) catch {
    _ => false
  }
  if observed_model {
    return
  }
  let prepared = self._retained_prepared
  let names = []
  for index in 0..<@host.prepared_client_effect_result_count(prepared) {
    if @host.prepared_client_effect_result_name(prepared, index) is Some(name) {
      names.push(name)
    }
  }
  journal.retain_original_work_failure_in_original_read(
    start,
    publisher,
    reference,
    names,
    at,
    execution_unknown=unsettled_call || !returned,
  )
  |> ignore
}
