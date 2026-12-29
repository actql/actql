///|
/// Fresh physical loans for acknowledged work. These functions never enter
/// checkpoint evidence, journal records or signing subjects.
pub(all) struct InstalledLocalCheckpointPorts {
  site : NodeConfiguredHttpsSite
  engine : NodeInstalledEngineLoader
  decide : NodeConfiguredSourceDecision
}

///|
/// Return every original answer Read before entering its acknowledged work.
#export_name("clientInstalledLocalResolve")
pub fn client_installed_local_resolve(
  lease : InstalledLocalSdkLease,
  items : FixedArray[InstalledLocalSignedCheckpointItem],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
) -> Result[String, String] {
  lease.with_local_work(lease => {
    resolve_installed_local_checkpoint_batch(lease, items, now, targets => {
      lease.original.start_checkpoint_work(targets, now, yield_turn, ports)
    })
  })
}

///|
/// Both callers hand off a committed answer to a Host-owned Work lease only
/// after returning the answer Read. Connection closure can then be independent.
fn InstalledLocalRuntime::start_checkpoint_work(
  original : Self,
  targets : Array[InstalledLocalCheckpointTarget],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
  https_target~ : (String, (String) -> Bytes?)? = None,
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
    ports,
    configured_reviewer~,
    https_target~,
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
  PreparationAnswerWork(@installed_host.NativeLocalPreparationSelection)
  RegisteredEffectAnswerWork(@installed_host.NativeLocalCheckpointSelection)
}

///|
type InstalledLocalAnswerObservation = (InstalledLocalRunRef, Int64, Int64)

