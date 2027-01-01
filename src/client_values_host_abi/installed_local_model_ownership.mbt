///|
type InstalledLocalModelDrive = async (() -> Double, async () -> Bool noraise) -> Result[
  @installed_host.NativeCompletedOriginalModelWork,
  InstalledLocalSubmissionIssue,
] noraise

///|
/// This marker is held by the Host-owned answer Work until it returns the
/// original Request. It does not supply authority to inspect that Run.
priv struct InstalledModelAnswerReturn {
  reference : InstalledLocalRunRef
  mut unconfirmed : Bool
}

///|
fn InstalledModelAnswerReturn::matches(
  self : Self,
  reference : InstalledLocalRunRef,
) -> Bool {
  self.reference == reference
}

///|
priv struct InstalledLocalModelOwnership {
  work : Array[@installed_host.NativeClientMockModelWork]
  mut evaluation : InstalledEvaluation?
  mut evaluation_published : Bool
  mut reads : @installed_host.NativeLocalModelReadOwnership?
  mut issue : @installed_host.NativeClientMockModelIssue?
  mut ready : InstalledLocalModelDrive?
  mut resume_reference : InstalledLocalRunRef?
  mut answer_return : InstalledModelAnswerReturn?
  mut publication : @installed_host.NativeResumedModelPublication?
  mut acknowledged_capacity_failure : Bool
  mut submitted_returned_reply : Result[String, InstalledLocalSubmissionIssue]?
}

///|
fn installed_local_model_ownership() -> InstalledLocalModelOwnership {
  {
    work: [],
    evaluation: None,
    evaluation_published: false,
    reads: None,
    issue: None,
    ready: None,
    resume_reference: None,
    answer_return: None,
    publication: None,
    acknowledged_capacity_failure: false,
    submitted_returned_reply: None,
  }
}

///|
fn InstalledLocalModelOwnership::has_work(self : Self) -> Bool {
  !self.work.is_empty() || self.reads is Some(_) || self.ready is Some(_)
}

///|
fn InstalledLocalModelOwnership::retain_cancelled_model_admission(
  self : Self,
  admission : Result[String, InstalledLocalSubmissionIssue],
) -> Unit {
  if admission is Ok(_) {
    self.submitted_returned_reply = Some(admission)
  }
}

///|
/// Release the original admission after cleanup has confirmed its stop.
/// Unknown transport outcomes stay unknown in the Run state.
fn InstalledLocalModelOwnership::reply_after_return(
  self : Self,
  reply : Result[String, InstalledLocalRuntimeIssue],
  returned : @installed_host.NativeStoppedRun?,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard self.submitted_returned_reply is Some(ready) else { return reply }
  let stopped = returned.bind(run => run.returned_unpublished())
  let confirmed = if reply
    is Err(Submission(ModelWork(Model(Model(UnknownCalls))))) {
    stopped is Some(saved) &&
    saved.cancellation_requested() &&
    saved.owner_observation() is Some({ status: NeedsReconciliation, .. })
  } else {
    self.acknowledged_capacity_failure || stopped is Some(_)
  }
  if confirmed {
    ready.map_err(issue => Submission(issue))
  } else {
    reply
  }
}

///|
fn InstalledLocalModelOwnership::close_work(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  // This closure owns only the scheduled input until Business actually enters.
  self.ready = None
  self.resume_reference = None
  self.publication = None
  if self.reads is Some(reads) {
    reads.release_completions()
  }
  match @installed_host.close_original_model_works(self.work) {
    Err(issue) => Err(ModelWork(issue))
    Ok(false) => Err(PublicationUnavailable)
    Ok(true) => Ok(())
  }
}

///|
fn InstalledLocalModelOwnership::close_request(
  self : Self,
  managed : @client.ClientInstalledManagedRun?,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  guard self.reads is Some(reads) else { return Ok(()) }
  if managed is Some(owner) {
    match @client.quiesce_installed_managed_run(owner) {
      Err(issue) => return Err(Managed(issue))
      Ok(_) => ()
    }
  }
  match reads.close() {
    Err(issue) => Err(ModelRead(issue))
    Ok(false) => Err(PublicationUnavailable)
    Ok(true) => {
      self.reads = None
      Ok(())
    }
  }
}

///|
async fn InstalledLocalSubmission::finish_original_model_transport(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] noraise {
  for work in self.model.work {
    if !work.retire_cooperative_model_http() {
      return Err(ModelWork(CleanupPending))
    }
  }
  if self.model.publication is Some(publication) &&
    self.read_metadata is Some((_, metadata)) {
    return publication
      .retain_returned_http_terminal(metadata)
      .map_err(issue => Journal(issue))
  }
  Ok(())
}

///|
fn InstalledLocalModelOwnership::retain_model_work(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
) -> Unit {
  self.work.push(work)
  self.select_evaluation(work)
}

///|
fn InstalledLocalModelOwnership::select_evaluation(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
) -> Unit {
  if self.evaluation is Some(evaluation) {
    work.select_evaluation(
      evaluation.targets,
      full=evaluation.kind == "full",
      preparation=Some({
        destination: evaluation.destination,
        max_bytes: evaluation.max_bytes,
        authorize: facts => evaluation.authorize_prepared(facts),
      }),
    )
  }
}

///|
async fn InstalledLocalModelOwnership::publish_evaluation(
  self : Self,
  issuer~ : @installed_host.NativeClientMockModelWork? = None,
) -> Unit noraise {
  guard self.evaluation_published && self.evaluation is Some(evaluation) else {
    return
  }
  self.evaluation_published = false
  // Ordinary initial and resumed publications issue the observation on the
  // leading Work. File Effect supplies the issuer of its own receipt.
  let selected = match issuer {
    Some(_) => issuer
    None => self.work.get(0)
  }
  guard selected is Some(original) else { return }
  let fresh = self.work
    .iter()
    .find_first(work => work.evaluation_subject() is Some(_))
  guard fresh is Some(entered) else { return }
  for work in self.work {
    evaluation.publish(work, original, entered)
  }
}
