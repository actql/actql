///|
priv struct RemoteCliHost {
  transport : RemoteHttpTransport
  endpoint : String
  headers : Array[@http.NativeHttpHeader]
  connection : Json
  request_max : Int32
  response_max : Int32
}

///|
priv struct RemoteCliCommand {
  route : String
  body : Bytes
  watch : LocalStatusWatchOptions?
  result_format : String
  check_source : String?
}

///|
fn remote_source_input(
  source : NativeProgramSource,
  child : @argparse.Matches,
  root : String,
  maximum : Int32,
) -> Json raise ClientStop {
  let format = source.format
  if !["json", "yaml", "aql-json", "aql-yaml", "aql", "aql-text", "sql"].contains(
      format,
    ) {
    stop("unsupported AQL source format")
  }
  let byte_limit = maximum.to_int64()
  let text = source.read(byte_limit, path => text_file(root, path, byte_limit))
  let source : Map[String, Json] = Map([
    ("text", Json::string(text)),
    ("format", Json::string(format)),
  ])
  if optional(child, "parameter-declarations-file") is Some(name) {
    if !["aql", "aql-text", "sql"].contains(format) {
      stop("external declarations require aql-text or sql")
    }
    let declarations = json_file(root, name, maximum.to_int64())
    guard declarations is Object(_) else {
      stop("parameter declarations must be a JSON object")
    }
    source["parameterDeclarations"] = declarations
  }
  Json::object(source)
}

///|
fn remote_parameters(
  child : @argparse.Matches,
  root : String,
  maximum : Int32,
) -> Json raise ClientStop {
  match optional(child, "parameters-file") {
    Some(name) => json_file(root, name, maximum.to_int64())
    None => Json::null()
  }
}

///|
fn remote_only_command(matches : @argparse.Matches) -> Bool {
  match matches.subcommand {
    Some(("checkpoint" | "inspect", _)) => true
    Some(("explain" | "result", child)) => child.values.contains("ref-file")
    Some(("run", child)) => child.values.contains("result-name")
    _ => false
  }
}

///|
fn native_remote_raw_reply(matches : @argparse.Matches) -> Bool {
  if matches.values.get("mode") == Some(["local"]) {
    return false
  }
  match matches.subcommand {
    Some(("read" | "result", _)) => true
    Some(("run", child)) => child.values.contains("result-name")
    _ => false
  }
}

///|
fn remote_saved_reference(
  child : @argparse.Matches,
  root : String,
) -> Json raise ClientStop {
  let reference = json_file(root, required(child, "ref-file"), 8192L)
  if !wire_run_ref_shape(reference) {
    stop("InvalidRunReference")
  }
  reference
}

///|
fn remote_read_fields(
  fields : Map[String, Json],
  reference : Json,
  name : String,
  attempt : String,
  format : String,
) -> Unit raise ClientStop {
  if !["jsonl", "json", "csv"].contains(format) {
    stop("RemoteResultFormatUnavailable")
  }
  fields["ref"] = reference
  fields["resultName"] = Json::string(name)
  fields["attemptId"] = Json::string(attempt)
  fields["format"] = Json::string(format)
}

