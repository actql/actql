///|
#export_name("clientValuesHostPrepareRetainedInputIntent")
pub fn client_values_host_prepare_retained_input_intent(
  producer : @host.ClientRetainedInputProducer,
  destination_grant_cid : String,
  route_capability_cid : String,
  source_grant_cid : String,
  transfer_attempt : String,
  transfer_expires_unix_ms : Int64,
  transfer_max_bytes : Int64,
  destination : ClientValuesHostRetainedDestination,
) -> Result[
  @remote.RemoteRetainedInputIntent,
  @host.ClientRetainedTaskInputIssue,
] {
  @host.prepare_client_retained_input_intent(
    producer,
    {
      destination_grant_cid,
      route_capability_cid,
      source_grant_cid,
      transfer_attempt,
      transfer_expires_unix_ms,
      transfer_max_bytes,
    },
    destination=destination.placement(),
  )
}

///|
#export_name("clientValuesHostAdmitRetainedInputIntent")
pub fn client_values_host_admit_retained_input_intent(
  producer : @host.ClientRetainedInputProducer,
  body : String,
  cid : String,
) -> Result[
  @remote.RemoteRetainedInputIntent,
  @host.ClientRetainedTaskInputIssue,
] {
  let intent = match
    @remote.admit_remote_retained_input_intent_json(
      body,
      cid,
      @host.client_retained_input_producer_dispatch(producer),
    ) {
    Ok(value) => value
    Err(_) => return Err(@host.InvalidBinding)
  }
  @host.validate_client_retained_input_intent(producer, intent).map(_ => intent)
}

///|
/// Historical wire is not authority to send it or start a consumer.
pub fn client_values_host_retained_input_intent_facts(
  intent : @remote.RemoteRetainedInputIntent,
) -> Array[String] {
  [
    @remote.remote_retained_input_intent_identity(intent),
    @remote.remote_retained_input_intent_json(intent),
  ]
}

///|
#export_name("clientValuesHostRetainedInputPlanEnvelope")
pub fn client_values_host_retained_input_plan_envelope(
  producer : @host.ClientRetainedInputProducer,
  intent : @remote.RemoteRetainedInputIntent,
) -> Result[String, @host.ClientRetainedTaskInputIssue] {
  match @host.validate_client_retained_input_intent(producer, intent) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match @remote.remote_poll_retained_input_plan_json(intent) {
    Ok(value) => Ok(value)
    Err(_) => Err(@host.Encoding)
  }
}

///|
/// Trusted live ports are shared with binding admission. The plan stage has
/// no receiver record yet, so it must not invent a committed Transfer.
pub struct ClientValuesHostRetainedInputPlan {
  producer : @host.ClientRetainedInputProducer
  intent : @remote.RemoteRetainedInputIntent
  plan : @remote.RemoteRetainedInputPlan
  current : @host.ClientRetainedInputCurrent
}

///|
#export_name("clientValuesHostAdmitRetainedInputPlan")
pub fn client_values_host_admit_retained_input_plan(
  producer : @host.ClientRetainedInputProducer,
  intent : @remote.RemoteRetainedInputIntent,
  body : String,
  cid : String,
  site_current : (String, String, String) -> Bool,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (String, String) -> Bool,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  destination : ClientValuesHostRetainedDestination,
) -> Result[
  ClientValuesHostRetainedInputPlan,
  @host.ClientRetainedTaskInputIssue,
] {
  let plan = match
    @remote.admit_remote_retained_input_plan_json(
      body, cid, intent, max_chunks, max_manifest_bytes, max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(@host.ForeignTransfer)
  }
  let current = retained_plan_current_ports(
    site_current, authority, now_unix_ms, authorized, destination,
  )
  @host.validate_client_retained_input_plan(producer, intent, plan, current).map(_ => {
      producer,
      intent,
      plan,
      current,
    },
  )
}

///|
#export_name("clientValuesHostValidateRetainedInputPlan")
pub fn client_values_host_validate_retained_input_plan(
  value : ClientValuesHostRetainedInputPlan,
) -> Result[Unit, @host.ClientRetainedTaskInputIssue] {
  @host.validate_client_retained_input_plan(
    value.producer,
    value.intent,
    value.plan,
    value.current,
  )
}

