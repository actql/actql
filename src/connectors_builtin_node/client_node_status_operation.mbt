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
type ClientNodeStatusWrite = @publication_host.ClientJournalPhysicalWritePlan

///|
#external
type NodeSavedStatusSource

///|
#external
priv type NodeSavedStatusEvidence

///|
#external
priv type NodeSavedStatusAttempt

///|
extern "js" fn node_status_invoke(
  action : () -> Unit,
  refused : (ClientNodeStatusHandle) -> Unit,
) -> Unit =
  #|(action, refused) => {
  #|  try { action(); } catch (cause) { refused(cause); }
  #|}

///|
fn[T] node_status_sync(action : () -> T) -> Result[T, ClientNodeStatusHandle] {
  let result = Ref(None)
  node_status_invoke(() => result.val = Some(Ok(action())), cause => {
    result.val = Some(Err(cause))
  })
  result.val.unwrap()
}

///|
fn[T] node_status_receive(
  read : ((T) -> Unit) -> Unit,
) -> Result[T, ClientNodeStatusHandle] {
  node_status_sync(() => {
    let result = Ref(None)
    read(value => result.val = Some(value))
    result.val.unwrap()
  })
}

///|
async fn[T] node_status_await(
  start : ((T) -> Unit, (ClientNodeStatusHandle) -> Unit) -> @js_async.Promise[
    Unit,
  ],
  failure : (ClientNodeStatusHandle) -> ClientNodeStatusIssue,
  unavailable : ClientNodeStatusIssue,
) -> Result[T, ClientNodeStatusIssue] {
  let result = Ref(Err(unavailable))
  start(value => result.val = Ok(value), cause => {
    result.val = Err(failure(cause))
  }).wait() catch {
    _ => return Err(unavailable)
  }
  result.val
}

///|
fn[Attempt] status_acknowledged(
  stamp : @publication_host.ClientJournalOriginalDataStamp?,
) -> @publication_host.ClientStatusCommitObservation[
  Attempt,
  ClientNodeStatusHandle,
] {
  {
    reply: @publication_host.ReturnedSuccess,
    state: Some(@publication_host.NoActiveTransaction),
    stamp,
    attempt: None,
    cause: None,
  }
}

///|
fn[Attempt] status_reply_lost(
  attempt : Attempt?,
  cause : ClientNodeStatusHandle,
) -> @publication_host.ClientStatusCommitObservation[
  Attempt,
  ClientNodeStatusHandle,
] {
  {
    reply: @publication_host.ReturnedFailure(@publication_host.StepReplyLost),
    state: None,
    stamp: None,
    attempt,
    cause: Some(cause),
  }
}

///|
extern "js" fn node_status_error_code(cause : ClientNodeStatusHandle) -> String = "(cause) => typeof cause?.code === 'string' ? cause.code : ''"

///|
extern "js" fn NodeSavedStatusSource::cancelled(self : Self) -> Bool = "(source) => source.cancelled()"

///|
fn NodeSavedStatusSource::issue(
  self : Self,
  cause : ClientNodeStatusHandle,
  journal~ : Bool = false,
) -> ClientNodeStatusIssue {
  if self.cancelled() {
    return @publication_host.StatusCancelled
  }
  match node_status_error_code(cause) {
    "RunStateAccessDenied" => @publication_host.StatusAccessDenied
    "RunStateObservationChanged" => @publication_host.StatusObservationChanged
    _ if journal => @publication_host.StatusJournalFailure(cause)
    _ => @publication_host.StatusObservationFailure(cause)
  }
}

