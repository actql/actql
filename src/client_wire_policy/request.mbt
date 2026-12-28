///|
/// These are public envelope limits. A Host's own preparation and transport
/// budgets still apply after admission.
pub(all) struct CheckpointLimits {
  maxPageItems : Int32
  maxCursorLength : Int32
  maxReviewBytes : Int32
  maxResolveItems : Int32
}

///|
pub(all) struct ResourceLimits {
  maxQueryLength : Int32
  maxListItems : Int32
  maxInspectBytes : Int32
  maxPeekFields : Int32
  maxPeekRows : Int32
  maxPeekBytes : Int32
}

///|
pub(all) struct DescriptionLimits {
  maxWireBytes : Int32
  maxNodes : Int32
  maxDepth : Int32
}

///|
pub(all) struct RequestLimits {
  formats : FixedArray[String]
  checkpoints : CheckpointLimits
  resources : ResourceLimits
  description : DescriptionLimits
  checkpointCandidate : DescriptionLimits
}

///|
pub fn request_limits() -> RequestLimits {
  {
    formats: ["json", "yaml", "aql-json", "aql-yaml", "aql", "aql-text", "sql"],
    checkpoints: {
      maxPageItems: 100,
      maxCursorLength: 512,
      maxReviewBytes: 1048576,
      maxResolveItems: 16,
    },
    resources: {
      maxQueryLength: 255,
      maxListItems: 1000,
      maxInspectBytes: 1048576,
      maxPeekFields: 100,
      maxPeekRows: 200,
      maxPeekBytes: 4194304,
    },
    description: { maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64, },
    // A value node consumes at least one byte of the answer candidate wire.
    checkpointCandidate: { maxWireBytes: 16384, maxNodes: 16384, maxDepth: 64, },
  }
}

///|
pub fn request_text(value : String, maximum~ : Int32 = 256) -> Bool {
  if value.is_empty() || value.length() > maximum {
    return false
  }
  for i in 0..<value.length() {
    let unit = value[i].to_int()
    if unit < 32 || unit == 127 {
      return false
    }
  }
  true
}

///|
/// Absence does not assert a target. A supplied target is never an authority.
pub fn workspace_matches(asserted : String?, installed : String) -> Bool {
  asserted is None || (request_text(installed) && asserted == Some(installed))
}

///|
pub fn valid_submission_label(text : String, bytes : Int32) -> Bool {
  if bytes > 256 {
    return false
  }
  for i in 0..<text.length() {
    let unit = text[i].to_int()
    if unit >= 128 && unit <= 159 {
      return false
    }
  }
  true
}

///|
pub(all) enum ProgramInput {
  Document
  Source(String, String, Bool, Bool)
  Invalid
}

///|
pub(all) struct RequestExtent {
  bytes : Double
  nodes : Double
  depth : Double
}

///|
pub(all) enum DescriptionRequestKind {
  ResultDescription
  StaticPlan
  InteractiveRun
}

///|
pub(all) enum RunRead {
  View
  Sample(Bool, String, String, Bool)
  LookupControl(RunReferenceFacts, String)
  Resume(RunReferenceFacts, String, String, Bool, String)
}

///|
/// Each case carries only the facts relevant to the operation. Shapes,
/// including nested references, have already been checked by the wire codec.
pub(all) enum ClientRequest {
  Submit(String, ProgramInput)
  Intent(String, String, String, ProgramInput, Bool)
  Check(String, ProgramInput, Bool)
  Plan(ProgramInput, Bool, RequestExtent)
  Interactive(RunReferenceFacts, RunRead, RequestExtent)
  RequestId(String)
  Resources(String, String, Double)
  Inspect(String, String, Double)
  Peek(String, String, Double, Double, Int32, (Int32) -> String)
  Checkpoints(String, Double)
  Review(String, Double)
  Resolve(Int32, (Int32) -> String)
  Cancel(String)
  Delivery(String, String)
  Read(String, String, String, RequestExtent?)
}

///|
fn bounded(value : Double, maximum : Int32, minimum~ : Int32 = 1) -> Bool {
  value >= minimum.to_double() &&
  value <= maximum.to_double() &&
  value.floor() == value
}

