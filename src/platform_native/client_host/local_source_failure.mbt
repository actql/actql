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
pub fn original_local_source_failure_pending(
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
pub fn finish_original_local_source_failure(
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
/// Resume only the original failed acquisition after its physical close.
/// Once the terminal Write has been attempted, the Journal owns its outcome.
fn NativeLocalJournalCapture::defer_late_source_failure(
  self : Self,
  operation : NativeLocalStoreOperation,
  managed : @local.ClientInstalledManagedRun,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : () -> String,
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
        attempted.val = true
        if cancelled {
          self.finish_original_pure_cancelled(publisher, reference, compiled)
          |> ignore
        } else {
          self.retain_original_work_failure_in_original_read(
            start,
            publisher,
            reference,
            compiled,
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
/// Retain the original unpublished Run observation. A pending return keeps
/// physical stop unknown. The Store has returned Business before this Write.
fn NativeLocalJournalCapture::retain_original_work_failure_in_original_read(
  self : Self,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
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
              @host.client_compiled_run_result_names(compiled),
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