///|
extern "js" fn NodeSavedStatusSource::authorize(
  self : Self,
  done : (Bool) -> Unit,
  failed : (ClientNodeStatusHandle) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (source, done, failed) => {
  #|  let allowed;
  #|  try { allowed = await source.authorize(); }
  #|  catch (cause) { failed(cause); return; }
  #|  done(allowed === true);
  #|}

///|
extern "js" fn NodeSavedStatusSource::read(
  self : Self,
  same_stamp : (
    @publication_host.ClientJournalOriginalDataStamp,
    @publication_host.ClientJournalOriginalDataStamp,
  ) -> Bool,
  receive : (
    @publication_host.ClientSavedSubmissionSnapshot,
    @publication_host.ClientJournalOriginalDataStamp?,
  ) -> Unit,
) -> Unit =
  #|(source, sameStamp, receive) => {
  #|  const {snapshot, stamp} = source.read(sameStamp);
  #|  receive(snapshot, stamp);
  #|}

///|
extern "js" fn NodeSavedStatusSource::observe(
  self : Self,
  original : @publication_host.ClientSavedSubmissionSnapshot,
  at : Int64,
  done : (String, @publication.PublicationContract?, NodeSavedStatusEvidence) -> Unit,
  failed : (ClientNodeStatusHandle) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (source, original, at, done, failed) => {
  #|  let observation;
  #|  try { observation = await source.observe(original, at); }
  #|  catch (cause) { failed(cause); return; }
  #|  done(observation.wire, observation.manifest, observation);
  #|}

///|
extern "js" fn NodeSavedStatusSource::current(
  self : Self,
  evidence : NodeSavedStatusEvidence,
) -> Unit = "(source, evidence) => source.current(evidence)"

///|
extern "js" fn NodeSavedStatusSource::release(
  self : Self,
  done : (Unit) -> Unit,
  failed : (ClientNodeStatusHandle) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (source, done, failed) => {
  #|  try { await source.release(); } catch (cause) { failed(cause); return; }
  #|  done(undefined);
  #|}

///|
extern "js" fn NodeSavedStatusSource::publish(
  self : Self,
  evidence : NodeSavedStatusEvidence,
  visit : (
    (String, String, Double, Double, Bytes) -> Bool,
    (String, String, Bool, Double, Double, Bytes) -> Bool,
  ) -> Bool,
  acknowledged : (@publication_host.ClientJournalOriginalDataStamp) -> Unit,
  lost : (NodeSavedStatusAttempt, ClientNodeStatusHandle) -> Unit,
) -> Unit =
  #|(source, evidence, visit, acknowledged, lost) => {
  #|  const result = source.publish(evidence, visit);
  #|  if (result.acknowledged) acknowledged(result.stamp);
  #|  else lost(result, result.primary);
  #|}

///|
extern "js" fn NodeSavedStatusSource::recover(
  self : Self,
  attempt : NodeSavedStatusAttempt,
  confirm : (@publication_host.ClientSavedSubmissionSnapshot) -> Bool,
) -> Bool = "(source, attempt, confirm) => source.recover(attempt, confirm)"

///|
extern "js" fn NodeSavedStatusSource::fund(
  self : Self,
  retained_low : Double,
  retained_high : Double,
  working_low : Double,
  working_high : Double,
) -> Bool = "(source, rl, rh, wl, wh) => source.fund(rl, rh, wl, wh)"

///|
extern "js" fn node_status_clock(monotonic : Bool) -> Int64 = "(monotonic) => monotonic ? process.hrtime.bigint() / 1000000n : BigInt(Date.now())"

///|
extern "js" fn node_status_result(
  ok : Bool,
  wire_or_code : String,
  cause : ClientNodeStatusHandle,
) -> ClientNodeStatusHandle = "(ok, wireOrCode, cause) => Object.freeze({ok, wireOrCode, cause})"

///|
#export_name("clientNodeStatusRun")
pub fn client_node_status_run(
  source : NodeSavedStatusSource,
  read_only : Bool,
) -> @js_async.Promise[ClientNodeStatusHandle] {
  @js_async.Promise::from_async(() => {
    let journal : @publication_host.ClientStatusJournalPort[
      @publication_host.ClientSavedSubmissionSnapshot,
      NodeSavedStatusEvidence,
      ClientNodeStatusWrite,
      NodeSavedStatusAttempt,
      ClientNodeStatusHandle,
    ] = {
      read_original: () => {
        node_status_receive(receive => {
          source.read((before, current) => before.same_original_data(current), (
            original,
            stamp,
          ) => {
            let read : ClientNodeStatusRead = { original, stamp, }
            receive(read)
          })
        }).map_err(cause => source.issue(cause, journal=true))
      },
      compare_exchange: (plan, evidence) => {
        node_status_receive(receive => {
          source.publish(
            evidence,
            (guard_row, mutation) => {
              client_visit_node_journal_write_plan(plan, guard_row, mutation)
            },
            stamp => receive(status_acknowledged(Some(stamp))),
            (attempt, cause) => receive(status_reply_lost(Some(attempt), cause)),
          )
        }).map_err(cause => source.issue(cause, journal=true))
      },
      read_attempt: (attempt, confirm) => {
        node_status_sync(() => {
          source.recover(attempt, original => {
            confirm({ original, stamp: None, })
          })
        }).map_err(cause => source.issue(cause, journal=true))
      },
    }
    let observer : @publication_host.ClientStatusObservationPort[
      @publication_host.ClientSavedSubmissionSnapshot,
      NodeSavedStatusEvidence,
      ClientNodeStatusHandle,
    ] = {
      authorize: () => {
        node_status_await(
          (done, failed) => source.authorize(done, failed),
          cause => source.issue(cause),
          @publication_host.StatusAccessDenied,
        ).bind(allowed => {
          if allowed {
            Ok(())
          } else {
            Err(@publication_host.StatusAccessDenied)
          }
        })
      },
      observe: (original, at) => {
        node_status_await(
          (done, failed) => {
            source.observe(
              original,
              at,
              (value, manifest, evidence) => {
                done({ value, manifest, evidence, })
              },
              failed,
            )
          },
          cause => source.issue(cause),
          @publication_host.StatusOriginalUnavailable,
        )
      },
      current: evidence => {
        node_status_sync(() => source.current(evidence)).map_err(cause => {
          source.issue(cause)
        })
      },
      release: _ => {
        node_status_await(
          (done, failed) => source.release(done, failed),
          cause => @publication_host.StatusObservationFailure(cause),
          @publication_host.StatusOriginalUnavailable,
        )
      },
    }
    let clock : @publication_host.ClientStatusClock[ClientNodeStatusHandle] = {
      read: source => {
        node_status_sync(() => {
          node_status_clock(source is @publication_host.MonotonicMilliseconds)
        }).map_err(cause => @publication_host.StatusClockFailure(cause))
      },
    }
    let result = @publication_host.client_status_saved_run(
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
        source.fund(
          retained.low.to_double(),
          retained.high.to_double(),
          working.low.to_double(),
          working.high.to_double(),
        )
      },
      read_only~,
      project_control=true,
    )
    finish_client_node_status(result, node_status_result)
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
#external
type NodeRequestStatusSource

///|
#external
priv type NodeRequestStatusFrame

///|
#external
priv type NodeRequestStatusEvidence

///|
type ClientNodeRequestStatusOriginal = @publication_host.ClientStatusRequestOriginal[
  NodeRequestStatusFrame,
]

///|
type ClientNodeRequestStatusRead = @publication_host.ClientStatusJournalRead[
  ClientNodeRequestStatusOriginal,
]

///|
extern "js" fn NodeRequestStatusSource::authorize(
  self : Self,
  done : (Unit) -> Unit,
  failed : (ClientNodeStatusHandle) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (source, done, failed) => {
  #|  try { await source.authorize(); } catch (cause) { failed(cause); return; }
  #|  done(undefined);
  #|}

///|
extern "js" fn NodeRequestStatusSource::read(
  self : Self,
  receive : (
    NodeRequestStatusFrame,
    String,
    Int64,
    String?,
    Int32,
    Bool,
    Bool,
    Bool,
    Bool,
  ) -> Unit,
) -> Unit =
  #|(source, receive) => {
  #|  const original = source.read();
  #|  const {frame, runId, revision, priorKey} = original;
  #|  receive(original, runId, revision, priorKey,
  #|    frame.revision, frame.cancellationRequested, frame.physicalStartReserved === false,
  #|    frame.preDispatchFailureConfirmed, frame.physicalCloseConfirmed);
  #|}

///|
extern "js" fn NodeRequestStatusSource::observe(
  self : Self,
  frame : NodeRequestStatusFrame,
  at : Int64,
  done : (String, NodeRequestStatusEvidence) -> Unit,
  failed : (ClientNodeStatusHandle) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (source, frame, at, done, failed) => {
  #|  let evidence;
  #|  try { evidence = await source.observe(frame, new Date(Number(at)).toISOString()); }
  #|  catch (cause) { failed(cause); return; }
  #|  done(evidence.wire, evidence);
  #|}

///|
extern "js" fn NodeRequestStatusEvidence::current(self : Self) -> Bool = "(evidence) => evidence.current() === true"

///|
extern "js" fn NodeRequestStatusSource::publish(
  self : Self,
  frame : NodeRequestStatusFrame,
  revision : Int64,
  key : String,
) -> Unit = "(source, frame, revision, key) => source.publish(frame, Number(revision), key)"

///|
extern "js" fn NodeRequestStatusSource::same(
  self : Self,
  before : NodeRequestStatusFrame,
  after : NodeRequestStatusFrame,
  changed : Bool,
  revision : Int64,
  key : String,
) -> Bool = "(source, before, after, changed, revision, key) => source.same(before, after, changed ? {revision: Number(revision), key} : undefined)"

///|
fn node_request_status_issue(
  cause : ClientNodeStatusHandle,
  journal~ : Bool = false,
) -> ClientNodeStatusIssue {
  if node_status_error_code(cause) == "RunStateObservationChanged" {
    @publication_host.StatusObservationChanged
  } else if journal {
    @publication_host.StatusJournalFailure(cause)
  } else {
    @publication_host.StatusObservationFailure(cause)
  }
}

///|
#export_name("clientNodeRequestStatusRun")
pub fn client_node_request_status_run(
  source : NodeRequestStatusSource,
) -> @js_async.Promise[ClientNodeStatusHandle] {
  @js_async.Promise::from_async(() => {
    let journal : @publication_host.ClientStatusJournalPort[
      ClientNodeRequestStatusOriginal,
      NodeRequestStatusEvidence,
      (NodeRequestStatusFrame, @publication_host.ClientStatusRequestStateWrite),
      NodeRequestStatusFrame,
      ClientNodeStatusHandle,
    ] = {
      read_original: () => {
        node_status_receive(receive => {
          source.read((
            frame,
            run_id,
            revision,
            key,
            control_revision,
            cancellation_requested,
            physically_unstarted,
            pre_dispatch_failure_confirmed,
            physical_close_confirmed,
          ) => {
            let control : @publication.RunControlFacts = {
              revision: control_revision,
              cancellation_requested,
              physically_unstarted,
              pre_dispatch_failure_confirmed,
              physical_close_confirmed,
            }
            let read : ClientNodeRequestStatusRead = {
              original: {
                frame,
                run_id,
                revision,
                key,
                control: Some(control),
              },
              stamp: None,
            }
            receive(read)
          })
        }).map_err(cause => node_request_status_issue(cause, journal=true))
      },
      compare_exchange: (write, evidence) => {
        let (frame, change) = write
        match
          node_status_sync(() => {
            if !evidence.current() {
              return false
            }
            source.publish(frame, change.revision, change.key)
            true
          }) {
          Ok(true) => Ok(status_acknowledged(None))
          Ok(false) => Err(@publication_host.StatusObservationChanged)
          Err(cause) if node_status_error_code(cause) ==
            "ClientRunStateObservationUnknown" =>
            Ok(status_reply_lost(None, cause))
          Err(cause) => Err(node_request_status_issue(cause, journal=true))
        }
      },
      read_attempt: (_, _) => Ok(false),
    }
    let observer : @publication_host.ClientStatusObservationPort[
      ClientNodeRequestStatusOriginal,
      NodeRequestStatusEvidence,
      ClientNodeStatusHandle,
    ] = {
      authorize: () => {
        node_status_await(
          (done, failed) => source.authorize(done, failed),
          cause => node_request_status_issue(cause),
          @publication_host.StatusAccessDenied,
        )
      },
      observe: (original, at) => {
        node_status_await(
          (done, failed) => {
            source.observe(
              original.frame,
              at,
              (value, evidence) => done({ value, manifest: None, evidence, }),
              failed,
            )
          },
          cause => node_request_status_issue(cause),
          @publication_host.StatusOriginalUnavailable,
        )
      },
      current: evidence => {
        match node_status_sync(() => evidence.current()) {
          Ok(true) => Ok(())
          Ok(false) => Err(@publication_host.StatusObservationChanged)
          Err(cause) => Err(node_request_status_issue(cause))
        }
      },
      release: _ => Ok(()),
    }
    let clock : @publication_host.ClientStatusClock[ClientNodeStatusHandle] = {
      read: source => {
        node_status_sync(() => {
          node_status_clock(source is @publication_host.MonotonicMilliseconds)
        }).map_err(cause => @publication_host.StatusClockFailure(cause))
      },
    }
    let result = @publication_host.client_status_request_run(
      journal,
      observer,
      clock,
      (before, after, change) => {
        node_status_sync(() => {
          match change {
            None => source.same(before, after, false, 0L, "")
            Some(change) =>
              source.same(before, after, true, change.revision, change.key)
          }
        }).map_err(cause => node_request_status_issue(cause, journal=true))
      },
    )
    finish_client_node_status(result, node_status_result)
  })
}