///|
pub fn RequestLimits::accepts_description(
  self : Self,
  extent : RequestExtent,
  kind : DescriptionRequestKind,
) -> Bool {
  let limits = self.description
  let minimum = if kind is InteractiveRun { 1024 } else { 1 }
  let maximum = if kind is ResultDescription {
    limits.maxWireBytes
  } else {
    65536
  }
  bounded(extent.bytes, maximum, minimum~) &&
  bounded(extent.nodes, limits.maxNodes) &&
  bounded(extent.depth, limits.maxDepth)
}

///|
fn RequestLimits::program(
  self : Self,
  input : ProgramInput,
  check~ : Bool = false,
) -> Bool {
  match input {
    Document => true
    Invalid => false
    Source(text, format, declarations, well_formed) =>
      !text.is_empty() &&
      !text.contains("\u0000") &&
      (!check || well_formed) &&
      (if check || declarations {
        format is ("aql" | "aql-text" | "sql")
      } else {
        self.formats.contains(format)
      })
  }
}

///|
/// Bound the original list before asking the codec for even its first item.
fn distinct_request_names(
  count : Int32,
  maximum : Int32,
  read : (Int32) -> String,
) -> Bool {
  if count < 1 || count > maximum {
    return false
  }
  let seen = @sorted_set.SortedSet([])
  for i in 0..<count {
    let name = read(i)
    if !request_text(name) || seen.contains(name) {
      return false
    }
    seen.insert(name)
  }
  true
}

///|
pub fn RequestLimits::accepts(self : Self, request : ClientRequest) -> Bool {
  match request {
    Submit(id, input) => request_text(id) && self.program(input)
    Intent(nonce, cid, attempt, input, parameters) =>
      attempt == "submit" &&
      request_text(nonce) &&
      wire_cid(cid) &&
      parameters &&
      self.program(input)
    Check(scope, input, parameters) =>
      (scope == "template_only" || (scope == "bound_input" && parameters)) &&
      self.program(input, check=true)
    Plan(input, parameters, extent) =>
      parameters &&
      self.accepts_description(extent, StaticPlan) &&
      self.program(input)
    Interactive(target, read, extent) =>
      self.accepts_description(extent, InteractiveRun) &&
      (match read {
        View => true
        Sample(next, role, by, port) =>
          !next || (role == "input" && by == "id" && port)
        LookupControl(original, id) => target == original && request_text(id)
        Resume(original, id, operation, unguarded, until) =>
          target == original &&
          request_text(id) &&
          operation == "resume" &&
          unguarded &&
          (until == "step" || until == "terminal")
      })
    RequestId(id) => request_text(id)
    Resources(connection, query, limit) =>
      request_text(connection) &&
      (
        query.is_empty() ||
        request_text(query, maximum=self.resources.maxQueryLength)
      ) &&
      bounded(limit, self.resources.maxListItems)
    Inspect(connection, resource, bytes) =>
      request_text(connection) &&
      request_text(resource) &&
      bounded(bytes, self.resources.maxInspectBytes)
    Peek(connection, resource, rows, bytes, count, field) =>
      request_text(connection) &&
      request_text(resource) &&
      bounded(rows, self.resources.maxPeekRows) &&
      bounded(bytes, self.resources.maxPeekBytes) &&
      distinct_request_names(count, self.resources.maxPeekFields, field)
    Checkpoints(after, limit) =>
      bounded(limit, self.checkpoints.maxPageItems) &&
      (
        after.is_empty() ||
        request_text(after, maximum=self.checkpoints.maxCursorLength)
      )
    Review(cid, bytes) =>
      wire_cid(cid) && bounded(bytes, self.checkpoints.maxReviewBytes)
    Resolve(count, checkpoint) =>
      distinct_request_names(
        count,
        self.checkpoints.maxResolveItems,
        checkpoint,
      )
    Cancel(attempt) => attempt == "cancel"
    Delivery(name, id) => request_text(name) && request_text(id)
    Read(name, id, format, extent) =>
      request_text(name) &&
      request_text(id) &&
      format is ("json" | "jsonl" | "csv") &&
      (
        extent is None ||
        (
          extent is Some(value) &&
          self.accepts_description(value, ResultDescription)
        )
      )
  }
}
