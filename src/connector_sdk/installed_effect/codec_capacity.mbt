///|
// The caller supplies the limits of the original parser. A literal borrows
// text while an indexed document owns its tree and admission index.
pub(all) enum CodecRead {
  Indexed(Int32, Int32, Int32)
  Normalized(Int32, Int32, Int32)
  IndexedBytes(Int32, Int32, Int32, Int32?)
  Literal(Int32, Int32, Int32)
  Preserving(Int32, Int32, Int32)
}

///|
pub(all) enum CodecWrite {
  Text(Int32, Int32, Int32)
  TextCopies(Int32, Int32, Int32, copies~ : Int32, held~ : Int32)
  Digest(Int32, Int32)
}

///|
// One synchronous codec can fail at any step. Keep its original inputs,
// conversions and all active sinks live together through that prefix.
// TextCopies deducts only completed outputs already held by the caller.
fn codec_workspace(
  receive~ : Array[CodecRead] = [],
  transform~ : Array[@execution.PreparationRepresentationUnits] = [],
  write~ : Array[CodecWrite] = [],
) -> @execution.PreparationRepresentationUnits? {
  let stages = []
  for read in receive {
    let units = match read {
      Indexed(bytes, nodes, depth) =>
        @execution.preparation_indexed_json_parse_units(
          bytes, nodes, depth, false,
        )
      Normalized(bytes, nodes, depth) =>
        @execution.preparation_indexed_json_parse_units(
          bytes, nodes, depth, true,
        )
      IndexedBytes(bytes, nodes, depth, source_nodes) =>
        @execution.preparation_indexed_json_bytes_units(
          bytes,
          nodes,
          depth,
          source_nodes~,
        )
      Literal(bytes, nodes, depth) =>
        @execution.preparation_json_input_units(
          bytes,
          nodes,
          depth,
          SourceLiteral,
        )
      Preserving(bytes, nodes, depth) =>
        @execution.preparation_json_input_units(
          bytes,
          nodes,
          depth,
          PreservingAdmission,
        )
    }
    guard units is Some(units) else { return None }
    stages.push(units)
  }
  for part in transform {
    stages.push(part)
  }
  for sink in write {
    let units = match sink {
      Text(bytes, nodes, depth) =>
        @execution.preparation_json_writer_units(bytes, nodes, depth)
      TextCopies(bytes, nodes, depth, copies~, held~) =>
        @execution.preparation_json_writer_units(
          bytes,
          nodes,
          depth,
          copies~,
          retained_outputs=held,
        )
      Digest(keys, depth) =>
        @execution.preparation_hash_writer_units(keys, depth)
    }
    guard units is Some(units) else { return None }
    stages.push(units)
  }
  @execution.compose_preparation_representation(stages)
}

///|
// Finish a projection that returns only its retained view. The caller funds
// the original transport, any enclosing owner, and the eventual response.
fn codec_storage(
  retained : @execution.PreparationRepresentationUnits,
  receive~ : Array[CodecRead] = [],
  transform~ : Array[@execution.PreparationRepresentationUnits] = [],
  write~ : Array[CodecWrite] = [],
) -> @execution.PreparationStorage? {
  guard codec_workspace(receive~, transform~, write~) is Some(workspace) else {
    return None
  }
  Some({ retained, workspace, })
}

///|
// The original checked object, its field-ordering scratch and the emission
// stack are live with the projected schema or typed request.
fn codec_object_fields(
  fields : Int32,
  name_units : Int32,
  emission_nodes : Int32,
) -> @execution.PreparationRepresentationUnits? {
  guard @contract.object_construction_inventory(fields, name_units)
    is Some(object) &&
    @contract.checked_emission_construction_extent(emission_nodes)
    is Some(emitter) else {
    return None
  }
  @execution.preparation_layout_units(
    [
      Instances(1L, object.retained, copies=1L),
      Instances(1L, object.scratch, copies=1L),
      Instances(1L, emitter, copies=1L),
    ],
    [OwnedText(object.scratch_utf16_units, copies=1L)],
  )
}

///|
// An atomic codec may have to hold its entire working set for a caller
// which has no earlier cut at which to release its upper bound.
fn codec_peak(
  receive~ : Array[CodecRead] = [],
  transform~ : Array[@execution.PreparationRepresentationUnits] = [],
  write~ : Array[CodecWrite] = [],
) -> @execution.ExecutionCapacity? {
  guard codec_workspace(receive~, transform~, write~) is Some(peak) else {
    return None
  }
  @execution.preparation_retained_capacity([peak])
}

///|
/// A borrowed catalog needs one independent lookup table for comparison.
/// The caller owns the original names and values through the check.
pub fn borrowed_index_capacity(
  entries : Int32,
) -> @execution.ExecutionCapacity? {
  if entries < 1 {
    return None
  }
  guard @execution.preparation_layout_units(
      [Maps(1L, maps=1L, entries=entries.to_int64())],
      [],
    )
    is Some(index) else {
    return None
  }
  codec_storage(@execution.empty_preparation_units(), transform=[index]).bind(
    @execution.preparation_storage_capacity,
  )
}

///|
// The schema, mapping, view and manifest writers can all fail after building
// their raw forests. This counts only the bounded writers and their digests.
fn codec_documents(
  limits : @source.ParseLimits,
  documents : Array[(Int64, Int64)],
) -> @execution.PreparationRepresentationUnits? {
  let emissions = []
  for (bytes, nodes) in documents {
    guard @execution.preparation_json_write_and_hash_units(
        bytes,
        nodes,
        limits.max_input_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
      is Some(emission) else {
      return None
    }
    emissions.push(emission)
  }
  @execution.compose_preparation_representation(emissions)
}
