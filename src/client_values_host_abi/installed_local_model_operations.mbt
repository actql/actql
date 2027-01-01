///|
/// Fresh physical loans for acknowledged work. These functions never enter
/// checkpoint evidence, journal records or signing subjects.
pub(all) struct InstalledLocalCheckpointPorts {
  site : NodeConfiguredHttpsSite
  engine : NodeInstalledEngineLoader
  decide : NodeConfiguredSourceDecision
  reviewerAccount : ((String) -> Bytes?)?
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
    let answer_origin = @installed_host.AdoptedLocalCheckpointAnswer
    resolve_installed_local_checkpoint_batch(lease, items, now, answer_origin, targets => {
      lease.original.start_checkpoint_work(
        targets, now, yield_turn, ports, answer_origin,
      )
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
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard !targets.is_empty() else { return Ok(()) }
  guard original.connections.connect() is Some(connection) else {
    return Err(Adoption(Closed))
  }
  let lease = { original, connection, owns_runtime: false, }
  let release = () => original.return_checkpoint_work_connection(connection)
  let started = lease.start_original_checkpoint_targets(
    targets, now, yield_turn, ports, answer_origin,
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
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin,
) -> Result[@js_async.Promise[Unit]?, InstalledLocalRuntimeIssue] {
  start_acknowledged_checkpoint_targets(
    targets,
    selected => {
      let target = match selected {
        AnsweredPreparation(held) => {
          guard answer_origin is @installed_host.AdoptedLocalCheckpointAnswer else {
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
      .handoff_original_model_target(target, now, ports, answer_origin)
      .map(work => {
        guard work is OriginalModelHandoffWork(submission) else { return None }
        if submission.model.resume_reference is Some(reference) {
          submission.model.answer_return = Some({
            reference,
            unconfirmed: false,
          })
        }
        Some(ModelAnswerWork(submission))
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
            target, now, yield_turn, ports, answer_origin, observe,
          )
        RegisteredEffectAnswerWork(target) =>
          self
          .drive_original_effect_target(
            target, now, ports, answer_origin, observe,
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
      @installed_host.AdoptedLocalCheckpointAnswer,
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
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin,
) -> Result[String, InstalledLocalRuntimeIssue] noraise {
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(Adoption(InvalidInput))
  }
  let (connection, realization) = match answer_origin {
    @installed_host.AdoptedLocalCheckpointAnswer =>
      (Some(self.connection), None)
    @installed_host.ConfiguredHttpsCheckpointAnswer(_, _, realization) =>
      (None, Some(realization))
  }
  async fn project(
    observation : @installed_host.NativeSavedRunStatusObservation,
  ) -> Result[String, InstalledLocalRuntimeIssue] noraise {
    if observation
      is (@installed_host.ReadPublishedStatus(_)
      | @installed_host.ReadModelTerminalStatus) &&
      self.original.select_status_store_loan(reference)
      is StatusStoreOwnerPending &&
      self.original.journal is Some(journal) &&
      wait_for_saved_status_store_return(self.original, journal, reference)
      is Err(issue) {
      return Err(issue)
    }
    project_installed_status_observation(
      self.original,
      connection,
      owner,
      reference,
      now,
      observation,
    )
    .map(value => value.0)
    .map_err(failure => failure.1)
  }
  async fn reply(
    saved : Result[
      @installed_host.NativeClientSavedRunState,
      @installed_host.NativeClientSavedRunStateIssue,
    ],
  ) -> Result[String, InstalledLocalRuntimeIssue] noraise {
    match @installed_host.native_saved_run_status_observation(saved) {
      Ok(observation) => project(observation)
      Err(issue) => Err(SavedState(issue))
    }
  }
  async fn status(
    reconcile_unobserved_start : Bool,
  ) -> Result[String, InstalledLocalRuntimeIssue] noraise {
    match
      owner.observe_saved_model_status(
        reference,
        now,
        ports,
        realization,
        reconcile_unobserved_start~,
      ) {
      Ok((observation, _)) => project(observation)
      Err(issue) => Err(issue)
    }
  }
  // A committed checkpoint can already own an active registered transfer.
  // Borrow its control Read just as status does. Only an idle Host can
  // acquire the original answer slot and reconcile a retained claim.
  let reconcile_unobserved_start = self.original.active_run_control_store()
    is None &&
    self.original.retained_carrier_cleanup() is None
  if !reconcile_unobserved_start {
    return status(false)
  }
  let continuations : @installed_host.NativeLocalRunReconciliationPorts[
    async () -> Result[String, InstalledLocalRuntimeIssue] noraise,
  ] = {
    stopped: saved => () => reply(Ok(saved)),
    observe: () => async fn() noraise { status(true) },
    read_access: target => {
      async fn() noraise {
        match
          self.drive_target_read(
            target,
            now,
            yield_turn,
            ports,
            answer_origin,
            _ => (),
          ) {
          Ok(_) => status(false)
          Err(issue) => Err(issue)
        }
      }
    },
    effect: target => {
      async fn() noraise {
        match
          self.drive_original_effect_target(target, now, ports, answer_origin, _ => {
            ()
          }) {
          Ok(saved) => reply(Ok(saved))
          Err(issue) => Err(issue)
        }
      }
    },
    model: target => {
      async fn() noraise {
        match
          self.handoff_original_model_target(target, now, ports, answer_origin) {
          Ok(OriginalModelHandoffWork(submission)) => {
            if self.drive_original_model_target(submission, now, yield_turn, _ => {
                ()
              })
              is Err(issue) {
              return Err(issue)
            }
            status(false)
          }
          Ok(OriginalModelHandoffObserved(saved)) => reply(Ok(saved))
          Ok(OriginalModelHandoffIdle(reason)) =>
            status(!(reason is @host.ModelClaimBusy))
          Err(issue) => Err(issue)
        }
      }
    },
  }
  match
    drive_installed_local_reconciliation(
      self,
      reference,
      now(),
      answer_origin,
      continuations,
    ) {
    Ok(continue_run) => continue_run()
    Err(issue) => Err(issue)
  }
}

///|
priv enum InstalledOriginalModelHandoff {
  OriginalModelHandoffWork(InstalledLocalSubmission)
  OriginalModelHandoffObserved(@installed_host.NativeClientSavedRunState)
  OriginalModelHandoffIdle(@host.ClientModelResumeClaim)
}

///|
fn InstalledLocalSdkLease::handoff_original_model_target(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin,
) -> Result[InstalledOriginalModelHandoff, InstalledLocalRuntimeIssue] {
  match
    self.handoff_retained_original_model(selected, now, ports, answer_origin) {
    Ok(
      @installed_host.OriginalModelResumeReady(_)
      | @installed_host.OriginalEffectModelResumeReady,
    ) => ()
    Ok(@installed_host.OriginalModelResumeObserved(saved)) =>
      return Ok(OriginalModelHandoffObserved(saved))
    Ok(@installed_host.OriginalModelResumeNotClaimed(reason)) =>
      return Ok(OriginalModelHandoffIdle(reason))
    Err(issue) => return Err(issue)
  }
  guard self.original.foreground_submission() is Some(submission) &&
    physical_equal(submission.connection, self.connection) else {
    return Err(Submission(Configuration))
  }
  Ok(OriginalModelHandoffWork(submission))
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
  let closed = submission
    .close_after_physical_children(observe_published_stop=run => {
      stopped.val = Some(run)
    })
    .map_err(issue => Submission(issue))
  // An acknowledged stop can supply the original terminal reply after return.
  let result = if closed is Ok(_) &&
    (
      submission.model.acknowledged_capacity_failure ||
      stopped.val.bind(run => run.returned_unpublished()) is Some(_)
    ) {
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
