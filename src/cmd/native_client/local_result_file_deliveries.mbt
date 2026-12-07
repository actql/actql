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
  local_result_host_value(
    capture.lookup_submitted_run_state_for_original_in_original_read(
      settings.principal,
      settings.connection,
      original,
      @env.now().to_double(),
    ),
    "saved Run after delivery",
  ).unwrap_or_else(() => stop("LocalOriginalRunStateUnavailable"))
}

///|
fn local_result_delivery_json(
  saved : @local_host.NativeClientSavedRunState,
  reports : Array[Json],
  pending : Bool,
) -> String raise ClientStop {
  let state = @json.parse(saved.wire()) catch {
    _ => stop("LocalOriginalRunStateUnavailable")
  }
  encode_request_json(
    Json::object(
      Map::from_array([
        ("version", Json::string("actql-cli-run-response/0.1")),
        ("run", state),
        (
          "delivery_status",
          Json::string(if pending { "pending" } else { "delivered" }),
        ),
        ("deliveries", Json::array(reports)),
      ]),
    ),
    1048576,
  )
}
