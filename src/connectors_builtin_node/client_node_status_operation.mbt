///|
#external
type NodeStatusServices

///|
#external
priv type NodeStatusEvidence

///|
#external
type NodeStatusOutcome

///|
type StatusIssue = @publication_host.ClientStatusIssue[@node_journal.HostError]

///|
type Stamp = @publication_host.ClientJournalOriginalDataStamp

///|
extern "js" fn NodeStatusServices::read(
  self : Self,
  rows : @node_journal.ReadRows,
  stamp : Stamp?,
  same : (Stamp, Stamp) -> Bool,
) -> @publication_host.ClientSavedSubmissionSnapshot = "(services, rows, stamp, same) => services.read(rows, stamp, same)"

///|
extern "js" fn NodeStatusServices::authorize(
  self : Self,
) -> @js_async.Promise[Unit] = "(services) => services.authorize()"

///|
extern "js" fn NodeStatusServices::observe(
  self : Self,
  original : @publication_host.ClientSavedSubmissionSnapshot,
  at : Int64,
  done : (String, @publication.PublicationContract?, NodeStatusEvidence) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (services, original, at, done, refused) => {
  #|  let value;
  #|  try { value = await services.observe(original, at); } catch (cause) { refused(cause); return; }
  #|  done(value.wire, value.manifest, value);
  #|}

///|
extern "js" fn NodeStatusServices::current(
  self : Self,
  evidence : NodeStatusEvidence,
) -> Unit = "(services, evidence) => services.current(evidence)"

///|
extern "js" fn NodeStatusServices::release(
  self : Self,
) -> @js_async.Promise[Unit] = "(services) => services.release()"

///|
extern "js" fn NodeStatusServices::stage(
  self : Self,
  rows : @node_journal.WriteRows,
  evidence : NodeStatusEvidence,
  visit : @node_journal.WriteVisitor,
) -> Unit = "(services, rows, evidence, visit) => services.stage(rows, evidence, visit)"

///|
extern "js" fn NodeStatusServices::rollback(self : Self) -> Unit = "(services) => services.rollback()"

///|
extern "js" fn NodeStatusServices::cancelled(self : Self) -> Bool = "(services) => services.cancelled()"

///|
extern "js" fn NodeStatusServices::budget(self : Self) -> @node_journal.Budget = "(services) => services.fund"

///|
fn NodeStatusServices::issue(
  self : Self,
  cause : @node_journal.HostError,
  journal~ : Bool = false,
) -> StatusIssue {
  if self.cancelled() {
    return StatusCancelled
  }
  match cause.code() {
    "RunStateAccessDenied" => StatusAccessDenied
    "RunStateObservationChanged" => StatusObservationChanged
    _ if journal => StatusJournalFailure(cause)
    _ => StatusObservationFailure(cause)
  }
}

///|
#export_name("clientNodeStatusRun")
pub fn client_node_status_run(
  facts : @node_journal.Journal,
  services : NodeStatusServices,
  read_only : Bool,
) -> @js_async.Promise[NodeStatusOutcome] {
  @js_async.Promise::from_async(() => {
    let journal = facts.bind(
      (rows, stamp) => services.read(rows, stamp, @node_journal.same_stamp),
      (rows, plan, evidence) => {
        services.stage(rows, evidence, (guard_row, change) => {
          client_visit_node_journal_write_plan(plan, guard_row, change)
        })
      },
      () => services.rollback(),
      cause => services.issue(cause, journal=true),
    )
    let observer : @publication_host.ClientStatusObservationPort[
      @publication_host.ClientSavedSubmissionSnapshot,
      NodeStatusEvidence,
      @node_journal.HostError,
    ] = {
      authorize: () => {
        @node_journal.await_action(
          () => services.authorize(),
          cause => services.issue(cause),
          StatusAccessDenied,
        )
      },
      observe: (original, at) => {
        @node_journal.await_host(
          (done, refused) => {
            services.observe(
              original,
              at,
              (value, manifest, evidence) => {
                done({ value, manifest, evidence, })
              },
              refused,
            )
          },
          cause => services.issue(cause),
          StatusOriginalUnavailable,
        )
      },
      current: evidence => {
        @node_journal.attempt(() => services.current(evidence)).map_err(cause => {
          services.issue(cause)
        })
      },
      release: _ => {
        @node_journal.await_action(
          () => services.release(),
          cause => StatusObservationFailure(cause),
          StatusOriginalUnavailable,
        )
      },
    }
    let budget = services.budget()
    let result = @publication_host.client_status_saved_run(
      journal,
      observer,
      @node_journal.host_clock(),
      (retained, working) => budget.reserve(retained, working),
      read_only~,
      project_control=true,
    )
    finish_node_status(result)
  })
}

///|
extern "js" fn node_status_result(
  ok : Bool,
  wire_or_code : String,
  cause : @node_journal.HostError,
) -> NodeStatusOutcome = "(ok, wireOrCode, cause) => Object.freeze({ok, wireOrCode, cause})"

///|
extern "js" fn absent_status_cause() -> @node_journal.HostError = "() => undefined"

///|
extern "js" fn node_status_issue_data(
  issue : @publication_host.ClientSavedRunStateUpdateIssue,
) -> @node_journal.HostError = "(issue) => issue"

///|
fn finish_node_status(
  result : Result[String, StatusIssue],
) -> NodeStatusOutcome {
  guard result is Err(issue) else {
    return node_status_result(true, result.unwrap(), absent_status_cause())
  }
  let (code, cause) = match issue {
    StatusStateFailure(issue) =>
      ("MoonBitHostFailure", Some(node_status_issue_data(issue)))
    StatusAccessDenied => ("RunStateAccessDenied", None)
    StatusObservationChanged => ("RunStateObservationChanged", None)
    StatusCancelled => ("RunStateCancelled", None)
    StatusCommitUnknown(cause) => ("RunStateCommitUnknown", cause)
    StatusJournalFailure(cause)
    | StatusObservationFailure(cause)
    | StatusClockFailure(cause) =>
      ("RunStateObservationUnavailable", Some(cause))
    _ => ("RunStateObservationUnavailable", None)
  }
  node_status_result(false, code, cause.unwrap_or_else(absent_status_cause))
}
