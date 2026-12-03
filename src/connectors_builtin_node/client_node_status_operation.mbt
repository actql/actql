///|
#external
type ClientNodeStatusHandle

///|
type ClientNodeStatusIssue = @publication_host.ClientStatusIssue[
  ClientNodeStatusHandle,
]

///|
type ClientNodeStatusRead = @publication_host.ClientStatusJournalRead[
  @publication_host.ClientSavedSubmissionSnapshot,
]

///|
type ClientNodeStatusObservation = @publication_host.ClientStatusObservation[
  ClientNodeStatusHandle,
]

///|
type ClientNodeStatusWrite = @publication_host.ClientStatusWritePlan[
  @publication_host.ClientSavedSubmissionSnapshot,
  ClientNodeStatusHandle,
  @publication_host.ClientStatusRowWrite,
]

///|
type ClientNodeStatusCommit = @publication_host.ClientStatusCommitObservation[
  ClientNodeStatusHandle,
  ClientNodeStatusHandle,
]

///|
type ClientNodeStatusAttempt = @publication_host.ClientStatusAttemptRead[
  @publication_host.ClientSavedSubmissionSnapshot,
]

///|
#export_name("clientNodeStatusRead")
pub fn client_node_status_read(
  original : @publication_host.ClientSavedSubmissionSnapshot,
  stamp : @publication_host.ClientJournalOriginalDataStamp?,
) -> Result[ClientNodeStatusRead, ClientNodeStatusIssue] {
  Ok({ original, stamp, })
}

///|
#export_name("clientNodeStatusSameStamp")
pub fn client_node_status_same_stamp(
  before : @publication_host.ClientJournalOriginalDataStamp,
  current : @publication_host.ClientJournalOriginalDataStamp,
) -> Bool {
  before.same_original_data(current)
}

///|
#export_name("clientNodeStatusObservation")
pub fn client_node_status_observation(
  wire : String,
  manifest : @publication.PublicationContract?,
  evidence : ClientNodeStatusHandle,
) -> Result[ClientNodeStatusObservation, ClientNodeStatusIssue] {
  Ok({ value: wire, manifest, evidence, })
}

///|
#export_name("clientNodeStatusStage")
pub fn client_node_status_stage(
  plan : ClientNodeStatusWrite,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  plan.change.guards.all(exact => {
    let revision = @publication_host.client_journal_physical_split_word64(
      exact.row.revision.reinterpret_as_uint64(),
    )
    guard_row(
      exact.namespace_name,
      exact.row.key,
      revision.low.to_double(),
      revision.high.to_double(),
      exact.row.body,
    )
  }) &&
  !plan.change.mutations.is_empty() &&
  plan.change.mutations.all(write => {
    client_visit_node_submission_mutation(
      write.target.namespace_name,
      write.target.key,
      write.expected_revision,
      write.body,
      mutation,
    )
  })
}

///|
#export_name("clientNodeStatusCommit")
pub fn client_node_status_commit(
  acknowledged : Bool,
  stamp : @publication_host.ClientJournalOriginalDataStamp?,
  has_attempt : Bool,
  attempt : ClientNodeStatusHandle,
  cause : ClientNodeStatusHandle,
) -> Result[ClientNodeStatusCommit, ClientNodeStatusIssue] {
  if acknowledged {
    Ok({
      reply: @publication_host.ReturnedSuccess,
      state: Some(@publication_host.NoActiveTransaction),
      stamp,
      attempt: None,
      cause: None,
    })
  } else {
    Ok({
      reply: @publication_host.ReturnedFailure(@publication_host.StepReplyLost),
      state: None,
      stamp: None,
      attempt: if has_attempt {
        Some(attempt)
      } else {
        None
      },
      cause: Some(cause),
    })
  }
}

///|
#export_name("clientNodeStatusOpenAttempt")
pub fn client_node_status_open_attempt(
  value : ClientNodeStatusRead?,
) -> Result[ClientNodeStatusAttempt, ClientNodeStatusIssue] {
  Ok(
    match value {
      None => @publication_host.StatusAttemptUnproven
      Some(original) => @publication_host.StatusAttemptObserved(original)
    },
  )
}

///|
#export_name("clientNodeStatusUnit")
pub fn client_node_status_unit() -> Result[Unit, ClientNodeStatusIssue] {
  Ok(())
}

///|
#export_name("clientNodeStatusMatch")
pub fn client_node_status_match(
  same : Bool,
) -> Result[Bool, ClientNodeStatusIssue] {
  Ok(same)
}

///|
#export_name("clientNodeStatusClock")
pub fn client_node_status_clock(
  sample : Int64,
) -> Result[Int64, ClientNodeStatusIssue] {
  Ok(sample)
}

