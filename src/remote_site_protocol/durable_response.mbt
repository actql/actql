///|
pub fn coordinator_response_durable_json(
  durable : DurableCoordinatorDispatchRecord,
  transition : CoordinatorDispatchTransition,
  response : RemoteDispatchResponse,
) -> Result[String, DispatchIssue] {
  coordinator_dispatch_transition_durable_json(
    durable,
    transition,
    evidence=remote_dispatch_response_evidence(response),
    subject=remote_dispatch_response_subject(response),
    measurement=remote_dispatch_response_measurement(response),
    source_observation=remote_dispatch_response_source_observation(response),
  )
}

///|
pub fn durable_coordinator_accepted_site_output(
  durable : DurableCoordinatorDispatchRecord,
) -> Result[FixedArray[String], DispatchIssue] {
  match
    (
      durable_coordinator_dispatch_record_evidence(durable),
      durable_coordinator_dispatch_record_subject(durable),
      durable_coordinator_dispatch_record_measurement(durable),
    ) {
    (None, None, None) => Ok([])
    (Some(evidence), Some(subject), Some(measurement)) => {
      let request = durable_coordinator_dispatch_record_request(durable)
      if !remote_managed_output_subject_matches_evidence(
          subject, evidence, request,
        ) ||
        !remote_managed_output_subject_matches_measurement(subject, measurement) {
        return Err(InvalidJournal)
      }
      let evidence_cid = remote_execution_evidence_cid(evidence)
      let measurement_cid = remote_managed_output_measurement_cid(measurement)
      let fields = remote_managed_output_subject_projection(subject)
      Ok(
        FixedArray::makei(fields.length() + 2, index => {
          match index {
            0 => evidence_cid
            1 => measurement_cid
            _ => fields[index - 2]
          }
        }),
      )
    }
    _ => Err(InvalidJournal)
  }
}
