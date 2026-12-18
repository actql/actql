///|
type InstalledLocalModelDrive = async (
  @client.LocalScheduledModelDriver,
  () -> Double,
  async () -> Bool noraise,
) -> Result[
  @installed_host.NativeClientValuesWork,
  @installed_host.NativeClientValuesWorkFailure,
] noraise

///|
priv struct InstalledLocalModelOwnership {
  mut work : @installed_host.NativeClientMockModelWork?
  mut reads : InstalledLocalModelReadOwnership?
  mut issue : @installed_host.NativeClientMockModelIssue?
  mut ready : InstalledLocalModelDrive?
  mut publication : InstalledLocalModelPublication?
}

///|
fn installed_local_model_ownership() -> InstalledLocalModelOwnership {
  { work: None, reads: None, issue: None, ready: None, publication: None, }
}

///|
fn InstalledLocalModelOwnership::has_work(self : Self) -> Bool {
  self.work is Some(_) || self.reads is Some(_) || self.ready is Some(_)
}

///|
fn InstalledLocalModelOwnership::close_work(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  // This closure owns only the scheduled input until Business actually enters.
  self.ready = None
  self.publication = None
  if self.reads is Some(reads) && reads.completion is Some(held) {
    @infer.release_output(held) |> ignore
    reads.completion = None
  }
  if self.work is Some(work) {
    match work.close() {
      Err(issue) => return Err(ModelWork(issue))
      Ok(false) => return Err(PublicationUnavailable)
      Ok(true) => self.work = None
    }
  }
  Ok(())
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
  if self.model.work is Some(work) && !work.retire_cooperative_model_http() {
    return Err(ModelWork(CleanupPending))
  }
  Ok(())
}