///|
#export_name("clientNodeStatusProblem")
pub fn client_node_status_problem(
  kind : String,
  cause : ClientNodeStatusHandle,
) -> Result[Unit, ClientNodeStatusIssue] {
  Err(
    match kind {
      "access" => @publication_host.StatusAccessDenied
      "cancelled" => @publication_host.StatusCancelled
      "changed" => @publication_host.StatusObservationChanged
      "journal" => @publication_host.StatusJournalFailure(cause)
      "clock" => @publication_host.StatusClockFailure(cause)
      _ => @publication_host.StatusObservationFailure(cause)
    },
  )
}

///|
#export_name("clientNodeStatusRun")
pub fn client_node_status_run(
  authorize : () -> @js_async.Promise[Result[Unit, ClientNodeStatusIssue]],
  read_original : () -> Result[ClientNodeStatusRead, ClientNodeStatusIssue],
  observe : (@publication_host.ClientSavedSubmissionSnapshot, Int64) -> @js_async.Promise[
    Result[ClientNodeStatusObservation, ClientNodeStatusIssue],
  ],
  current : (ClientNodeStatusHandle) -> Result[Unit, ClientNodeStatusIssue],
  release : (ClientNodeStatusHandle) -> @js_async.Promise[
    Result[Unit, ClientNodeStatusIssue],
  ],
  publish : (ClientNodeStatusWrite, ClientNodeStatusHandle) -> Result[
    ClientNodeStatusCommit,
    ClientNodeStatusIssue,
  ],
  read_attempt : (ClientNodeStatusHandle, (ClientNodeStatusRead) -> Bool) -> Result[
    ClientNodeStatusAttempt,
    ClientNodeStatusIssue,
  ],
  sample_clock : (Bool) -> Result[Int64, ClientNodeStatusIssue],
  fund : (Double, Double, Double, Double) -> Bool,
  read_only : Bool,
  finish : (Bool, String, ClientNodeStatusHandle) -> ClientNodeStatusHandle,
) -> @js_async.Promise[ClientNodeStatusHandle] {
  @js_async.Promise::from_async(() => {
    let journal : @publication_host.ClientStatusJournalPort[
      Unit,
      @publication_host.ClientSavedSubmissionSnapshot,
      ClientNodeStatusHandle,
      @publication_host.ClientStatusRowWrite,
      ClientNodeStatusHandle,
      ClientNodeStatusHandle,
    ] = {
      read_original: _ => read_original(),
      compare_exchange: (_, plan) => publish(plan, plan.evidence),
      read_attempt: (attempt, confirm) => read_attempt(attempt, confirm),
    }
    let observer : @publication_host.ClientStatusObservationPort[
      Unit,
      @publication_host.ClientSavedSubmissionSnapshot,
      ClientNodeStatusHandle,
      ClientNodeStatusHandle,
    ] = {
      authorize: _ => {
        authorize().wait() catch {
          _ => Err(@publication_host.StatusAccessDenied)
        }
      },
      observe: (_, original, at) => {
        observe(original, at).wait() catch {
          _ => Err(@publication_host.StatusOriginalUnavailable)
        }
      },
      current: (_, evidence) => current(evidence),
      release: evidence => {
        release(evidence).wait() catch {
          _ => Err(@publication_host.StatusOriginalUnavailable)
        }
      },
    }
    let clock : @publication_host.ClientStatusClock[ClientNodeStatusHandle] = {
      read: source => {
        sample_clock(source is @publication_host.MonotonicMilliseconds)
      },
    }
    let result = @publication_host.client_status_saved_run(
      (),
      journal,
      observer,
      clock,
      (retained, working) => {
        let retained = @publication_host.client_journal_physical_split_word64(
          retained.reinterpret_as_uint64(),
        )
        let working = @publication_host.client_journal_physical_split_word64(
          working.reinterpret_as_uint64(),
        )
        fund(
          retained.low.to_double(),
          retained.high.to_double(),
          working.low.to_double(),
          working.high.to_double(),
        )
      },
      read_only~,
      project_control=true,
    )
    finish_client_node_status(result, finish)
  })
}

///|
extern "js" fn client_node_status_issue_data(
  issue : @publication_host.ClientSavedRunStateUpdateIssue,
) -> ClientNodeStatusHandle = "(issue) => issue"

///|
extern "js" fn client_node_status_absent_handle() -> ClientNodeStatusHandle = "() => undefined"

