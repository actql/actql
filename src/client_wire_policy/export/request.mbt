///|
/// The contract compiler already owns operation keys, optional-field schemas
/// and the nested DTO shapes. All reads below borrow the supplied input.
pub(all) struct RequestShapes {
  keys : (String, WireValue) -> FixedArray[String]?
  optional : (String, WireValue) -> Bool
  connection : (WireValue) -> Bool
  run : (WireValue) -> Bool
  submission : (WireValue) -> Bool
  restart : (WireValue, WireValue) -> Bool
  submissionName : (WireValue) -> Bool
  attempt : (WireValue) -> Bool
  sample : (WireValue) -> Bool
  control : (WireValue) -> Bool
  command : (WireValue) -> Bool
  resolve : (WireValue) -> Bool
  cursor : (WireValue) -> Bool
  cancellation : (WireValue) -> Bool
}

///|
extern "js" fn request_object(value : WireValue) -> Bool = "value => value !== null && typeof value === 'object' && !Array.isArray(value)"

///|
extern "js" fn request_well_formed(value : String) -> Bool = "value => value.isWellFormed()"

///|
extern "js" fn cancellation_fields(
  run : WireValue,
  id : WireValue,
  revision : WireValue,
) -> WireValue = "(run, cancelId, expectedRevision) => ({...run, cancelId, expectedRevision})"

///|
#export_name("clientRequestLimits")
pub fn client_request_limits() -> @policy.RequestLimits {
  @policy.request_limits()
}

///|
#export_name("clientWorkspaceAssertion")
pub fn client_workspace_assertion(
  asserted : WireValue,
  installed : WireValue,
) -> Bool {
  @policy.workspace_matches(
    if wire_undefined(asserted) {
      None
    } else {
      Some(wire_string(asserted))
    },
    wire_string(installed),
  )
}

///|
#export_name("validClientSubmissionLabel")
pub fn valid_client_submission_label(text : String, bytes : Int32) -> Bool {
  @policy.valid_submission_label(text, bytes)
}

///|
fn request_program(
  body : WireValue,
  check~ : Bool = false,
) -> @policy.ProgramInput {
  let input = wire_field(body, "input")
  guard request_object(input) else { return Invalid }
  let kind = wire_string(wire_field(body, "kind"))
  if kind == "program" {
    return Document
  }
  guard kind == (if check { "text" } else { "aql" }) &&
    (
      owner_wire_fields(input, ["text", "format"]) ||
      owner_wire_fields(input, ["text", "format", "parameterDeclarations"])
    ) else {
    return Invalid
  }
  let declarations = wire_field(input, "parameterDeclarations")
  guard wire_undefined(declarations) || request_object(declarations) else {
    return Invalid
  }
  let text = wire_string(wire_field(input, "text"))
  Source(
    text,
    wire_string(wire_field(input, "format")),
    !wire_undefined(declarations),
    !check || request_well_formed(text),
  )
}

///|
fn request_extent(body : WireValue) -> @policy.RequestExtent {
  {
    bytes: wire_number(wire_field(body, "maxWireBytes")),
    nodes: wire_number(wire_field(body, "maxNodes")),
    depth: wire_number(wire_field(body, "maxDepth")),
  }
}

///|
fn request_parameters(body : WireValue) -> Bool {
  let parameters = wire_field(body, "parameters")
  wire_null(parameters) || request_object(parameters)
}

///|
fn RequestShapes::read_control(
  self : Self,
  operation : String,
  body : WireValue,
) -> @policy.RunRead? {
  match operation {
    "run-sample" => {
      let selector = wire_field(body, "selector")
      guard (self.sample)(selector) else { return None }
      Some(
        Sample(
          wire_has(body, "nextRevision"),
          wire_string(wire_field(selector, "role")),
          wire_string(wire_field(wire_field(selector, "step"), "by")),
          !wire_undefined(wire_field(selector, "input_port_id")),
        ),
      )
    }
    "lookup-control-operation" => {
      let reference = wire_field(body, "operationRef")
      guard (self.control)(reference) else { return None }
      Some(
        LookupControl(
          run_reference_facts(wire_field(reference, "run_ref")),
          wire_string(wire_field(reference, "operation_id")),
        ),
      )
    }
    "resume-run" => {
      let command = wire_field(body, "command")
      guard (self.command)(command) else { return None }
      let interval = wire_field(command, "interval")
      guard request_object(interval) else { return None }
      Some(
        Resume(
          run_reference_facts(wire_field(command, "run_ref")),
          wire_string(wire_field(command, "operation_id")),
          wire_string(wire_field(command, "operation")),
          wire_null(wire_field(interval, "guards")),
          wire_string(wire_field(interval, "until")),
        ),
      )
    }
    "inspect-run"
    | "run-plan"
    | "run-explanation"
    | "run-explanation-context" => Some(View)
    _ => None
  }
}

