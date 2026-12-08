///|
// A public spelling for the same original ID selection, not a RunRef issuer
// or an authorization. Normalize before project/file access as well as when
// the existing dispatcher is called directly. Repeating it is a no-op.
fn normalize_native_status_arguments(
  matches : @argparse.Matches,
) -> Unit raise ClientStop {
  guard matches.subcommand is Some(("status", child)) else { return }
  ignore(local_status_watch_options(child))
  guard optional(child, "run") is Some(id) else { return }
  for name in ["run-id", "ref-file", "submission-ref-file"] {
    if optional(child, name) is Some(_) {
      stop("ConflictingLocalStatusSelection")
    }
  }
  child.values["run-id"] = [id]
  ignore(child.values.remove("run"))
}

///|
fn local_status_uses_reference_files(
  child : @argparse.Matches,
) -> Bool raise ClientStop {
  optional(child, "run") is None &&
  optional(child, "run-id") is None &&
  optional(child, "ref-file") is Some(_) &&
  optional(child, "submission-ref-file") is Some(_)
}

///|
fn local_command_status_selected(
  matches : @argparse.Matches,
) -> Bool raise ClientStop {
  guard matches.subcommand is Some(("status", child)) else { return false }
  local_status_uses_reference_files(child) ||
  (
    (optional(child, "run") is Some(_) || optional(child, "run-id") is Some(_)) &&
    optional(child, "ref-file") is None &&
    optional(child, "submission-ref-file") is None
  )
}

///|
// Extend the CLI projection after the saved portable State has been admitted.
// Keep its original wire when no accepted cancellation is present.
fn local_status_cancellation_json(
  wire : String,
  cancellation_requested : Bool,
) -> String raise ClientStop {
  if !cancellation_requested {
    return wire
  }
  let state = @json.parse(wire) catch {
    _ => stop("LocalOriginalRunStateUnavailable")
  }
  guard state is Object(fields) else {
    stop("LocalOriginalRunStateUnavailable")
  }
  fields["cancellation_requested"] = Json::boolean(true)
  encode_request_json(Json::object(fields), 65536)
}

///|
fn local_render_saved_run_status(
  reference : Json,
  submission : @local_host.NativeClientSubmissionReference,
  wire : String,
  cancellation_requested : Bool,
  control_revision : Int64,
  child : @argparse.Matches,
  current : () -> Bool,
  human_display : (String) -> String raise ClientStop,
) -> String raise ClientStop {
  // The public ID spelling returns the portable saved State directly. Do not
  // nest it in private metadata or spend another wire budget on a wrapper.
  if child.sources.get("run") is Some(@argparse.Argv) {
    if !current() {
      stop("LocalRunStateReadAuthorizationDenied")
    }
    return if child.flags.get("json").unwrap_or(false) {
      local_status_cancellation_json(wire, cancellation_requested)
    } else {
      let text = human_display(wire)
      if cancellation_requested {
        text + "\nCancellation accepted."
      } else {
        text
      }
    }
  }
  let original = @json.parse(wire) catch {
    _ => stop("LocalOriginalRunStateUnavailable")
  }
  let submission = @json.parse(
    @local_host.native_client_submission_reference_wire(submission),
  ) catch {
    _ => stop("InvalidSubmissionRef")
  }
  // This is CLI output, not a controlled-RunState issued from a SQL metadata
  // revision. Preserve the exact original state and actual Run control value.
  let fields = Map([
    ("kind", Json::string("local_saved_run_state")),
    ("mode", Json::string("local")),
    ("ref", reference),
    ("submissionRef", submission),
    ("state", original),
    ("controlRevision", Json::string(control_revision.to_string())),
  ])
  if cancellation_requested {
    fields["cancellation_requested"] = Json::boolean(true)
  }
  let reply = encode_request_json(Json::object(fields), 65536)
  if !current() {
    stop("LocalRunStateReadAuthorizationDenied")
  }
  if child.flags.get("json").unwrap_or(false) {
    reply
  } else {
    "Local saved Run state (Result availability is an independent observation):\n" +
    reply
  }
}

///|
fn local_saved_state_issue(
  issue : @local_host.NativeClientSavedRunStateIssue,
) -> String {
  match issue {
    Unavailable => "LocalOriginalRunStateUnavailable"
    Journal(@local_host.AuthorizationDenied) =>
      "LocalRunStateReadAuthorizationDenied"
    Journal(original) if original.requires_transaction_reconciliation() =>
      "LocalRunStateLookupUnknown"
    Journal(@local_host.ForeignRun | @local_host.ChangedIntent) =>
      "LocalOriginalRunReferenceMismatch"
    ModelProofRequired | Journal(_) => "LocalOriginalRunStateCustodyUnavailable"
  }
}
