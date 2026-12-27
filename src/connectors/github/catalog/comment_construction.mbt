///|
// The fixed GraphQL documents contain no JSON escape characters.
pub fn github_comment_request_wire_bounds(
  subject_check : Bool,
) -> (Int64, Int64) {
  let (fixed, query, characters) = if subject_check {
    ("{\"query\":\"\",\"variables\":{\"id\":\"\"}}", comment_subject_query, 0)
  } else {
    (
      "{\"query\":\"\",\"variables\":{\"subjectId\":\"\",\"body\":\"\"}}", add_comment_mutation,
      max_comment_characters,
    )
  }
  @installed_effect.nested_json_text_bounds(
    fixed,
    query,
    "{\"body\":\"\"}",
    key_units=max_comment_subject_units.reinterpret_as_uint(),
    value_characters=characters.reinterpret_as_uint(),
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
pub fn github_comment_request_construction_inventory(
  subject_check : Bool,
) -> @execution.PreparationRepresentationUnits? {
  let json_nodes = if subject_check { 6 } else { 8 }
  guard @encode.text_writer_construction_inventory(0, json_nodes, 2)
    is Some(controls) else {
    return None
  }
  let (inner, outer) = github_comment_request_wire_bounds(subject_check)
  let exported = if subject_check {
    outer
  } else {
    github_comment_finalized_wire_units(outer)
  }
  // Two stringify calls share the same forest geometry. The literal
  // backing replaces the generic writer text estimate for both calls.
  @installed_effect.preparation_layout_units(
    [
      Records(
        2L,
        headers=controls.record_headers,
        references=controls.reference_slots,
        words=controls.scalar_words,
      ),
    ],
    [
      OwnedText(inner, copies=2L),
      OwnedText(exported, copies=2L),
      OwnedText(8L, copies=1L),
      OwnedText(
        max_comment_characters.to_int64(),
        copies=if subject_check { 0L } else { 6L },
      ),
      OwnedWire(inner, copies=if subject_check { 0L } else { 3L }),
    ],
  )
}

///|
fn github_comment_request_capacity(
  subject_check : Bool,
) -> @execution.ExecutionCapacity? {
  guard github_comment_request_construction_inventory(subject_check)
    is Some(retained) else {
    return None
  }
  @installed_effect.preparation_retained_capacity([retained])
}

///|
/// Native request/export constructor DATA, held until its output retirement.
/// The Host separately backs quotation, original input, JS decode/map/hash,
/// saved request, HTTP/secret/response/failed-child overlap BEFORE invocation.
/// This neither constructs a request nor issues capacity, attempts or grants.
pub fn github_add_comment_request_construction_capacity() -> @execution.ExecutionCapacity? {
  github_comment_request_capacity(false)
}

///|
/// Separate original subject-check constructor; same exclusions and lifetime.
pub fn github_comment_subject_request_construction_capacity() -> @execution.ExecutionCapacity? {
  github_comment_request_capacity(true)
}

///|
pub fn installed_standard_create_http_limits() -> Array[Int32] {
  [
    comment_http_request_bytes,
    comment_page_limits.max_bytes,
    comment_page_limits.max_nodes,
    comment_page_limits.max_depth,
  ]
}

///|
fn github_comment_response_export_geometry() -> @source.ParseLimits? {
  // The subject observation includes the original refusal or exchange
  // description. Its output includes the disposition of that refusal.
  // Eight complete such fixed records conservatively cover keys, punctuation,
  // number spellings and all fixed labels. The one variable String may come
  // from the bounded response; six bytes per original byte cover JSON escapes.
  let fixed = graphql_issue_diagnostic(IdRepresentationChanged)
    .stringify()
    .length()
  @installed_effect.codec_export_limits(
    12,
    4,
    fixed=[(fixed.to_int64(), 8L)],
    escaped_units=comment_page_limits.max_bytes.to_int64(),
  )
}

///|
fn github_comment_effect_response_export_geometry() -> @source.ParseLimits? {
  // A rejected mutation has the longest fixed reply, with one additional
  // string from the provider. Charge six bytes per original byte for escaping.
  let fixed = comment_effect_outcome(200, Rejected(kind=""))
    .stringify()
    .length()
  @installed_effect.codec_export_limits(
    10,
    4,
    fixed=[(fixed.to_int64(), 1L)],
    escaped_units=comment_page_limits.max_bytes.to_int64(),
  )
}

///|
fn github_comment_projection_capacity(
  response : @source.ParseLimits,
) -> @execution.ExecutionCapacity? {
  guard @installed_effect.preparation_json_writer_units(
      response.max_input_bytes,
      response.max_nodes,
      response.max_depth,
    )
    is Some(writer) else {
    return None
  }
  @installed_effect.preparation_retained_capacity([writer])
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
  guard @installed_effect.codec_export_limits(
      3,
      1,
      serialized_units=github_comment_finalized_wire_units(write_wire),
    )
    is Some(write_export) &&
    @installed_effect.codec_export_limits(2, 1, serialized_units=read_wire)
    is Some(read_export) &&
    github_comment_effect_response_export_geometry() is Some(write_reply) &&
    github_comment_response_export_geometry() is Some(subject_reply) else {
    return None
  }
  guard github_comment_projection_capacity(write_reply) is Some(projected_write) &&
    github_comment_projection_capacity(subject_reply) is Some(projected_subject) else {
    return None
  }
  let input : @source.ParseLimits = {
    max_input_bytes: comment_page_limits.max_bytes,
    max_nodes: comment_page_limits.max_nodes,
    max_depth: comment_page_limits.max_depth,
  }
  Some([
    (write, None, Some(write_export)),
    (read, None, Some(read_export)),
    (projected_write, Some(input), Some(write_reply)),
    (projected_subject, Some(input), Some(subject_reply)),
  ])
}
