///|
/// Return every original answer Read before entering its acknowledged work.
#export_name("clientInstalledLocalResolve")
pub fn client_installed_local_resolve(
  lease : InstalledLocalSdkLease,
  items : FixedArray[InstalledLocalSignedCheckpointItem],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  site : NodeConfiguredHttpsSite,
) -> Result[String, String] {
  if lease.original.saved_runs_only() {
    return Err("LocalSourceOriginalUnavailable")
  }
  resolve_installed_local_checkpoint_batch(lease, items, now, targets => {
    lease.original.start_checkpoint_work(targets, now, yield_turn, site)
  })
}

///|
/// Both callers hand off a committed answer to a Host-owned Work lease only
/// after returning the answer Read. Connection closure can then be independent.
fn InstalledLocalRuntime::start_checkpoint_work(
  original : Self,
  targets : Array[@installed_host.NativeLocalCheckpointSelection],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  site : NodeConfiguredHttpsSite,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
  effect_current_account~ : ((String) -> Bytes?)? = None,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard !targets.is_empty() else { return Ok(()) }
  guard original.connections.connect() is Some(connection) else {
    return Err(Adoption(Closed))
  }
  let lease = { original, connection, owns_runtime: false, }
  let release = () => original.return_checkpoint_work_connection(connection)
  let started = lease.start_original_checkpoint_targets(
    targets,
    now,
    yield_turn,
    site,
    configured_reviewer~,
    effect_current_account~,
  )
  if started is Ok(Some(work)) {
    @js_async.Promise::from_async(() => {
      defer release()
      work.wait() catch {
        _ => ()
      }
    })
    |> ignore
  } else {
    release()
  }
  started.map(_ => ())
}

///|
priv enum InstalledLocalAnsweredWork {
  ModelAnswerWork(InstalledLocalSubmission)
  RegisteredEffectAnswerWork(@installed_host.NativeLocalCheckpointSelection)
}

///|
fn InstalledLocalSdkLease::start_original_checkpoint_targets(
  self : Self,
  targets : Array[@installed_host.NativeLocalCheckpointSelection],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  site : NodeConfiguredHttpsSite,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
  effect_current_account~ : ((String) -> Bytes?)? = None,
) -> Result[@js_async.Promise[Unit]?, InstalledLocalRuntimeIssue] {
  start_acknowledged_checkpoint_targets(
    targets,
    target => {
      if target.checkpoint_kind() == @checkpoint.EffectSet {
        return Ok(Some(RegisteredEffectAnswerWork(target)))
      }
      self
      .handoff_original_model_target(
        target,
        now,
        _ => Ok(()),
        configured_reviewer~,
      )
      .map(work => work.map(submission => ModelAnswerWork(submission)))
    },
    work => {
      match work {
        ModelAnswerWork(submission) =>
          self.drive_original_model_target(submission, now, yield_turn)
          |> ignore
        RegisteredEffectAnswerWork(target) =>
          self.drive_original_effect_target(
            target,
            now,
            site,
            configured_reviewer,
            effect_current_account~,
          )
          |> ignore
      }
      self.connection.is_open() &&
      self.original.foreground_submission() is None &&
      self.original.checkpoint_answer is None
    },
  )
}

///|
fn[Target, Work] start_acknowledged_checkpoint_targets(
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
  site : NodeConfiguredHttpsSite,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    if lease.original.saved_runs_only() {
      return Err(
        (
          "LocalSourceOriginalUnavailable",
          Adoption(Journal(AuthorizationDenied)),
        ),
      )
    }
    lease
    .reconcile_original_run(LocalStatus(lease), wire, now, yield_turn, site)
    .map_err(installed_reconcile_public_issue)
  })
}