///|
fn prepare_remote_cli_command(
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
  root : String,
  connection : Json,
  request_max : Int32,
  response_max : Int32,
) -> RemoteCliCommand? raise ClientStop {
  let fields : Map[String, Json] = Map([("connection", connection)])
  let mut watch = None
  let mut result_format = "jsonl"
  let mut check_source = None
  let route = match operation {
    "check" | "explain" | "run" => {
      if operation == "explain" &&
        (
          optional(child, "explanation-language") is Some(_) ||
          child.flags.get("verbose").unwrap_or(false)
        ) {
        stop("RemoteExplanationPresentationUnavailable")
      }
      if operation == "explain" && optional(child, "ref-file") is Some(_) {
        fields["ref"] = remote_saved_reference(child, root)
        "run-explanation"
      } else {
        normalize_native_program_arguments(matches)
        if operation == "run" {
          local_result_stdout_only_remote(child)
          return None // The existing lookup-first submission uses request_body.
        }
        fields["kind"] = Json::string(
          if operation == "check" {
            "text"
          } else {
            "aql"
          },
        )
        let input = remote_source_input(
          native_program_source(operation, child),
          child,
          root,
          request_max,
        )
        fields["input"] = input
        fields["parameters"] = remote_parameters(child, root, request_max)
        if operation == "check" {
          if input is Object(source) {
            check_source = json_text(source, "text")
          }
          fields["scope"] = Json::string("bound_input")
          "check"
        } else {
          "static-explanation"
        }
      }
    }
    "inspect" => {
      fields["ref"] = remote_saved_reference(child, root)
      "inspect-run"
    }
    "checkpoint" =>
      match child.subcommand {
        Some(("list", command)) => {
          fields["after"] = Json::string(
            optional(command, "after").unwrap_or(""),
          )
          fields["limit"] = Json::number(
            positive_int(optional(command, "limit").unwrap_or("50"), "limit").to_double(),
          )
          "checkpoints"
        }
        Some(("review", command)) => {
          fields["checkpointCid"] = Json::string(
            required(command, "checkpoint-cid"),
          )
          fields["maxBytes"] = Json::number(
            positive_int(
              optional(command, "max-bytes").unwrap_or("65536"),
              "max-bytes",
            ).to_double(),
          )
          "checkpoint-review"
        }
        _ => stop("CheckpointOperationRequired")
      }
    "status" => {
      watch = local_status_watch_options(child, remote=true)
      if watch is None {
        return None
      }
      fields["ref"] = remote_saved_reference(child, root)
      "status"
    }
    "result" => {
      local_result_stdout_only_remote(child)
      if child.flags.get("json").unwrap_or(false) {
        stop("RemoteResultJsonEnvelopeUnavailable")
      }
      result_format = optional(child, "format").unwrap_or("jsonl")
      remote_read_fields(
        fields,
        remote_saved_reference(child, root),
        required(child, "result"),
        required(child, "attempt-id"),
        result_format,
      )
      "read"
    }
    _ => return None
  }
  if ["static-explanation", "run-explanation", "inspect-run"].contains(route) {
    fields["maxWireBytes"] = Json::number(
      Int32::min(response_max, 65536).to_double(),
    )
    fields["maxNodes"] = Json::number(10000.0)
    fields["maxDepth"] = Json::number(64.0)
  }
  Some({
    route,
    body: @utf8.encode(encode_request_json(Json::object(fields), request_max)),
    watch,
    result_format,
    check_source,
  })
}

///|
fn local_result_stdout_only_remote(
  child : @argparse.Matches,
) -> Unit raise ClientStop {
  for name in ["output", "deliver", "receipt"] {
    if child.values.contains(name) {
      stop("RemoteResultFileDeliveryUnavailable")
    }
  }
}

///|
fn remote_reply_code(body : Bytes) -> String? {
  guard body.length() <= 4096 &&
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 4096,
      max_nodes: 32,
      max_depth: 6,
    })
    is Ok(_) else {
    return None
  }
  let value = @json.parse(@utf8.decode(body)) catch { _ => return None }
  guard value is Object(fields) &&
    json_text(fields, "code") is Some(code) &&
    !code.is_empty() &&
    code.length() <= 128 else {
    return None
  }
  for ch in code {
    if !((ch >= 'A' && ch <= 'Z') ||
      (ch >= 'a' && ch <= 'z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '_') {
      return None
    }
  }
  Some(code)
}

///|
async fn RemoteCliHost::execute_command(
  self : Self,
  command : RemoteCliCommand,
  child : @argparse.Matches,
) -> String raise ClientStop {
  if command.watch is Some(options) {
    return self.watch_status(child, command.body, options)
  }
  let wire = self.exchange(
    command.route,
    command.body,
    child,
    result_format=command.result_format,
    public_errors=true,
  )
  if command.check_source is Some(source) {
    command_check_invalid_exit.val = local_check_invalid_exit(wire)
    return local_check_reply(
      wire,
      child.flags.get("json").unwrap_or(false),
      source,
    )
  }
  if command.route == "checkpoint-review" {
    verify_remote_checkpoint_review(command.body, wire, self.response_max)
  }
  wire
}

