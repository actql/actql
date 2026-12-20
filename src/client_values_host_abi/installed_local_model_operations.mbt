///|
/// Confirm every answer and return its loans before handing off Model targets.
#export_name("clientInstalledLocalResolve")
pub fn client_installed_local_resolve(
  lease : InstalledLocalSdkLease,
  items : FixedArray[InstalledLocalSignedCheckpointItem],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
) -> Result[String, String] {
  resolve_installed_local_model_checkpoint_batch(lease, items, now, targets => {
    lease.start_original_model_targets(targets, now, yield_turn).map(_ => ())
  })
}

///|
fn InstalledLocalSdkLease::start_original_model_targets(
  self : Self,
  targets : Array[@installed_host.NativeLocalCheckpointSelection],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  configured_reviewer~ : (String, () -> Bytes?)? = None,
) -> Result[@js_async.Promise[Unit]?, InstalledLocalRuntimeIssue] {
  start_acknowledged_model_targets(
    targets,
    target => {
      self.handoff_original_model_target(
        target,
        now,
        _ => Ok(()),
        configured_reviewer~,
      )
    },
    submission => {
      self.drive_original_model_target(submission, now, yield_turn) |> ignore
      self.connection.is_open() && self.original.submission is None
    },
  )
}

///|
fn[Target, Work] start_acknowledged_model_targets(
  targets : Array[Target],
  handoff : (Target) -> Result[Work?, InstalledLocalRuntimeIssue],
  drive_and_return : async (Work) -> Bool noraise,
) -> Result[@js_async.Promise[Unit]?, InstalledLocalRuntimeIssue] {
  guard targets.get(0) is Some(first) else { return Ok(None) }
  handoff(first).map(work => {
    Some(
      @js_async.Promise::from_async(() => {
        if work is Some(work) && !drive_and_return(work) {
          return
        }
        for index in 1..<targets.length() {
          match handoff(targets[index]) {
            Ok(Some(work)) => if !drive_and_return(work) { return }
            Ok(None) => ()
            Err(_) => return
          }
        }
      }),
    )
  })
}

///|
/// Reconciliation starts from the requested Run's current retained selection.
#export_name("clientInstalledLocalReconcile")
pub fn client_installed_local_reconcile(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
) -> @js_async.Promise[Result[String, InstalledLocalRuntimeIssue]] {
  @js_async.Promise::from_async(() => {
    let parsed = @json.parse(wire) catch {
      _ => return Err(Adoption(InvalidInput))
    }
    guard installed_local_run_ref(parsed) is Some(reference) else {
      return Err(Adoption(InvalidInput))
    }
    if lease.original.submission is None {
      match select_installed_local_reconciliation(lease, reference, now()) {
        Ok(ReconciledEffect(state)) =>
          return installed_local_project_saved_status(state)
        Ok(ResumeModel(target)) => {
          let observed = Ref(None)
          let result = lease.handoff_original_model_target(target, now, original => {
            guard lease.original.journal is Some(journal) else {
              return Err(Adoption(Closed))
            }
            installed_local_model_status_in_original_read(
              journal,
              reference,
              now(),
              model_store=Some(
                (
                  original.store,
                  original.installation.namespace_id,
                  original.operation,
                ),
              ),
            ).map(state => observed.val = Some(state))
          })
          match result {
            Ok(Some(submission)) => {
              if lease.drive_original_model_target(submission, now, yield_turn)
                is Err(issue) {
                return Err(issue)
              }
              return installed_local_saved_status_original(
                lease,
                reference,
                now(),
              ).bind(installed_local_project_saved_status)
            }
            Ok(None) => ()
            Err(issue) => return Err(issue)
          }
          if observed.val is Some(state) {
            return Ok(state)
          }
        }
        Err(Adoption(Journal(ForeignRun))) => ()
        Err(issue) => return Err(issue)
      }
    }
    installed_local_saved_status_original(lease, reference, now()).bind(
      installed_local_project_saved_status,
    )
  })
}

///|
fn InstalledLocalSdkLease::handoff_original_model_target(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  observe_reconciliation : (InstalledLocalModelResumeOriginal) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
  configured_reviewer~ : (String, () -> Bytes?)? = None,
) -> Result[InstalledLocalSubmission?, InstalledLocalRuntimeIssue] {
  match
    self.handoff_retained_original_model(
      selected,
      now,
      observe_reconciliation,
      configured_reviewer~,
    ) {
    Ok(@installed_host.OriginalModelResumeReady(_)) => ()
    Ok(
      @installed_host.OriginalModelResumeStopped(_)
      | @installed_host.OriginalModelResumeNotClaimed(_),
    ) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  guard self.original.submission is Some(submission) &&
    physical_equal(submission.connection, self.connection) else {
    return Err(Submission(Configuration))
  }
  Ok(Some(submission))
}

///|
async fn await_installed_local_turn(
  yield_turn : () -> @js_async.Promise[Bool],
) -> Bool noraise {
  match @publication_js.observe_js_operation(yield_turn) {
    Ok(advanced) => advanced
    Err(_) => false
  }
}

///|
async fn InstalledLocalSdkLease::drive_original_model_target(
  self : Self,
  submission : InstalledLocalSubmission,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  guard self.original.submission is Some(current) &&
    physical_equal(current, submission) &&
    physical_equal(submission.connection, self.connection) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let driven = self.drive_retained_original_model_work(submission, now, () => {
    await_installed_local_turn(yield_turn)
  })
  let published = driven.bind(work => {
    self.publish_original_model_work(submission, work)
  })
  let closed = submission
    .finish_original_model_transport()
    .bind(_ => submission.close())
    .map_err(issue => Submission(issue))
  if closed is Ok(_) &&
    self.original.submission is Some(current) &&
    physical_equal(current, submission) {
    self.original.submission = None
  }
  submission.model.resume_reference = None
  published.bind(_ => closed)
}

///|
fn installed_local_model_status_in_original_read(
  journal : @installed_host.NativeLocalJournalCapture,
  reference : InstalledLocalRunRef,
  now : Double,
  model_store~ : (
    @local_store.Store,
    String,
    @installed_host.NativeLocalStoreOperation,
  )? = None,
) -> Result[String, InstalledLocalRuntimeIssue] {
  installed_local_adopted_run(journal, reference).bind(value => {
    let (policy, _, selected, _) = value
    let (principal, connection) = policy.subjects()
    let authority = match
      journal.admit_run_read_in_original_read(principal, connection) {
      Ok(value) => value
      Err(RunReadUnavailable) => return Err(Adoption(CustodyLost))
      Err(RunReadDenied) => return Err(Adoption(Journal(AuthorizationDenied)))
      Err(RunReadScope(issue)) => return Err(Adoption(issue))
    }
    journal
    .restore_status_original_in_original_read(
      authority,
      selected,
      now,
      model_store~,
    )
    .map_err(issue => Adoption(issue))
    .bind(value => value.map_err(issue => SavedState(issue)))
    .bind(installed_local_project_saved_status)
  })
}
