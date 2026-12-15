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
#export_name("clientRecoverNodeApprovedContinuations")
pub fn client_recover_node_approved_continuations(
  clock : ClientNodeCheckpointClock,
  utc : String,
  recover_effects : Bool,
  ports : ClientNodeApprovedRecoveryPorts,
) -> Unit {
  let observed_at = checkpoint_wall_ms(utc)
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
