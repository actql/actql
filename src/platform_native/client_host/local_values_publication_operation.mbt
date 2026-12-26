///|
// Closed Values setup only: the same operation brackets the Journal binding,
// without wrapping an entire Store body in a SQLite scope.
fn NativeLocalValuesOriginalAccess::bind_publication(
  self : NativeLocalValuesOriginalAccess,
  binding : String,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  self.in_original_read(
    (operations, current) => {
      self.host.journal
      .bind_publication_with_authorization(
        self.request,
        binding,
        () => {
          current().map_err(issue => {
            issue.journal_authorization_issue(AuthorizationDenied)
          })
        },
        operations,
      )
      .map_err(issue => issue.values_authorization_issue())
    },
    source~,
  )
}

///|
fn NativeClientBorrowedJournalWrite::publication_commit(
  self : Self,
  atomic_publication : Bool,
  independent : () -> NativeClientPublicationFenceResult,
  borrowed : (NativeClientBorrowedJournalWrite) -> NativeClientPublicationFenceResult,
) -> () -> NativeClientPublicationFenceResult {
  if atomic_publication {
    () => borrowed(self)
  } else {
    independent
  }
}

///|
// The Journal fence lends its already entered Write to combined publication.
fn NativeLocalValuesOriginalAccess::fence_publication(
  self : NativeLocalValuesOriginalAccess,
  definition : @publication.PublicationContract,
  binding : String,
  independent : () -> NativeClientPublicationFenceResult,
  borrowed : (NativeClientBorrowedJournalWrite) -> NativeClientPublicationFenceResult,
  atomic_publication~ : Bool = false,
  terminal~ : NativeAtomicValuesTerminal? = None,
  recheck_values_account~ : Bool = false,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
) -> NativeClientPublicationFenceResult {
  let receiver = self.operation.receiver
  guard receiver.domain is StoreBusinessDomain(execution) &&
    self.operation.bridge is Some(bridge) &&
    receiver.ready &&
    !receiver.closed &&
    !receiver.closing &&
    !receiver.borrowed_read &&
    receiver.primary is None &&
    receiver.capture.read_operation.is_entered() &&
    bridge.pending_scope() is Ok(false) else {
    self.retain(OriginalOperation(None, StoreOperationUnavailable)) |> ignore
    return Err(@native_publication.CommitFenceUnavailable)
  }
  let (_, original) = match receiver.originals(receiver.library, false) {
    Ok(value) => value
    Err(issue) => {
      self.retain(OriginalOperation(None, issue)) |> ignore
      return Err(@native_publication.CommitFenceUnavailable)
    }
  }
  guard original.store_operation is None &&
    original.active_phase is Some(@arena.HostRead) &&
    original.host.observe_local_host_consuming_read_scope(
      original.pair,
      original.read,
    )
    is Ok(@arena.ReadEntered) &&
    original.host.observe_domain_retained_execution_scope(execution)
    is Ok(@resources.RetainedReadUnentered) else {
    self.retain(OriginalOperation(None, StoreOperationUnavailable)) |> ignore
    return Err(@native_publication.CommitFenceUnavailable)
  }
  let output : Ref[NativeClientPublicationFenceResult?] = Ref(None)
  let capture = receiver.capture
  let fence = fn(
    host : NativeLocalHostConnection,
    queries : NativeLocalJournalReadQueries,
    commit : () -> NativeClientPublicationFenceResult,
    confirmation : Ref[NativeJournalPublicationConfirmation?],
  ) -> Result[Unit, NativeLocalAdoptionIssue] {
    let material = match
      capture.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !physical_equal(host, self.host) {
      return Err(CustodyLost)
    }
    let current = () => {
      self.work_authorization_in_original_read(source, capture, host, material)
      is Ok(_)
    }
    // The existing HTTPS named write authorizes this private terminal write.
    // Public Run reads still enter separately under the RunRead purpose.
    if terminal is Some(terminal) &&
      self.configured_https is None &&
      !terminal.read_allowed(host, self.request, material) {
      return Err(Journal(AuthorizationDenied))
    }
    let operations = queries.operation_access()
    let publication_account_current = () => {
      if !recheck_values_account {
        return true
      }
      // This is the existing Account source read, under the same entered
      // Read owner. A changed original cannot authorize a publication even
      // though the command's admitted Account is still retained for cleanup.
      native_timing_count(37)
      host.session.check_account_source_original(
        Some(value => original.prepare_account_construction(value)),
      )
      is Ok(_)
    }
    let terminal_result : Ref[(NativeClientSavedRunState, String)?] = Ref(None)
    let terminal_row : Ref[@host.ClientJournalPhysicalExactRow?] = Ref(None)
    let save_terminal : ((NativeClientRunRecord) -> Result[
      Unit,
      NativeClientRunJournalIssue,
    ])? = terminal.map(terminal => {
      run => {
        guard confirmation.val is Some(staged) else { return Err(CustodyLost) }
        terminal
        .save_locked(
          host,
          self.request,
          run,
          staged.expected,
          current,
          operations,
          row => terminal_row.val = Some(row),
        )
        .map(saved => terminal_result.val = Some(saved))
      }
    })
    match
      host.journal.fence_publication_outcome(
        self.request,
        definition,
        binding,
        current,
        commit,
        operations,
        atomic_publication~,
        publication_account_current~,
        save_terminal~,
      ) {
      Ok(result) => {
        if result is Ok(_) && terminal is Some(terminal) {
          terminal.saved = terminal_result.val
        }
        output.val = Some(result)
        Ok(())
      }
      Err(issue) => {
        let issue = match issue {
          JournalStepFailed(SqlStep(@sqlite.Commit, physical) as step, None) if physical.result
            is Err({ reply: @sqlite.SqlReplyLost | @sqlite.SqlRejected(_), .. }) &&
            physical.state is Some(Ok(@sqlite.NoActiveSqliteTransaction)) &&
            confirmation.val is Some(observe) => {
            // A newly staged ordinary Values terminal must be observed under
            // the same fenced snapshot as its publication. An index-only
            // result is not a terminal acknowledgement. Keep the primary SQL
            // failure even when both originals are present.
            let observed = if terminal is Some(_) && terminal_row.val is None {
              Err(@publication_store.StateCollision)
            } else {
              (observe.verify)(terminal_row.val)
            }
            match observed {
              Ok(_) => issue
              Err(cause) =>
                JournalStepFailed(step, Some(PublicationObservation(cause)))
            }
          }
          _ => issue
        }
        self.retain(Journal(issue)) |> ignore
        Err(Journal(issue))
      }
    }
  }
  let confirmation = Ref(None)
  defer {
    confirmation.val = None
  }
  let captured = capture.with_original_journal_entries(
    (host, queries) => fence(host, queries, independent, confirmation),
    (host, queries, write) => {
      if atomic_publication {
        write.publication_confirmation = Some(confirmation)
      }
      let commit = write.publication_commit(
        atomic_publication, independent, borrowed,
      )
      fence(host, queries, commit, confirmation)
    },
  )
  if captured is Err(issue) {
    let routing = StoreOperationCapture(issue)
    receiver.refuse(routing) |> ignore
    // Preserve a committed/lost Journal reply together with its actual Read
    // return failure. Neither failure permits a replacement publication.
    self.primary = Some(OriginalOperation(self.primary, routing))
    return Err(@native_publication.CommitFenceUnavailable)
  }
  output.val.unwrap_or(Err(@native_publication.CommitFenceUnavailable))
}
