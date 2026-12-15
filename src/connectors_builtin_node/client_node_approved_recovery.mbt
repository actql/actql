///|
type NodeWaitingReview = (ClientNodeCheckpointResumeTarget) -> Unit

///|
type NodeApprovedRecoveryPageRead = (
  String,
  (FixedArray[ClientNodeCheckpointResumeCandidate], NodeWaitingReview) -> Unit,
) -> ClientNodeCheckpointResumePage

///|
pub(all) struct ClientNodeApprovedRecoveryPorts {
  read_page : NodeApprovedRecoveryPageRead
  schedule_model : (Double) -> Unit
  launch_model : (ClientNodeCheckpointResumeTarget) -> Unit
  launch_effect : (ClientNodeCheckpointResumeTarget) -> Unit
  launch_target_read : (ClientNodeCheckpointResumeTarget) -> Unit
}

///|
fn ClientNodeCheckpointClock::recover_effect_candidates(
  self : Self,
  candidates : FixedArray[ClientNodeCheckpointResumeCandidate],
  observed_at : Double,
  launch : (ClientNodeCheckpointResumeTarget) -> Unit,
) -> Unit {
  for candidate in candidates {
    let ready_at = candidate.ready_at_ms.to_double()
    if ready_at <= observed_at {
      launch(candidate.target)
    } else {
      self.schedule(Run(candidate.target.run_definition_cid), ready_at, _ => {
        launch(candidate.target)
      })
    }
  }
}

///|
fn client_recover_node_approved_continuations(
  clock : ClientNodeCheckpointClock,
  observed_at : Double,
  recover_effects : Bool,
  ports : ClientNodeApprovedRecoveryPorts,
) -> Unit {
  for after = "" {
    let page = (ports.read_page)(after, (waiting, close) => {
      for candidate in waiting {
        let expiry = candidate.ready_at_ms.to_double()
        if expiry > observed_at {
          (ports.schedule_model)(expiry)
        } else {
          close(candidate.target)
        }
      }
    })
    if recover_effects {
      clock.recover_effect_candidates(
        page.effects,
        observed_at,
        ports.launch_effect,
      )
      clock.recover_effect_candidates(
        page.targets,
        observed_at,
        ports.launch_target_read,
      )
    }
    // The answer setting only controls launch by the request that resolves
    // the Checkpoint. A saved Model continuation is recovered here.
    for candidate in page.models {
      let ready_at = candidate.ready_at_ms.to_double()
      if ready_at <= observed_at {
        (ports.launch_model)(candidate.target)
      } else {
        (ports.schedule_model)(ready_at)
      }
    }
    if page.next == "" {
      break
    }
    continue page.next
  }
}

///|
pub(all) struct ClientNodeHostApprovedRecoveryPorts {
  observe_physical : () -> NodeRunRequestValue
  begin_page : (NodeRunRequestValue) -> Unit
  funding : (NodeRunRequestValue) -> NodeRunRequestValue
  current : () -> Unit
  read_page : (NodeRunRequestValue, String, NodeRunRequestValue) -> ClientNodeCheckpointResumePage
  close_waiting : (
    ClientNodeCheckpointResumeTarget,
    String,
    Bool,
    NodeRunRequestValue,
  ) -> (Bool, Bool)
  dispatch_operation : (NodeRunRequestValue) -> NodeRunRequestValue
  retire_source : (NodeRunRequestValue) -> Unit
  finish_page : (NodeRunRequestValue) -> Unit
  schedule_model : (Double) -> Unit
  launch_model : (ClientNodeCheckpointResumeTarget) -> Unit
  launch_effect : (ClientNodeCheckpointResumeTarget) -> Unit
  launch_target_read : (ClientNodeCheckpointResumeTarget) -> Unit
}

///|
extern "js" fn node_approved_recovery_request(
  principal : String,
  connection : NodeRunRequestValue,
  after : String,
  limit : Int32,
) -> NodeRunRequestValue =
  #|(principalId, connection, after, limit) => ({principalId, connection, after, limit})

///|
extern "js" fn node_approved_recovery_access(
  funding : NodeRunRequestValue,
  current : () -> Bool,
) -> NodeRunRequestValue =
  #|(funding, current) => ({current, fund_body: funding.body, fund_run: funding.run,
  #|  fund_nested: funding.nested, fund_construction: funding.construction, fund_submission: funding.submission})

///|
extern "js" fn node_approved_recovery_ref(
  scope : NodeRunRequestValue,
  cid : String,
) -> NodeRunRequestValue =
  #|(scope, runDefinitionCid) => ({...scope, runDefinitionCid})

///|
extern "js" fn node_approved_recovery_failure(
  cause : @node_journal.HostError,
) -> ClientNodeCheckpointResumePage = "cause => { throw cause; }"

///|
#export_name("clientRecoverNodeHostApprovedContinuations")
pub fn client_recover_node_host_approved_continuations(
  clock : ClientNodeCheckpointClock,
  has_authorization : Bool,
  has_signing : Bool,
  recover_effects : Bool,
  principal : String,
  connection : NodeRunRequestValue,
  scope : NodeRunRequestValue,
  ports : ClientNodeHostApprovedRecoveryPorts,
) -> Unit {
  guard has_authorization && has_signing else { return }
  let physical = (ports.observe_physical)()
  let sampled = clock.sample_wall()
  let at = node_checkpoint_utc(sampled)
  client_recover_node_approved_continuations(
    clock,
    sampled.to_double(),
    recover_effects,
    {
      read_page: (after, visit_waiting) => {
        let work = node_approved_recovery_request(
          principal, connection, after, 16,
        )
        (ports.begin_page)(work)
        let read = @node_journal.attempt(() => {
          let access = node_approved_recovery_access((ports.funding)(work), () => {
            (ports.current)()
            true
          })
          let page = (ports.read_page)(physical, after, access)
          visit_waiting(page.waiting_reviews, target => {
            let reference = node_approved_recovery_ref(
              scope,
              target.run_definition_cid,
            )
            let stopped = node_run_request_missing(
              (ports.dispatch_operation)(reference),
            )
            let (_, retire) = (ports.close_waiting)(target, at, stopped, access)
            if retire {
              (ports.retire_source)(reference)
            }
          })
          page
        })
        // The waiting review and any acknowledgement share this exact Read.
        (ports.finish_page)(work)
        match read {
          Ok(page) => page
          Err(cause) => node_approved_recovery_failure(cause)
        }
      },
      schedule_model: ports.schedule_model,
      launch_model: ports.launch_model,
      launch_effect: ports.launch_effect,
      launch_target_read: ports.launch_target_read,
    },
  )
}