///|
fn finish_client_node_status(
  result : Result[String, ClientNodeStatusIssue],
  finish : (Bool, String, ClientNodeStatusHandle) -> ClientNodeStatusHandle,
) -> ClientNodeStatusHandle {
  match result {
    Err(@publication_host.StatusStateFailure(issue)) =>
      finish(false, "MoonBitHostFailure", client_node_status_issue_data(issue))
    Ok(wire) => finish(true, wire, client_node_status_absent_handle())
    Err(@publication_host.StatusAccessDenied) =>
      finish(false, "RunStateAccessDenied", client_node_status_absent_handle())
    Err(@publication_host.StatusObservationChanged) =>
      finish(
        false,
        "RunStateObservationChanged",
        client_node_status_absent_handle(),
      )
    Err(@publication_host.StatusObservationUnstable) =>
      finish(
        false,
        "RunStateObservationUnstable",
        client_node_status_absent_handle(),
      )
    Err(@publication_host.StatusCancelled) =>
      finish(false, "RunStateCancelled", client_node_status_absent_handle())
    Err(@publication_host.StatusCommitUnknown(cause)) =>
      finish(
        false,
        "RunStateCommitUnknown",
        cause.unwrap_or_else(client_node_status_absent_handle),
      )
    Err(
      @publication_host.StatusJournalFailure(cause)
      | @publication_host.StatusObservationFailure(cause)
      | @publication_host.StatusClockFailure(cause),
    ) => finish(false, "RunStateObservationUnavailable", cause)
    Err(_) =>
      finish(
        false,
        "RunStateObservationUnavailable",
        client_node_status_absent_handle(),
      )
  }
}

///|
type ClientNodeRequestStatusOriginal = @publication_host.ClientStatusRequestOriginal[
  ClientNodeStatusHandle,
]

///|
type ClientNodeRequestStatusRead = @publication_host.ClientStatusJournalRead[
  ClientNodeRequestStatusOriginal,
]

///|
#export_name("clientNodeRequestStatusRead")
pub fn client_node_request_status_read(
  frame : ClientNodeStatusHandle,
  run_id : String,
  revision : Int64,
  key : String?,
) -> Result[ClientNodeRequestStatusRead, ClientNodeStatusIssue] {
  Ok({ original: { frame, run_id, revision, key, }, stamp: None, })
}

///|
#export_name("clientNodeRequestStatusRun")
pub fn client_node_request_status_run(
  authorize : () -> @js_async.Promise[Result[Unit, ClientNodeStatusIssue]],
  read_original : () -> Result[
    ClientNodeRequestStatusRead,
    ClientNodeStatusIssue,
  ],
  observe : (ClientNodeStatusHandle, Int64) -> @js_async.Promise[
    Result[ClientNodeStatusObservation, ClientNodeStatusIssue],
  ],
  current : (ClientNodeStatusHandle) -> Result[Unit, ClientNodeStatusIssue],
  publish : (ClientNodeStatusHandle, ClientNodeStatusHandle, Int64, String) -> Result[
    ClientNodeStatusCommit,
    ClientNodeStatusIssue,
  ],
  same_frame : (
    ClientNodeStatusHandle,
    ClientNodeStatusHandle,
    Bool,
    Int64,
    String,
  ) -> Result[Bool, ClientNodeStatusIssue],
  sample_clock : (Bool) -> Result[Int64, ClientNodeStatusIssue],
  finish : (Bool, String, ClientNodeStatusHandle) -> ClientNodeStatusHandle,
) -> @js_async.Promise[ClientNodeStatusHandle] {
  @js_async.Promise::from_async(() => {
    let journal : @publication_host.ClientStatusJournalPort[
      Unit,
      ClientNodeRequestStatusOriginal,
      ClientNodeStatusHandle,
      @publication_host.ClientStatusRequestStateWrite,
      ClientNodeStatusHandle,
      ClientNodeStatusHandle,
    ] = {
      read_original: _ => read_original(),
      compare_exchange: (_, plan) => {
        publish(
          plan.read.original.frame,
          plan.evidence,
          plan.change.revision,
          plan.change.key,
        )
      },
      read_attempt: (_, _) => Ok(@publication_host.StatusAttemptUnproven),
    }
    let observer : @publication_host.ClientStatusObservationPort[
      Unit,
      ClientNodeRequestStatusOriginal,
      ClientNodeStatusHandle,
      ClientNodeStatusHandle,
    ] = {
      authorize: _ => {
        authorize().wait() catch {
          _ => Err(@publication_host.StatusAccessDenied)
        }
      },
      observe: (_, original, at) => {
        observe(original.frame, at).wait() catch {
          _ => Err(@publication_host.StatusOriginalUnavailable)
        }
      },
      current: (_, evidence) => current(evidence),
      release: _ => Ok(()),
    }
    let clock : @publication_host.ClientStatusClock[ClientNodeStatusHandle] = {
      read: source => {
        sample_clock(source is @publication_host.MonotonicMilliseconds)
      },
    }
    let result = @publication_host.client_status_request_run(
      (),
      journal,
      observer,
      clock,
      (before, after, change) => {
        match change {
          None => same_frame(before, after, false, 0L, "")
          Some(change) =>
            same_frame(before, after, true, change.revision, change.key)
        }
      },
    )
    finish_client_node_status(result, finish)
  })
}