///|
async fn RemoteCliHost::watch_status(
  self : Self,
  child : @argparse.Matches,
  body : Bytes,
  options : LocalStatusWatchOptions,
) -> String raise ClientStop {
  local_watch_saved_run_status(
    child,
    options,
    () => {
      let wire = self.exchange("status", body, child, public_errors=true)
      {
        wire,
        original_checkpoint: false,
        cancellation_requested: false,
        journal_only: false,
      }
    },
    () => true, // Each HTTPS read obtains and checks its own current authority.
    wire => wire,
  )
}

///|
fn RemoteCliHost::finish_run(
  self : Self,
  child : @argparse.Matches,
  reply : String,
  named : Bool,
) -> String raise ClientStop {
  let envelope = @json.parse(reply) catch { _ => stop("InvalidHostAdmission") }
  if envelope is Object(fields) &&
    json_text(fields, "kind") is Some("refused" | "conflict") {
    ignore(observe_run_command_outcome(RejectedSubmission))
    return reply
  }
  let admission = if named {
    match envelope {
      Object(attempt) =>
        match attempt.get("outcome") {
          Some(Object(outcome)) => {
            if json_text(attempt, "kind") == Some("observed") &&
              json_text(outcome, "kind")
              is Some("not_accepted" | "preparation_failed") {
              ignore(observe_run_command_outcome(RejectedSubmission))
              return reply
            }
            outcome.get("admission").unwrap_or(Json::null())
          }
          _ => Json::null()
        }
      _ => Json::null()
    }
  } else {
    envelope
  }
  guard wire_admission(admission, self.connection) &&
    admission is Object(fields) &&
    fields.get("ref") is Some(reference) else {
    return reply // Preserve the original typed held, refused or conflicting outcome.
  }
  let status_fields : Map[String, Json] = Map([
    ("connection", self.connection),
    ("ref", reference),
  ])
  let wait_request : Json = {
    "connection": self.connection,
    "ref": reference,
    "until": Json::null(),
    "since": Json::null(),
  }
  let status = self.exchange(
    "wait",
    @utf8.encode(encode_request_json(wait_request, self.request_max)),
    child,
    public_errors=true,
  )
  guard @publication.decode_run_wait_state(status, self.response_max, 10000, 64)
    is Ok(observed) &&
    observed.wait_ready(None, Stable) is Ok(true) else {
    stop("InvalidRunWaitState")
  }
  let failed = observe_run_command_outcome(ObservedRun(observed.status))
  if !failed && optional(child, "result-name") is Some(name) {
    guard observed.status is Succeeded else {
      stop("RemoteRunResultUnavailable")
    }
    let attempt = required(child, "read-attempt-id")
    remote_read_fields(status_fields, reference, name, attempt, "jsonl")
    return self.exchange(
      "read",
      @utf8.encode(
        encode_request_json(Json::object(status_fields), self.request_max),
      ),
      child,
      read_attempt=Some(attempt),
      public_errors=true,
    )
  }
  if failed && !child.flags.get("json").unwrap_or(false) {
    return local_human_run_reply(status)
  }
  // The Run reference is the admitted Host original and remains usable by
  // independent client processes even when this Run is awaiting a decision.
  let state = @json.parse(status) catch { _ => stop("InvalidRunWaitState") }
  encode_request_json({ "ref": reference, "state": state }, self.response_max)
}

///|
fn verify_remote_checkpoint_review(
  request : Bytes,
  wire : String,
  response_max : Int32,
) -> Unit raise ClientStop {
  let sent = @json.parse(@utf8.decode(request)) catch {
    _ => stop("InvalidHostCheckpointReview")
  }
  guard sent is Object(expected) &&
    json_text(expected, "checkpointCid") is Some(checkpoint_cid) &&
    expected.get("maxBytes") is Some(Number(maximum, ..)) else {
    stop("InvalidHostCheckpointReview")
  }
  match
    @checkpoint_document.read_review_reply_wire(
      wire,
      checkpoint_cid,
      maximum.to_int(),
      response_max,
    ) {
    Ok(_) => ()
    Err(InvalidHostCheckpointReview) => stop("InvalidHostCheckpointReview")
    Err(ReviewIntegrityFailed) => stop("ReviewIntegrityFailed")
  }
}