///|
/// Immutable evidence only. No payload reader, holding or borrow is issued.
pub fn client_values_host_retained_input_plan_facts(
  value : ClientValuesHostRetainedInputPlan,
) -> Result[Array[String], @host.ClientRetainedTaskInputIssue] {
  let request = @remote.remote_retained_input_plan_transfer(value.plan)
  let wire = match @transfer.request_json(request) {
    Ok(value) => value
    Err(_) => return Err(@host.Encoding)
  }
  let manifest = match @transfer.request_manifest_json(request) {
    Ok(value) => value
    Err(_) => return Err(@host.Encoding)
  }
  Ok([
    @remote.remote_retained_input_plan_identity(value.plan),
    @remote.remote_retained_input_plan_json(value.plan),
    @transfer.request_cid(request),
    wire,
    @transfer.request_manifest(request).manifest_cid,
    manifest,
  ])
}

///|
/// Recheck trusted live ports immediately before issuing the saved handoff.
#export_name("clientValuesHostRetainedInputTransferEnvelope")
pub fn client_values_host_retained_input_transfer_envelope(
  value : ClientValuesHostRetainedInputPlan,
) -> Result[String, @host.ClientRetainedTaskInputIssue] {
  match client_values_host_validate_retained_input_plan(value) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match @remote.remote_poll_retained_input_transfer_json(value.plan) {
    Ok(body) => Ok(body)
    Err(_) => Err(@host.Encoding)
  }
}

///|
/// Historical exact receiver evidence can be admitted after revocation. It
/// supplies no current availability, destination use, binding or start claim.
#export_name("clientValuesHostAdmitRetainedInputResult")
pub fn client_values_host_admit_retained_input_result(
  value : ClientValuesHostRetainedInputPlan,
  body : String,
  cid : String,
) -> Result[
  @remote.RemoteRetainedInputResult,
  @host.ClientRetainedTaskInputIssue,
] {
  match @remote.admit_remote_retained_input_result_json(body, cid, value.plan) {
    Ok(result) => Ok(result)
    Err(_) => Err(@host.ForeignTransfer)
  }
}

///|
pub fn client_values_host_retained_input_result_facts(
  value : @remote.RemoteRetainedInputResult,
) -> Result[Array[String], @host.ClientRetainedTaskInputIssue] {
  let record = @remote.remote_retained_input_result_record(value)
  let receipt = @remote.remote_retained_input_result_receipt(value)
  let transfer_reply = match @transfer.remote_transfer_reply_json(record) {
    Ok(body) => body
    Err(_) => return Err(@host.Encoding)
  }
  let receipt_json = match @transfer.destination_receipt_json(receipt) {
    Ok(body) => body
    Err(_) => return Err(@host.Encoding)
  }
  Ok([
    @remote.remote_retained_input_result_identity(value),
    @remote.remote_retained_input_result_json(value),
    @remote.remote_retained_input_plan_identity(
      @remote.remote_retained_input_result_plan(value),
    ),
    @transfer.record_request_identity(record),
    transfer_reply,
    @transfer.destination_receipt_cid(receipt),
    receipt_json,
  ])
}

///|
#export_name("clientValuesHostRetainedInputIntentFacts")
pub fn client_values_host_retained_input_intent_facts__js(
  js_arg_0 : @remote.RemoteRetainedInputIntent,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_retained_input_intent_facts(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostRetainedInputPlanFacts")
pub fn client_values_host_retained_input_plan_facts__js(
  js_arg_0 : ClientValuesHostRetainedInputPlan,
) -> Result[FixedArray[String], @host.ClientRetainedTaskInputIssue] {
  let js_boundary_export_result = client_values_host_retained_input_plan_facts(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostRetainedInputResultFacts")
pub fn client_values_host_retained_input_result_facts__js(
  js_arg_0 : @remote.RemoteRetainedInputResult,
) -> Result[FixedArray[String], @host.ClientRetainedTaskInputIssue] {
  let js_boundary_export_result = client_values_host_retained_input_result_facts(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
fn retained_plan_current_ports(
  site_current : (String, String, String) -> Bool,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (String, String) -> Bool,
  destination : ClientValuesHostRetainedDestination,
) -> @host.ClientRetainedInputCurrent {
  @host.install_client_retained_input_owner_current(
    site_current,
    authority,
    now_unix_ms,
    (producer, request) => {
      match @transfer.request_json(request) {
        Ok(wire) =>
          authorized(
            @remote.dispatch_request_identity(
              @host.client_retained_input_producer_dispatch(producer),
            ),
            wire,
          )
        Err(_) => false
      }
    },
    destination=destination.placement(),
  )
}
