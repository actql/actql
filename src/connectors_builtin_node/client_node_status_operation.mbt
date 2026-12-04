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
extern "js" fn NodeStatusServices::read(
  self : Self,
  rows : @node_journal.ReadRows,
  stamp : @publication_host.ClientJournalOriginalDataStamp?,
  same : (
    @publication_host.ClientJournalOriginalDataStamp,
    @publication_host.ClientJournalOriginalDataStamp,
  ) -> Bool,
) -> @publication_host.ClientSavedSubmissionSnapshot = "(services, rows, stamp, same) => services.read(rows, stamp, same)"

///|
extern "js" fn NodeStatusServices::authorize(
  self : Self,
  done : (Bool) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(services, done, refused) => services.authorize().then(done, refused)"

///|
extern "js" fn NodeStatusServices::refusal(
  self : Self,
  cause : @node_journal.HostError,
  cancelled : () -> @publication_host.ClientStatusIssue[@node_journal.HostError],
  denied : () -> @publication_host.ClientStatusIssue[@node_journal.HostError],
  changed : () -> @publication_host.ClientStatusIssue[@node_journal.HostError],
  failed : () -> @publication_host.ClientStatusIssue[@node_journal.HostError],
) -> @publication_host.ClientStatusIssue[@node_journal.HostError] = "(services, cause, cancelled, denied, changed, failed) => services.refusal(cause, cancelled, denied, changed, failed)"

///|
extern "js" fn NodeStatusServices::observe(
  self : Self,
  original : @publication_host.ClientSavedSubmissionSnapshot,
  at : Int64,
  done : (String, @publication.PublicationContract?, NodeStatusEvidence) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(services, original, at, done, refused) =>
  #|  services.observe(original, at).then(value => done(value.wire, value.manifest, value), refused)

///|
extern "js" fn NodeStatusServices::current(
  self : Self,
  evidence : NodeStatusEvidence,
) -> Unit = "(services, evidence) => services.current(evidence)"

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
fn NodeStatusServices::issue(
  self : Self,
  cause : @node_journal.HostError,
  journal~ : Bool = false,
) -> @publication_host.ClientStatusIssue[@node_journal.HostError] {
  self.refusal(
    cause,
    () => StatusCancelled,
    () => StatusAccessDenied,
    () => StatusObservationChanged,
    () => {
      if journal {
        StatusJournalFailure(cause)
      } else {
        StatusObservationFailure(cause)
      }
    },
  )
}

///|
#export_name("clientNodeStatusRun")
pub fn client_node_status_run(
  facts : @node_journal.Journal,
  services : NodeStatusServices,
  fund : (Int64, Int64) -> Bool,
  release : () -> @js_async.Promise[Unit],
  read_only : Bool,
) -> @js_async.Promise[NodeStatusOutcome] {
  @js_async.Promise::from_async(() => {
    let observation_issue = cause => services.issue(cause)
    let guard_conflict = Ref(false)
    let journal = facts.bind(
      (rows, stamp, purpose) => {
        read_node_saved_status_original(services, rows, stamp, purpose)
      },
      (rows, plan, evidence) => {
        services.stage(rows, evidence, (guard_row, change) => {
          client_visit_node_journal_write_plan(plan, guard_row, change, () => {
            guard_conflict.val = true
          })
        })
      },
      () => services.rollback(),
      cause => services.issue(cause, journal=true),
      issue => {
        if guard_conflict.val || issue is StatusObservationChanged {
          Conflict(issue)
        } else {
          DefinitelyNotCommitted(issue)
        }
      },
    )
    let observer : @publication_host.ClientStatusObservationPort[
      @publication_host.ClientSavedSubmissionSnapshot,
      NodeStatusEvidence,
      @node_journal.HostError,
    ] = {
      authorize: () => {
        @node_journal.await_host(
          (done, refused) => services.authorize(done, refused),
          observation_issue,
          StatusAccessDenied,
        ).bind(allowed => if allowed { Ok(()) } else { Err(StatusAccessDenied) })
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
          observation_issue,
          StatusOriginalUnavailable,
        )
      },
      current: evidence => {
        @node_journal.attempt(() => services.current(evidence)).map_err(
          observation_issue,
        )
      },
      release: _ => {
        @node_journal.await_action(
          release,
          cause => StatusObservationFailure(cause),
          StatusOriginalUnavailable,
        )
      },
    }
    let result = @publication_host.client_status_saved_run(
      journal,
      observer,
      @node_journal.host_clock(),
      fund,
      @node_journal.same_stamp,
      read_only~,
      project_control=true,
    )
    finish_node_status(result)
  })
}

///|
extern "js" fn node_status_wire(wire : String) -> NodeStatusOutcome = "(wire) => ({wire})"

///|
extern "js" fn node_status_failure(
  kind : String,
  code : String,
  cause : @node_journal.HostError,
) -> NodeStatusOutcome = "(kind, code, cause) => ({kind, code, cause})"

///|
extern "js" fn absent_status_cause() -> @node_journal.HostError = "() => undefined"

///|
extern "js" fn node_status_issue_data(
  issue : @publication_host.ClientSavedRunStateUpdateIssue,
) -> @node_journal.HostError = "(issue) => issue"

///|
fn finish_node_status(
  result : Result[
    String,
    @publication_host.ClientStatusIssue[@node_journal.HostError],
  ],
) -> NodeStatusOutcome raise {
  guard result is Err(issue) else { return node_status_wire(result.unwrap()) }
  let (kind, code, cause) = match issue {
    StatusCancelled => ("cancelled", "RunStateCancelled", None)
    StatusStateFailure(issue) =>
      ("state", "MoonBitHostFailure", Some(node_status_issue_data(issue)))
    StatusAccessDenied => ("refused", "RunStateAccessDenied", None)
    StatusObservationChanged => ("refused", "RunStateObservationChanged", None)
    StatusCommitUnknown(cause) => ("refused", "RunStateCommitUnknown", cause)
    StatusExecutionFailure(cause) => raise cause
    StatusJournalFailure(cause)
    | StatusObservationFailure(cause)
    | StatusClockFailure(cause) =>
      ("refused", "RunStateObservationUnavailable", Some(cause))
    StatusOriginalUnavailable | StatusForeignOriginal =>
      ("refused", "RunStateObservationUnavailable", None)
  }
  node_status_failure(kind, code, cause.unwrap_or_else(absent_status_cause))
}
