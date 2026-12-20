///|
fn physical_delivery_released(
  cleanup : RemoteCleanupState,
  material_available : Bool,
  quarantined_capacity : Bool,
) -> Bool {
  cleanup == CleanupReleased && !material_available && !quarantined_capacity
}

///|
/// Release discharges physical custody independently of the execution outcome.
pub fn remote_dispatch_response_can_retire_release_delivery(
  response : RemoteDispatchResponse,
) -> Bool {
  cleanup_state_from_code(response.cleanup) is Ok(cleanup) &&
  physical_delivery_released(
    cleanup,
    response.material_available,
    response.quarantined_capacity,
  )
}

///|
/// For a durable owner only the current committed observation can prove release.
pub fn coordinator_can_retire_release_delivery(
  record : CoordinatorDispatchIntentRecord,
) -> Bool {
  record.site_revision >= 0 &&
  cleanup_state_from_code(record.site_cleanup) is Ok(cleanup) &&
  physical_delivery_released(
    cleanup,
    record.site_material_available,
    record.site_quarantined_capacity,
  )
}

///|
/// Observe cleanup of an already admitted output without accepting new
/// evidence. A delayed status from the same Site cannot supply new output
/// proof once the original Work has moved to releasing its copy.
pub fn prepare_coordinator_output_release_observation(
  record : CoordinatorDispatchIntentRecord,
  response : RemoteDispatchResponse,
) -> Result[CoordinatorDispatchTransition, DispatchIssue] {
  guard response.kind is StatusReply &&
    valid_cid(record.accepted_evidence_cid) &&
    valid_cid(record.accepted_subject_cid) &&
    valid_cid(record.accepted_measurement_cid) &&
    response.source_observation is None else {
    return Err(InvalidTransition)
  }
  prepare_coordinator_response_observation(record, response).bind(transition => {
    if transition.next_accepted_evidence_cid == record.accepted_evidence_cid &&
      transition.next_accepted_subject_cid == record.accepted_subject_cid &&
      transition.next_accepted_measurement_cid ==
      record.accepted_measurement_cid {
      Ok(transition)
    } else {
      Err(InvalidTransition)
    }
  })
}

///|
/// A cancelled Work observes only the Site's execution and cleanup planes.
/// A success racing cancellation may still be reported by the Site, but
/// its output cannot become new evidence owned by the cancelled Work.
pub fn remote_dispatch_cancellation_cleanup_status(
  response : RemoteDispatchResponse,
) -> Result[RemoteDispatchResponse, DispatchIssue] {
  guard response.kind is StatusReply else { return Err(InvalidTransition) }
  Ok({
    ..response,
    evidence: None,
    subject: None,
    measurement: None,
    source_observation: None,
  })
}

///|
/// Delivery custody is discharged only after terminal execution and explicit
/// physical release. This is not Run cancellation confirmation: success may
/// win a cancellation race, and recovery-after-loss is not a release receipt.
fn cancellation_delivery_can_retire(
  execution : RemoteExecutionState,
  cleanup : RemoteCleanupState,
  material_available : Bool,
  quarantined_capacity : Bool,
) -> Bool {
  execution is (NativeSettled | ExecutionFailed | ExecutionCancelled) &&
  physical_delivery_released(cleanup, material_available, quarantined_capacity)
}

///|
fn cancellation_delivery_from_codes(
  execution : Int32,
  cleanup : Int32,
  material_available : Bool,
  quarantined_capacity : Bool,
) -> Bool {
  match
    (execution_state_from_code(execution), cleanup_state_from_code(cleanup)) {
    (Ok(execution), Ok(cleanup)) =>
      cancellation_delivery_can_retire(
        execution, cleanup, material_available, quarantined_capacity,
      )
    _ => false
  }
}

///|
/// Project an admitted response. The Host must durably admit that observation
/// before retiring its delivery waiter; an absent or lost response is no proof.
pub fn remote_dispatch_response_can_retire_cancellation_delivery(
  response : RemoteDispatchResponse,
) -> Bool {
  cancellation_delivery_from_codes(
    response.execution,
    response.cleanup,
    response.material_available,
    response.quarantined_capacity,
  )
}

///|
/// Project only the latest durably committed Coordinator observation. This
/// retires Cancel delivery custody, without changing Site or Run state.
pub fn coordinator_can_retire_cancellation_delivery(
  record : CoordinatorDispatchIntentRecord,
) -> Bool {
  record.site_revision >= 0 &&
  cancellation_delivery_from_codes(
    record.site_execution,
    record.site_cleanup,
    record.site_material_available,
    record.site_quarantined_capacity,
  )
}
