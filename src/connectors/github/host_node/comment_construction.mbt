///|
// Bound the EXISTING two native stringify calls, not the later HTTP quota.
// The fixed GraphQL documents contain no JSON escape characters. Empty value
// slots below include their quotes; only original subject/body content varies.
// A control character contributes six units to the inner body and seven to
// its outer String export. A non-BMP body scalar contributes two, not twelve:
// the original body limit counts scalars, whereas the subject limit counts
// UTF16 units. Seven remains a bound for either original domain.
fn github_comment_request_wire_bounds(subject_check : Bool) -> (Int64, Int64) {
  let (fixed, query, characters) = if subject_check {
    (
      "{\"query\":\"\",\"variables\":{\"id\":\"\"}}", @catalog.comment_subject_query,
      0L,
    )
  } else {
    (
      "{\"query\":\"\",\"variables\":{\"subjectId\":\"\",\"body\":\"\"}}",
      @catalog.add_comment_mutation,
      @catalog.max_comment_characters.to_int64(),
    )
  }
  let mut quotes = 0L
  for index in 0..<fixed.length() {
    if fixed[index] == '"' {
      quotes += 1L
    }
  }
  let fixed_units = fixed.length().to_int64() + query.length().to_int64()
  let content = @catalog.max_comment_subject_units.to_int64() + characters
  (
    fixed_units + 6L * content,
    "{\"body\":\"\"}".length().to_int64() + fixed_units + quotes + 7L * content,
  )
}

///|
fn github_comment_finalized_wire_units(body_export_units : Int64) -> Int64 {
  let cid_units = "sha256:".length().to_int64() + 64L
  body_export_units + ",\"requestCid\":\"\"".length().to_int64() + cid_units
}

///|
// The native constructor owns a closed literal forest: three Objects and
// three subject-check/four mutation String nodes, at maximum object depth2.
// Use the EXISTING common fixed-control envelope for each of the TWO actual
// stringify calls. This conservatively co-counts the whole retained forest at
// both calls; it is not a new per-provider Iter/closure/slot price table.
fn github_comment_request_construction_inventory(
  subject_check : Bool,
) -> @execution.PreparationRepresentationUnits? {
  let json_nodes = if subject_check { 6 } else { 8 }
  guard @encode.text_writer_construction_inventory(0, json_nodes, 2)
    is Some(controls) else {
    return None
  }
  let stringify_calls = 2L
  let (inner, outer) = github_comment_request_wire_bounds(subject_check)
  let exported = if subject_check {
    outer
  } else {
    github_comment_finalized_wire_units(outer)
  }
  let marker_units = if subject_check {
    0L
  } else {
    3L * 2L * @catalog.max_comment_characters.to_int64()
  }
  Some({
    record_headers: stringify_calls * controls.record_headers,
    reference_slots: stringify_calls * controls.reference_slots,
    scalar_words: stringify_calls * controls.scalar_words,
    // Bodies and outer exports coexist with their previous builders. The
    // mutation also builds the original marker and hashes the encoded body.
    owned_utf16_units: 2L * inner + 2L * exported + 8L + marker_units,
    owned_wire_bytes: if subject_check {
      0L
    } else {
      3L * inner
    },
  })
}

