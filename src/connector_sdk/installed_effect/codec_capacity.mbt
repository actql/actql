///|
// The caller supplies the limits of the original parser. A literal borrows
// text while an indexed document owns its tree and admission index.
priv enum CodecRead {
  Indexed(Int32, Int32, Int32)
  Literal(Int32, Int32, Int32)
  Preserving(Int32, Int32, Int32)
}

///|
priv enum CodecWrite {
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