///|
fn InstalledLocalSdkLease::start_original_checkpoint_targets(
  self : Self,
  targets : Array[InstalledLocalCheckpointTarget],
  now : () -> Double,
  yield_turn : () -> @js_async.Promise[Bool],
  ports : InstalledLocalCheckpointPorts,
  configured_reviewer~ : (String, () -> Bytes?)? = None,
  https_target~ : (String, (String) -> Bytes?)? = None,
) -> Result[@js_async.Promise[Unit]?, InstalledLocalRuntimeIssue] {
  start_acknowledged_checkpoint_targets(
    targets,
    selected => {
      let target = match selected {
        AnsweredPreparation(held) => {
          guard configured_reviewer is None && https_target is None else {
            return Err(Adoption(Journal(AuthorizationDenied)))
          }
          return Ok(Some(PreparationAnswerWork(held)))
        }
        AnsweredRun(target) => target
      }
      if target.checkpoint_kind() == @checkpoint.EffectSet ||
        target.checkpoint_kind() == @checkpoint.ReadAccess {
        return Ok(Some(RegisteredEffectAnswerWork(target)))
      }
      self
      .handoff_original_model_target(
        target,
        now,
        ports,
        _ => Ok(()),
        configured_reviewer~,
      )
      .map(work => {
        work.map(submission => {
          if submission.model.resume_reference is Some(reference) {
            submission.model.answer_return = Some({
              reference,
              unconfirmed: false,
            })
          }
          ModelAnswerWork(submission)
        })
      })
    },
    work => {
      let journal = self.original.journal
      let observation : Ref[InstalledLocalAnswerObservation?] = Ref(None)
      let observe = value => observation.val = Some(value)
      let result = match work {
        ModelAnswerWork(submission) =>
          self.drive_original_model_target(submission, now, yield_turn, observe)
        PreparationAnswerWork(held) =>
          self.drive_resumed_submission(
            ReopenPreparation(held),
            now,
            yield_turn,
            ports,
            None,
            observe,
          )
        RegisteredEffectAnswerWork(target) if target.checkpoint_kind() ==
          @checkpoint.ReadAccess =>
          self.drive_target_read(
            target, now, yield_turn, ports, https_target, observe,
          )
        RegisteredEffectAnswerWork(target) =>
          self
          .drive_original_effect_target(
            target,
            now,
            ports,
            configured_reviewer,
            observe,
            effect_current_account=https_target.map(pair => pair.1),
          )
          .map(_ => ())
      }
      if result is Err(issue) &&
        observation.val is Some((reference, revision, expires_ms)) &&
        journal is Some(original) &&
        self.original.journal is Some(current) &&
        physical_equal(original, current) {
        self.original.retain_returned_run_failure(
          { reference, revision, expires_ms, issue, },
          now().to_int64(),
        )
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
  ports : InstalledLocalCheckpointPorts,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  lease.start_local_work(lease => {
    lease
    .reconcile_original_run(
      LocalStatus(lease, None),
      wire,
      now,
      yield_turn,
      ports,
    )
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
  ports : InstalledLocalCheckpointPorts,
  https_target~ : (String, (String) -> Bytes?)? = None,
) -> Result[String, InstalledLocalRuntimeIssue] noraise {
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(Adoption(InvalidInput))
  }
  let configured_reviewer = match owner {
    ConfiguredHttpsStatus(_, principal, account, _) =>
      Some((principal, account))
    LocalStatus(_, _) => None
  }
  async fn status(
    reconcile_unobserved_start : Bool,
  ) -> Result[String, InstalledLocalRuntimeIssue] noraise {
    let saved = match
      owner.saved_status(reference, now(), reconcile_unobserved_start~) {
      Ok(saved) => saved
      Err(issue) => return Err(issue)
    }
    match @installed_host.native_saved_run_status_observation(saved) {
      // The journal locator alone cannot attest a stopped dependent Entry.
      Ok(ReadModelTerminalStatus) =>
        refresh_original_publication_status(
          self.original,
          if configured_reviewer is None {
            Some(self.connection)
          } else {
            None
          },
          owner,
          reference,
          now,
          false,
          observe_owner=_ => (),
        )
      Ok(ReadPublishedStatus(state)) | Ok(RetainedStatus(state)) =>
        installed_local_project_saved_status(state)
      Err(issue) => Err(SavedState(issue))
    }
  }
  // A committed checkpoint can already own an active registered transfer.
  // Borrow its control Read just as status does. Only an idle Host can
  // acquire the original answer slot and reconcile a retained claim.
  let reconcile_unobserved_start = self.original.active_run_control_store()
    is None &&
    self.original.retained_carrier_cleanup() is None
  if reconcile_unobserved_start {
    match
      select_installed_local_reconciliation(
        self,
        reference,
        now(),
        configured_reviewer,
      ) {
      Ok(RecoveredEffectStop(saved)) =>
        return installed_local_project_saved_status(saved)
      Ok(ResumeEffect(target)) if target.checkpoint_kind() ==
        @checkpoint.ReadAccess =>
        match
          self.drive_target_read(target, now, yield_turn, ports, https_target, _ => {
            ()
          }) {
          Ok(_) => return status(false)
          Err(issue) => return Err(issue)
        }
      Ok(ResumeEffect(target)) =>
        return self
          .drive_original_effect_target(
            target,
            now,
            ports,
            configured_reviewer,
            _ => (),
            effect_current_account=https_target.map(pair => pair.1),
          )
          .bind(installed_local_project_saved_status)
      Ok(ResumeModel(target)) => {
        let observed = Ref(None)
        let result = self.handoff_original_model_target(
          target,
          now,
          ports,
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
            if self.drive_original_model_target(submission, now, yield_turn, _ => {
                ()
              })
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
  ports : InstalledLocalCheckpointPorts,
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
      ports,
      observe_reconciliation,
      configured_reviewer~,
    ) {
    Ok(
      @installed_host.OriginalModelResumeReady(_)
      | @installed_host.OriginalEffectModelResumeReady,
    ) => ()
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
  observe : (InstalledLocalAnswerObservation) -> Unit,
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  guard self.original.submission_slot(submission) is Some(slot) &&
    physical_equal(submission.connection, self.connection) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let reference = submission.model.resume_reference
  let driven = self.drive_retained_original_model_work(submission, now, () => {
    await_installed_local_turn(yield_turn)
  })
  let published = match driven {
    Ok(work) => self.publish_original_model_work(submission, work)
    Err(issue) => Err(issue)
  }
  let window = for work in submission.model.work {
    if work.model_resume_observation_window() is Some(window) {
      break Some(window)
    }
  } nobreak {
    None
  }
  let stopped = Ref(None)
  let closed = if submission.effect_work is Some(_) {
    submission.close_after_physical_children(observe_published_stop=run => {
      stopped.val = Some(run)
    })
  } else {
    submission.finish_original_model_transport().bind(_ => submission.close())
  }
  let closed = closed.map_err(issue => Submission(issue))
  // A confirmed capacity refusal was already recorded by the original stop
  // owner. Reconciliation can now read it through the current Run authority.
  let result = if closed is Ok(_) &&
    submission.model.acknowledged_capacity_failure {
    Ok(())
  } else {
    installed_operation_with_return(published, closed).bind(_ => {
      if driven is Ok(@installed_host.CompletedOriginalEffectModel(reply)) &&
        @installed_host.native_model_resume_observation(reply, stopped.val)
        is None {
        return Err(Submission(PublicationUnavailable))
      }
      Ok(())
    })
  }
  if result is Err(_) &&
    reference is Some(reference) &&
    window is Some((revision, expires_ms)) {
    observe((reference, revision, expires_ms))
  }
  match closed {
    Ok(_) => self.original.forget_submission(submission)
    Err(_) => {
      slot.stage = ReturnBlocked
      if submission.model.answer_return is Some(answer) {
        answer.unconfirmed = true
      }
      if self.original.journal is Some(journal) {
        journal.notify_original_read_return()
      }
    }
  }
  submission.model.resume_reference = None
  result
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