///|
async fn InstalledLocalSdkLease::reconcile_original_run(
  self : Self,
  owner : InstalledPublicationStatusOwner,
  wire : String,
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  site : NodeConfiguredHttpsSite,
  effect_current_account~ : ((String) -> Bytes?)? = None,
) -> Result[String, InstalledLocalRuntimeIssue] noraise {
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(Adoption(InvalidInput))
  }
  let configured_reviewer = match owner {
    ConfiguredHttpsStatus(_, principal, account) => Some((principal, account))
    LocalStatus(_) => None
  }
  let status = (reconcile_unobserved_start : Bool) => {
    owner
    .saved_status(reference, now(), reconcile_unobserved_start~)
    .bind(saved => saved.map_err(issue => SavedState(issue)))
    .bind(installed_local_project_saved_status)
  }
  let reconcile_unobserved_start = self.original.foreground_submission() is None &&
    self.original.retained_carrier_cleanup() is None
  if reconcile_unobserved_start {
    match
      select_installed_local_reconciliation(
        self,
        reference,
        now(),
        configured_reviewer,
      ) {
      Ok(RecoveredCancelledEffect(saved)) =>
        return installed_local_project_saved_status(saved)
      Ok(ResumeEffect(target)) =>
        return self
          .drive_original_effect_target(
            target,
            now,
            site,
            configured_reviewer,
            effect_current_account~,
          )
          .bind(installed_local_project_saved_status)
      Ok(ResumeModel(target)) => {
        let observed = Ref(None)
        let result = self.handoff_original_model_target(
          target,
          now,
          original => {
            guard self.original.journal is Some(journal) else {
              return Err(Adoption(Closed))
            }
            installed_local_model_status_in_original_read(
              journal,
              reference,
              now(),
              configured_reviewer,
              model_store=Some(
                (
                  original.store,
                  original.installation.namespace_id,
                  original.operation,
                ),
              ),
            ).map(state => observed.val = Some(state))
          },
          configured_reviewer~,
        )
        match result {
          Ok(Some(submission)) => {
            if self.drive_original_model_target(submission, now, yield_turn)
              is Err(issue) {
              return Err(issue)
            }
            return status(false)
          }
          Ok(None) => ()
          Err(issue) => return Err(issue)
        }
        if observed.val is Some(state) {
          return Ok(state)
        }
      }
      Ok(ObserveRetainedRun) | Err(Adoption(Journal(ForeignRun))) => ()
      Err(issue) => return Err(issue)
    }
  }
  status(reconcile_unobserved_start)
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
  guard self.original.foreground_submission() is Some(submission) &&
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
  guard self.original.submission_slot(submission) is Some(_) &&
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
  if closed is Ok(_) && self.original.submission_slot(submission) is Some(_) {
    self.original.forget_submission(submission)
  }
  submission.model.resume_reference = None
  published.bind(_ => closed)
}

///|
fn installed_local_model_status_in_original_read(
  journal : @installed_host.NativeLocalJournalCapture,
  reference : InstalledLocalRunRef,
  now : Double,
  configured_reviewer : (String, () -> Bytes?)?,
  model_store~ : (
    @local_store.Store,
    String,
    @installed_host.NativeLocalStoreOperation,
  )? = None,
) -> Result[String, InstalledLocalRuntimeIssue] {
  let selected = match configured_reviewer {
    Some((principal, account)) => {
      guard account() is Some(wire) else {
        return Err(Adoption(Journal(AuthorizationDenied)))
      }
      journal
      .select_configured_https_saved_run_in_original_read(
        principal,
        wire,
        reference.namespace_id,
        reference.scope,
        reference.definition_cid,
      )
      .map_err(issue => Adoption(issue))
      .map(value => (value.0, value.1))
    }
    None =>
      installed_local_adopted_run(journal, reference).bind(value => {
        let (policy, _, selected, _) = value
        let (principal, connection) = policy.subjects()
        let authority = match
          journal.admit_run_read_in_original_read(principal, connection) {
          Ok(value) => value
          Err(RunReadUnavailable) => return Err(Adoption(CustodyLost))
          Err(RunReadDenied) =>
            return Err(Adoption(Journal(AuthorizationDenied)))
          Err(RunReadScope(issue)) => return Err(Adoption(issue))
        }
        Ok((authority, selected))
      })
  }
  selected.bind(value => {
    let (authority, selected) = value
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
