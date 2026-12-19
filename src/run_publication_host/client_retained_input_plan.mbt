///|
/// Join a received Native plan to the checked original producer and current
/// trusted movement Owners. Admission grants no receiver reservation, borrow
/// or consumer start. The caller must save it under its existing revision
/// fence and revalidate before delivery across any asynchronous boundary.
pub fn validate_client_retained_input_plan(
  producer : ClientRetainedInputProducer,
  intent : @remote.RemoteRetainedInputIntent,
  plan : @remote.RemoteRetainedInputPlan,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  validate_client_retained_input_plan_with(
    producer, intent, plan, current, true,
  )
}

///|
/// Validate a saved plan for physical delivery, without admitting its consumer.
pub fn validate_client_retained_input_plan_for_send(
  producer : ClientRetainedInputProducer,
  intent : @remote.RemoteRetainedInputIntent,
  plan : @remote.RemoteRetainedInputPlan,
  current : ClientRetainedInputCurrent,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  validate_client_retained_input_plan_with(
    producer, intent, plan, current, false,
  )
}

///|
fn validate_client_retained_input_plan_with(
  producer : ClientRetainedInputProducer,
  intent : @remote.RemoteRetainedInputIntent,
  plan : @remote.RemoteRetainedInputPlan,
  current : ClientRetainedInputCurrent,
  require_live_destination : Bool,
) -> Result[Unit, ClientRetainedTaskInputIssue] {
  if !client_retained_input_intent_matches_placement(intent, current) {
    return Err(ForeignTransfer)
  }
  match validate_client_retained_input_intent(producer, intent) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let request = @remote.remote_retained_input_plan_transfer(plan)
  let expected = match
    @remote.prepare_remote_retained_input_plan(
      intent,
      client_retained_input_producer_subject(producer),
      client_retained_input_producer_evidence(producer),
      request,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignTransfer)
  }
  if @remote.remote_retained_input_plan_identity(plan) !=
    @remote.remote_retained_input_plan_identity(expected) ||
    @remote.remote_retained_input_plan_json(plan) !=
    @remote.remote_retained_input_plan_json(expected) {
    return Err(ForeignTransfer)
  }
  // Intent validation already observed the producer. No live owner is called
  // during the plan match. The transfer guard observes the producer again
  // after authorization, which can begin cleanup or replace the attempt.
  validate_client_retained_input_transfer_after_producer_observation(
    producer, request, current, require_live_destination,
  )
}
