///|
fn[T] local_result_read_value(
  value : Result[T, @local_host.NativeLocalReadBindingIssue],
) -> T raise ClientStop {
  match value {
    Ok(value) => value
    Err(issue) => stop(local_read_issue(issue))
  }
}

///|
// Private stable correlation, not a new identity domain or authority. The
// existing attempt Owner compares the actual saved request and durable facts.
fn local_result_file_attempt(
  request : @run_host.ClientRequestIdentity,
  namespace_id : String,
  run_definition_cid : String,
  principal : String,
  purpose : String,
  result_name : String,
  destination : LocalResultFileSelection,
) -> String raise ClientStop {
  let original_request = @run_host.client_request_identity_record_wire(request).unwrap_or_else(() => {
      stop("LocalOriginalRunReferenceMismatch")
    },
  )
  let body = encode_request_json(
    Json::array([
      Json::string(original_request),
      Json::string(namespace_id),
      Json::string(run_definition_cid),
      Json::string(principal),
      Json::string(purpose),
      Json::string(result_name),
      Json::string(destination.format),
      Json::string(destination.path),
    ]),
    8192,
  )
  "file-" + @sha.hex(@utf8.encode(body))
}

///|
fn local_result_delivery_report(
  run_id : String,
  index : Int32,
  destination : LocalResultFileSelection,
  result_name : String,
  result_cid : String?,
  attempt_id : String,
  outcome : Result[@publication.PublicationContract, String],
) -> Json raise ClientStop {
  let fields : Map[String, Json] = Map::from_array([
    (
      "delivery_id",
      Json::string(
        if attempt_id.is_empty() {
          "requested-" + index.to_string()
        } else {
          attempt_id
        },
      ),
    ),
    ("run_id", Json::string(run_id)),
    ("attempt", Json::number(if attempt_id.is_empty() { 0 } else { 1 })),
  ])
  let artifact = match outcome {
    Ok(receipt) => {
      let projected = local_delivery_contract_json(receipt)
      guard projected is Object(receipt_fields) &&
        json_text(receipt_fields, "result_artifact_cid") is Some(artifact) &&
        (result_cid is None || result_cid == Some(artifact)) else {
        stop("LocalResultReceiptUnavailable")
      }
      fields["status"] = Json::string("delivered")
      fields["receipt"] = projected
      artifact
    }
    Err(issue) => {
      // A refusal can still leave exposure or a durable attempt.
      fields["status"] = Json::string("pending")
      fields["error"] = Json::object(
        Map::from_array([
          ("code", Json::string("LocalResultDeliveryUnconfirmed")),
          ("message", Json::string(issue)),
        ]),
      )
      result_cid.unwrap_or("")
    }
  }
  fields["request"] = Json::object(
    Map::from_array([
      ("result", Json::string(result_name)),
      ("result_cid", Json::string(artifact)),
      ("format", Json::string(destination.format)),
      ("path", Json::string(destination.path)),
    ]),
  )
  Json::object(fields)
}

///|
fn local_result_delivery_run_state(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  original : @local_host.NativeClientOriginalRunSelection,
) -> @local_host.NativeClientSavedRunState raise ClientStop {
  let authority = capture
    .admit_run_read_in_original_read(settings.principal, settings.connection)
    .unwrap_or_else(() => stop("LocalOriginalRunStateUnavailable"))
  local_result_host_value(
    capture.observe_saved_run_in_original_read(authority, original),
    "saved Run after delivery",
  ).unwrap_or_else(() => stop("LocalOriginalRunStateUnavailable"))
}

///|
priv struct LocalResultDeliveryReply {
  run_id : String
  state : Json
  reports : Array[Json]
  pending : Bool
}

///|
fn LocalResultDeliveryReply::value(self : Self, state : Json) -> Json {
  Json::object(
    Map::from_array([
      ("version", Json::string("actql-cli-run-response/0.1")),
      ("run", state),
      (
        "delivery_status",
        Json::string(if self.pending { "pending" } else { "delivered" }),
      ),
      ("deliveries", Json::array(self.reports)),
    ]),
  )
}

///|
fn LocalResultDeliveryReply::render(
  self : Self,
  stopped~ : LocalStoppedRunReply? = None,
) -> String raise ClientStop {
  let state = match stopped {
    None => self.state
    Some(run) => {
      guard run.delivery_run_id == Some(self.run_id) else {
        stop("LocalOriginalRunStateUnavailable")
      }
      local_result_delivery_state_json(run.wire)
    }
  }
  encode_request_json(self.value(state), 1048576)
}

///|
fn local_result_delivery_state_json(wire : String) -> Json raise ClientStop {
  @json.parse(wire) catch {
    _ => stop("LocalOriginalRunStateUnavailable")
  }
}

///|
// Copy the bounded presentation DATA after the original delivery Read returns.
// Its Strings may still refer to that Read or its selected File request.
fn copy_result_delivery_json(value : Json) -> Json {
  match value {
    String(text) => Json::string(command_control_copy_text(text))
    Number(value, repr~) =>
      Json::number(value, repr?=repr.map(command_control_copy_text))
    Array(items) => Json::array(items.map(copy_result_delivery_json))
    Object(entries) =>
      Json::object(
        Map::from_iter(
          entries
          .iter()
          .map(pair => {
            (
              command_control_copy_text(pair.0),
              copy_result_delivery_json(pair.1),
            )
          }),
        ),
      )
    Null | True | False => value
  }
}

///|
fn LocalResultDeliveryReply::copy_to_command_control(
  self : Self,
) -> Self raise ClientStop {
  // Keep the original report bounds and failure timing before retaining the
  // DATA. The public envelope is rendered once after command cleanup.
  try {
    let writer = @encode.measuring_writer(1048576, 8192, 32)
    @encode.emit_json(self.value(self.state), writer)
    ignore(@encode.finish_measurement_usage(writer))
  } catch {
    _ => stop("request exceeds configured bounds")
  }
  {
    run_id: command_control_copy_text(self.run_id),
    state: copy_result_delivery_json(self.state),
    reports: self.reports.map(copy_result_delivery_json),
    pending: self.pending,
  }
}
