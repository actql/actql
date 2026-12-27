///|
// Same subject-node request forest and TWO stringify calls as the existing
// subject request. Only the fixed, unescaped GraphQL document grows. Keep the
// old whole envelope when it dominates; no constructor runs while quoting.
pub fn github_comment_confirmation_request_inventory() -> @execution.PreparationRepresentationUnits? {
  guard github_comment_request_construction_inventory(true) is Some(original) else {
    return None
  }
  // Old and new builders coexist for both the inner and exported document.
  @installed_effect.preparation_layout_units(
    [],
    [OwnedText(confirmation_query_growth(), copies=4L)],
    base=original,
  )
}

///|
fn confirmation_query_growth() -> Int64 {
  Int64::max(
    0L,
    comment_confirmation_query.length().to_int64() -
    comment_subject_query.length().to_int64(),
  )
}

///|
fn github_comment_confirmation_request_capacity() -> @execution.ExecutionCapacity? {
  guard github_comment_confirmation_request_inventory() is Some(retained) else {
    return None
  }
  @installed_effect.preparation_retained_capacity([retained])
}

///|
// Additional semantic work of the checked ORIGINAL marked body. Native byte
// parsing/index admission and returned-JSON construction remain separate tuple
// roles. Reuse actual decoder Owners for maps, cursors and detached issues;
// neither an allowed key count nor success is assumed for malformed input.
fn github_comment_confirmation_semantic_workspace(
  saved_request : Bool,
) -> @execution.PreparationRepresentationUnits? {
  let nodes = comment_page_limits.max_nodes
  let depth = comment_page_limits.max_depth
  guard @decode.open_object_construction_extent(nodes) is Some(opened) &&
    @decode.closed_object_field_construction_extent(
      Some(nodes),
      2,
      depth.to_int64(),
    )
    is Some(closed) &&
    @decode.issue_construction_extent(depth) is Some(issue) else {
    return None
  }
  // The saved root and variables are closed. The additional read-back
  // object is open. Each may reach the full supplied width on refusal.
  let objects = if saved_request { closed } else { opened }
  let copies = if saved_request { 2L } else { 1L }
  let results = if saved_request { 7L } else { 9L }
  let ids = if saved_request { 0L } else { 1L }
  @installed_effect.preparation_layout_units(
    [
      Instances(1L, objects, copies~),
      Instances(1L, @decode.indexed_child_construction_extent(), copies=4L),
      Instances(1L, issue, copies=3L),
      // Prefix/suffix views, concatenations, marked/row and text Results.
      Records(4L, headers=1L, references=1L, words=2L),
      Records(3L, headers=1L, references=0L, words=0L),
      Records(4L, headers=1L, references=1L, words=1L),
      Records(results, headers=1L, references=1L, words=1L),
      Records(ids, headers=2L, references=2L, words=1L),
    ],
    [
      // Three concatenations each own the body (up to two UTF16 units per
      // scalar), the marker and its CID. Read-back also spells three IDs.
      OwnedText(max_comment_characters.to_int64(), copies=6L),
      OwnedText(COMMENT_STAMP_SEPARATOR.length().to_int64(), copies=3L),
      OwnedText(COMMENT_STAMP_PREFIX.length().to_int64(), copies=3L),
      OwnedText(71L, copies=3L),
      OwnedText(COMMENT_STAMP_SUFFIX.length().to_int64(), copies=3L),
      OwnedText(
        max_comment_database_id_units.to_int64(),
        copies=if saved_request { 0L } else { 3L },
      ),
    ],
  )
}

///|
fn github_comment_confirmation_projection_capacity(
  original_report : @execution.ExecutionCapacity,
  saved_request : Bool,
) -> @execution.ExecutionCapacity? {
  guard github_comment_confirmation_semantic_workspace(saved_request)
    is Some(workspace) &&
    @installed_effect.preparation_closed_capacity([workspace], [])
    is Some(semantic) else {
    return None
  }
  // Keep semantic work co-held with the complete existing response envelope.
  // Its original 12-node/depth-4 geometry includes the confirmed outcome
  // with its subject ID, the saved request report and every refusal label.
  @execution.add_execution_capacity(original_report, semantic)
}

///|
/// Seven ACTUAL native roles for a confirmed comment CREATE. The original
/// four-role method remains unchanged for existing callers. A matching Host
/// recipe must explicitly select this whole native value, distinguish logical
/// preparation/finalization and independent initial/cold read occurrences,
/// and add its own JS/grant/secret/transfer/retention overlap before invoking.
/// No JavaScript Option/tuple reconstruction, resource grant or admission.
/// Order: original4; confirmation request; confirmation reply; saved wire.
pub fn installed_standard_create_confirmed_construction_profile() -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  guard installed_standard_create_construction_profile() is Some(original) &&
    original.length() == 4 &&
    github_comment_confirmation_request_capacity() is Some(request) else {
    return None
  }
  let (report, response_input, response_output) = original[3]
  guard github_comment_confirmation_projection_capacity(report, false)
    is Some(response) &&
    github_comment_confirmation_projection_capacity(report, true) is Some(saved) else {
    return None
  }
  let (_, old_wire) = github_comment_request_wire_bounds(true)
  guard @installed_effect.codec_export_limits(
      2,
      1,
      serialized_units=old_wire + confirmation_query_growth(),
    )
    is Some(request_output) else {
    return None
  }
  let saved_input : @source.ParseLimits = {
    max_input_bytes: comment_http_request_bytes,
    max_nodes: comment_page_limits.max_nodes,
    max_depth: comment_page_limits.max_depth,
  }
  Some([
    original[0],
    original[1],
    original[2],
    original[3],
    (request, None, Some(request_output)),
    (response, response_input, response_output),
    (saved, Some(saved_input), response_output),
  ])
}
