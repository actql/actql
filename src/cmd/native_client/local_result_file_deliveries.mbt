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
// Each delivery uses the same saved Run and Store, but its own independently
// selected File binding and actual exclusive Writer. Completed attempts are
// verified, never reopened; incomplete/Unknown attempts are never resent.
fn local_result_file_deliveries(
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  child : @argparse.Matches,
  actual : LocalCommandResultOriginal,
  selected : LocalOriginalRunSelection,
  delivery : LocalResultDeliverySelection,
) -> String raise ClientStop {
  guard actual.owner.business is Some(business) && !delivery.files.is_empty() else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  // Reject protected metadata destinations before any output can be exposed.
  // This is a current original-namespace check, not a pathname-derived grant.
  let paths = delivery.files.map(value => value.path)
  if delivery.receipt is Some(path) {
    paths.push(path)
  }
  for path in paths {
    let location = local_result_file_location(path)
    actual.binding.require_external_file_output_location(
      path,
      location.parent_path,
      location.directory_name,
    )
    |> local_result_read_value
  }
  let receipts : Array[String] = []
  let reports : Array[Json] = []
  let mut failure : String? = None
  for index in 0..<delivery.files.length() {
    let destination = delivery.files[index]
    let result_name = destination.result_name.unwrap_or(actual.result_name)
    let mut attempt_id = ""
    let mut result_cid : String? = None
    let outcome = try {
      let binding = if index == 0 {
        actual.binding
      } else {
        actual.capture.bind_requested_original_result_read_in_original_read(
          actual.policy,
          actual.original,
          Some(actual.store),
          selected.namespace_id,
          result_name,
          @env.now().to_double(),
          (r, e) => {
            match actual.owner.prepare_host_metadata(r, e) {
              Ok(_) => true
              Err(issue) => {
                actual.owner.retain_primary(issue)
                false
              }
            }
          },
          file_configuration=Some("file-read.json"),
        )
        |> local_result_read_value
      }
      let parameters = binding.disclosure_parameters()
        |> local_result_read_value
      attempt_id = local_result_file_attempt(
        selected.request,
        selected.namespace_id,
        selected.run_definition_cid,
        settings.principal,
        parameters.purpose,
        result_name,
        destination,
      )
      let request : @local_result.NativeResultAccessRequest = {
        namespace_id: selected.namespace_id,
        authority_scope_cid: actual.scope,
        run_definition_cid: selected.run_definition_cid,
        principal_id: settings.principal,
        purpose: parameters.purpose,
        result_name,
        format: destination.format,
        attempt_id,
      }
      let current = if binding.installed_original_result_read_selected() {
        () => {
          binding.authorize_selected_result_lookup(
            selected.request,
            request,
            local_utc_now(),
          )
          is Ok(_)
        }
      } else {
        () => {
          local_delivery_lookup_allowed(
            actual.capture,
            settings,
            actual.scope,
            result_name,
          )
        }
      }
      if !current() {
        stop("LocalReadAuthorizationDenied")
      }
      // Public request metadata is taken from this same committed Artifact,
      // never a current declaration or a placeholder inferred from the path.
      let committed = match
        actual.store.resolve_committed_result(
          selected.namespace_id,
          actual.scope,
          selected.run_definition_cid,
          result_name,
          65536,
          8192,
          64,
        ) {
        Ok(Some(value)) => value
        Ok(None) => stop("LocalResultPublicationUnavailable")
        Err(_) => stop("LocalResultPublicationObservationUnavailable")
      }
      if !current() {
        stop("LocalReadAuthorizationDenied")
      }
      result_cid = Some(committed.read.result_artifact_cid)
      Ok(
        local_admitted_result_stream(
          selected~,
          binding~,
          request~,
          max_output=parameters.max_output_bytes,
          current~,
          store=actual.store,
          retained=business,
          captured_selection=actual.original,
          file_destination=Some(destination),
        ),
      )
    } catch {
      ClientStop(issue) => Err(issue)
    }
    // No next destination can bypass an outstanding same-session/Store return.
    // A failed cleanup keeps all originals and stops before any further open.
    if business.close_result_children_after_return() is Err(cleanup) {
      let pending = "LocalResultCleanupPending: " +
        command_preparation_cleanup_kind(cleanup)
      stop(
        match outcome {
          Ok(_) => pending
          Err(primary) => primary + "; cleanup=" + pending
        },
      )
    }
    let reported = match outcome {
      Ok(wire) => {
        let receipt = @publication.admit_publication_contract(
          "result_delivery_receipt", wire, 65536, 8192, 64,
        ).unwrap_or_else(() => stop("LocalResultReceiptUnavailable"))
        receipts.push(wire)
        Ok(receipt)
      }
      Err(issue) => {
        failure = Some(issue)
        Err(issue)
      }
    }
    reports.push(
      local_result_delivery_report(
        required(child, "run"),
        index,
        destination,
        result_name,
        result_cid,
        attempt_id,
        reported,
      ),
    )
    if failure is Some(_) {
      break
    }
  }
  if delivery.receipt is Some(path) &&
    (delivery.files.length() > 1 || !receipts.is_empty()) {
    // Requested cardinality determines the container even after partial
    // failure. Export never retries or resends any completed payload.
    let exported = try {
      let wire = @run_host.client_result_delivery_receipt_file(
        receipts,
        delivery.files.length(),
      ).unwrap_or_else(() => stop("LocalResultReceiptUnavailable"))
      local_write_result_receipt(path, wire, () => local_generation_cid(crypto))
      Ok(())
    } catch {
      ClientStop(issue) => Err(issue)
    }
    if exported is Err(issue) {
      // Preserve an earlier delivery refusal as the primary command failure.
      // Payloads already delivered stay delivered even when export fails.
      stop(
        match failure {
          None => issue
          Some(primary) => primary + "; receipt-export=" + issue
        },
      )
    }
  }
  command_result_delivery_failed.val = failure is Some(_)
  if delivery.json {
    let saved = local_result_delivery_run_state(
      actual.capture,
      settings,
      actual.original,
    )
    return local_result_delivery_json(saved, reports, failure is Some(_))
  }
  if failure is Some(issue) {
    stop(issue)
  }
  ""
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
