///|
/// Record acknowledgements either carry an ID and a revision or confirm
/// removal. The latter emits a fixed outcome and a separately quoted ID.
pub(all) enum InstalledRecordReply {
  Written(keyed~ : Bool)
  Removed(outcome_bytes~ : Int32)
}

///|
pub fn record_reply_storage(
  kind : InstalledRecordReply,
  fields : Int32,
  body_bytes : Int32,
  identity_bytes : Int32,
  output : @source.ParseLimits,
) -> @execution.PreparationStorage? {
  if fields < 0 ||
    body_bytes < 0 ||
    body_bytes > output.max_input_bytes ||
    identity_bytes < 1 ||
    output.max_input_bytes < 1 ||
    output.max_nodes < 1 ||
    output.max_depth < 1 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let nodes = Int32::min(b, output.max_nodes)
  let depth = Int32::min(nodes, output.max_depth)
  // Root and row views and the selected references coexist with all
  // response, comparison and failure carriers. Charge each selected field
  // once regardless of the width of a malformed response.
  guard @decode.issue_construction_extent(depth) is Some(issue) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=48L, references=80L, words=48L),
        ReferenceArrays(1L, arrays=12L, items=12L),
        ReferenceArrays(fields.to_int64(), arrays=0L, items=4L),
      ],
      [],
      base=@execution.preparation_collection_units(issue),
    )
    is Some(controls) else {
    return None
  }
  let receive = [Indexed(b, nodes, depth)]
  match kind {
    Written(keyed~) => {
      let extra = if keyed { 1L } else { 0L }
      guard @execution.preparation_writer_bound(
          output.max_input_bytes,
          [(128L, 1L), (extra, 32L)],
          escaped_utf16=[(Int32::min(b, identity_bytes).to_int64(), 1L)],
        )
        is Some(outcome) &&
        @decode.closed_object_field_construction_extent(Some(nodes), 2, 0L)
        is Some(closed) &&
        @execution.preparation_layout_units(
          [
            Instances(1L, closed, copies=2L),
            Instances(
              1L,
              @decode.indexed_child_construction_extent(),
              copies=6L + extra * 4L,
            ),
            // A key lookup can return the create case with its own singleton
            // ID and revision vectors in addition to the update views.
            Records(extra, headers=16L, references=28L, words=12L),
            ReferenceArrays(extra, arrays=2L, items=2L),
          ],
          [],
          base=controls,
        )
        is Some(views) &&
        @execution.preparation_layout_units(
          [
            Records(1L, headers=16L, references=24L, words=16L),
            Records(extra, headers=6L, references=12L, words=4L),
          ],
          [
            OwnedText(b.to_int64(), copies=1L),
            OwnedText(outcome.to_int64(), copies=1L),
            OwnedText(64L, copies=1L),
          ],
        )
        is Some(retained) else {
        return None
      }
      codec_storage(retained, receive~, transform=[views], write=[
        Text(outcome, output.max_nodes, output.max_depth),
        Digest(0, 0),
      ])
    }
    Removed(outcome_bytes~) => {
      let outcome = Int32::min(output.max_input_bytes, outcome_bytes)
      guard outcome > 0 &&
        @execution.preparation_writer_bound(output.max_input_bytes, [
          (identity_bytes.to_int64(), 1L),
          (2L, 1L),
        ])
        is Some(identity) &&
        @execution.preparation_layout_units(
          [ReferenceArrays(1L, arrays=0L, items=4L)],
          [],
          base=controls,
        )
        is Some(views) &&
        @execution.preparation_layout_units(
          [Records(1L, headers=8L, references=16L, words=8L)],
          [OwnedText(64L, copies=1L), OwnedText(outcome.to_int64(), copies=1L)],
        )
        is Some(retained) else {
        return None
      }
      codec_storage(retained, receive~, transform=[views], write=[
        Text(identity, 1, 0),
        Text(outcome, 3, Int32::min(2, output.max_depth)),
        Digest(0, 0),
      ])
    }
  }
}

///|
/// The input owner already carries the parser. A returned generated ID
/// and revision still need a closed object view, field correspondence and
/// the complete acknowledgement writer, including a failed lookup.
pub fn generated_identity_reply_units(
  field_count : Int32,
  output : @source.ParseLimits,
) -> @execution.PreparationRepresentationUnits? {
  let depth = output.max_depth
  let nodes = output.max_nodes
  let bytes = output.max_input_bytes
  guard field_count >= 0 &&
    bytes > 0 &&
    nodes > 0 &&
    depth > 0 &&
    @decode.closed_object_field_construction_extent(Some(nodes), 2, 0L)
    is Some(closed) &&
    @decode.issue_construction_extent(depth) is Some(issue) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=21L, references=25L, words=18L),
        ReferenceArrays(1L, arrays=5L, items=6L),
        ReferenceArrays(field_count.to_int64(), arrays=0L, items=1L),
        Instances(1L, closed, copies=1L),
        Instances(1L, issue, copies=1L),
        Instances(1L, @decode.indexed_child_construction_extent(), copies=4L),
      ],
      [],
    )
    is Some(body) else {
    return None
  }
  codec_workspace(transform=[body], write=[
    Text(bytes, nodes, depth),
    Digest(0, 0),
  ])
}