///|
#export_name("admitClientRequest")
pub fn admit_client_request(
  limits : @policy.RequestLimits,
  shapes : RequestShapes,
  operation : String,
  body : WireValue,
) -> Bool {
  guard request_object(body) && (shapes.keys)(operation, body) is Some(keys) else {
    return false
  }
  let get = key => wire_field(body, key)
  let text = key => wire_string(get(key))
  let number = key => wire_number(get(key))
  let template = operation == "check" && text("scope") == "template_only"
  let expected = if template {
    FixedArray::from_iter(keys.iter().filter(key => key != "parameters"))
  } else {
    keys
  }
  guard owner_wire_fields(body, expected) &&
    (shapes.connection)(get("connection")) &&
    (shapes.optional)(operation, body) else {
    return false
  }
  match operation {
    "connect" => true
    "check" =>
      limits.accepts(
        Check(
          text("scope"),
          request_program(body, check=true),
          !template && request_parameters(body),
        ),
      )
    "submit" => limits.accepts(Submit(text("requestId"), request_program(body)))
    "plan" | "static-explanation" =>
      limits.accepts(
        Plan(
          request_program(body),
          request_parameters(body),
          request_extent(body),
        ),
      )
    "submit-intent" | "submit-named-intent" | "restart-intent" => {
      let submission = get("submissionRef")
      let attempt = get("attemptRef")
      guard (shapes.submission)(submission) &&
        (shapes.attempt)(attempt) &&
        (
          operation != "restart-intent" ||
          (shapes.restart)(get("unresolvedHistory"), submission)
        ) &&
        (
          operation != "submit-named-intent" ||
          (shapes.submissionName)(get("requestName"))
        ) else {
        return false
      }
      limits.accepts(
        Intent(
          wire_string(wire_field(submission, "nonce")),
          text("intentCid"),
          wire_string(wire_field(attempt, "operation")),
          request_program(body),
          request_parameters(body),
        ),
      )
    }
    "lookup-submission" => (shapes.submission)(get("submissionRef"))
    "lookup-request" | "cancel-request" =>
      limits.accepts(RequestId(text("requestId")))
    "resources" => {
      let query = get("query")
      wire_is_text(query) &&
      limits.accepts(
        Resources(
          text("resourceConnection"),
          wire_string(query),
          number("limit"),
        ),
      )
    }
    "resource-inspect" =>
      limits.accepts(
        Inspect(
          text("resourceConnection"),
          text("resource"),
          number("maxBytes"),
        ),
      )
    "resource-peek" => {
      let fields = get("fields")
      guard wire_is_array(fields) else { return false }
      let items = wire_array(fields)
      limits.accepts(
        Peek(
          text("resourceConnection"),
          text("resource"),
          number("maxRows"),
          number("maxBytes"),
          items.length(),
          i => wire_string(items[i]),
        ),
      )
    }
    "checkpoints" => {
      let cursor = get("after")
      wire_is_text(cursor) &&
      limits.accepts(Checkpoints(wire_string(cursor), number("limit")))
    }
    "checkpoint-review" =>
      limits.accepts(Review(text("checkpointCid"), number("maxBytes")))
    "resolve" => {
      let list = get("items")
      guard wire_is_array(list) else { return false }
      let items = wire_array(list)
      limits.accepts(
        Resolve(items.length(), i => {
          let item = items[i]
          if (shapes.resolve)(item) {
            wire_string(wire_field(item, "checkpointCid"))
          } else {
            ""
          }
        }),
      )
    }
    _ => {
      let run = get("ref")
      guard (shapes.run)(run) else { return false }
      match operation {
        "attach" | "status" | "reconcile" => true
        "owner-observations" => valid_owner_wire_request(body, shapes.cursor)
        "wait" => valid_wait_wire_fields(get("until"), get("since"))
        "cancel" | "lookup-cancellation" => {
          if operation == "cancel" {
            let attempt = get("attemptRef")
            guard (shapes.attempt)(attempt) &&
              limits.accepts(
                Cancel(wire_string(wire_field(attempt, "operation"))),
              ) else {
              return false
            }
          }
          (shapes.cancellation)(
            cancellation_fields(run, get("cancelId"), get("expectedRevision")),
          )
        }
        "delivery-attempt" =>
          limits.accepts(Delivery(text("resultName"), text("attemptId")))
        "read" | "result-describe" =>
          limits.accepts(
            Read(
              text("resultName"),
              text("attemptId"),
              text("format"),
              if operation == "read" {
                None
              } else {
                Some(request_extent(body))
              },
            ),
          )
        _ => {
          guard shapes.read_control(operation, body) is Some(read) else {
            return false
          }
          limits.accepts(
            Interactive(run_reference_facts(run), read, request_extent(body)),
          )
        }
      }
    }
  }
}