///|
fn github_comment_request_capacity(
  subject_check : Bool,
) -> @execution.ExecutionCapacity? {
  guard github_comment_request_construction_inventory(subject_check)
    is Some(retained) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace: {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Native request/export constructor DATA, held until its output retirement.
/// The Host separately backs quotation, original input, JS decode/map/hash,
/// saved request, HTTP/secret/response/failed-child overlap BEFORE invocation.
/// This neither constructs a request nor issues capacity, attempts or grants.
#export_name("githubAddCommentRequestConstructionCapacity")
pub fn github_add_comment_request_construction_capacity() -> @execution.ExecutionCapacity? {
  github_comment_request_capacity(false)
}

///|
/// Separate original subject-check constructor; same exclusions and lifetime.
#export_name("githubCommentSubjectRequestConstructionCapacity")
pub fn github_comment_subject_request_construction_capacity() -> @execution.ExecutionCapacity? {
  github_comment_request_capacity(true)
}

///|
pub fn installed_standard_create_http_limits() -> Array[Int32] {
  [
    @catalog.comment_http_request_bytes,
    @catalog.comment_page_limits.max_bytes,
    @catalog.comment_page_limits.max_nodes,
    @catalog.comment_page_limits.max_depth,
  ]
}

///|
fn github_comment_response_export_geometry() -> @source.ParseLimits {
  // The original output has <=8 Json nodes at depth<=3 (success/refusal
  // alternatives co-count). IdRepresentationChanged is the longest fixed
  // protocol label here; use its ORIGINAL projection, not another label table.
  // Eight complete such fixed records conservatively cover keys, punctuation,
  // number spellings and all fixed labels. The one variable String may come
  // from the bounded response; six bytes per original byte cover JSON escapes.
  let fixed = graphql_issue_name(IdRepresentationChanged).stringify().length()
  {
    max_input_bytes: 6 * @catalog.comment_page_limits.max_bytes + 8 * fixed,
    max_nodes: 8,
    max_depth: 3,
  }
}

///|
fn github_comment_effect_response_export_geometry() -> @source.ParseLimits {
  // A rejected mutation has the longest fixed reply, with one additional
  // string from the provider. Charge six bytes per original byte for escaping.
  let fixed = @catalog.comment_effect_outcome(200, Rejected(kind=""))
    .stringify()
    .length()
  {
    max_input_bytes: 6 * @catalog.comment_page_limits.max_bytes + fixed,
    max_nodes: 10,
    max_depth: 4,
  }
}

///|
fn github_comment_projection_capacity(
  response : @source.ParseLimits,
) -> @execution.ExecutionCapacity? {
  guard @encode.text_writer_construction_inventory(
      response.max_input_bytes,
      response.max_nodes,
      response.max_depth,
    )
    is Some(writer) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: writer.record_headers,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Native quantities and existing ParseLimits DATA. The Host forwards this
/// entire Option/Array/tuple value unchanged to the typed Core adapter; it
/// never peels/reboxes an Option or supplies capacity from JS numbers.
/// Entry order is write request, subject request, write reply, subject reply.
/// Each entry retains native capacity, optional native byte-JSON input shape,
/// and exact upper geometry of the returned JSON String. These are neither a
/// whole Host recipe nor a transfer/grant/cleanup observation.
pub fn installed_standard_create_construction_profile() -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  guard github_comment_request_capacity(false) is Some(write) &&
    github_comment_request_capacity(true) is Some(read) else {
    return None
  }
  let (_, write_wire) = github_comment_request_wire_bounds(false)
  let (_, read_wire) = github_comment_request_wire_bounds(true)
  // UTF8 uses at most three bytes per valid UTF16 unit. No HTTP cap bounds
  // these earlier native outputs; controls can exceed that later send quota.
  let write_export : @source.ParseLimits = {
    max_input_bytes: (3L * github_comment_finalized_wire_units(write_wire)).to_int(),
    max_nodes: 3,
    max_depth: 1,
  }
  let read_export : @source.ParseLimits = {
    max_input_bytes: (3L * read_wire).to_int(),
    max_nodes: 2,
    max_depth: 1,
  }
  let write_reply = github_comment_effect_response_export_geometry()
  let subject_reply = github_comment_response_export_geometry()
  guard github_comment_projection_capacity(write_reply) is Some(projected_write) &&
    github_comment_projection_capacity(subject_reply) is Some(projected_subject) else {
    return None
  }
  let input : @source.ParseLimits = {
    max_input_bytes: @catalog.comment_page_limits.max_bytes,
    max_nodes: @catalog.comment_page_limits.max_nodes,
    max_depth: @catalog.comment_page_limits.max_depth,
  }
  Some([
    (write, None, Some(write_export)),
    (read, None, Some(read_export)),
    (projected_write, Some(input), Some(write_reply)),
    (projected_subject, Some(input), Some(subject_reply)),
  ])
}

///|
#export_name("installedStandardCreateHttpLimits")
pub fn installed_standard_create_http_limits__js() -> FixedArray[Int32] {
  let js_boundary_export_result = installed_standard_create_http_limits()
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("installedStandardCreateConstructionProfile")
pub fn installed_standard_create_construction_profile__js() -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = installed_standard_create_construction_profile()
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
