///|
/// Connector declarations describe counts and ownership. Only the shared
/// estimator converts them to storage units or combines simultaneous work.
pub(all) enum CodecLayout {
  Layout(
    Array[@shape.CollectionLayoutItem],
    Array[@execution.PreparationBacking],
  )
  StringValue(Int32)
  NormalizedText(Int32)
  IndexedChildren(copies~ : Int32)
  ObjectFields(Int32, Int32, emission_nodes~ : Int32)
  NativeTree(Int32, Int32, @execution.PreparationJsonTree)
  CanonicalTree(Int32, Int32, objects~ : Int32)
  JsonForest(Array[(Int64, Int64)])
}

///|
fn CodecLayout::units(
  self : Self,
) -> @execution.PreparationRepresentationUnits? {
  match self {
    Layout(items, backing) =>
      @execution.preparation_layout_units(items, backing)
    StringValue(size) if size >= 0 =>
      Some(@execution.preparation_string_units(size.to_int64()))
    StringValue(_) => None
    NormalizedText(bytes) =>
      @execution.preparation_normalization_units(bytes).map(pair => pair.0)
    IndexedChildren(copies~) if copies > 0 =>
      @execution.preparation_layout_units(
        [
          Instances(
            1L,
            @decode.indexed_child_construction_extent(),
            copies=copies.to_int64(),
          ),
        ],
        [],
      )
    IndexedChildren(copies=_) => None
    ObjectFields(fields, name_units, emission_nodes~) =>
      codec_object_fields(fields, name_units, emission_nodes)
    NativeTree(bytes, nodes, tree) =>
      @execution.preparation_native_json_units(bytes, nodes, tree)
    CanonicalTree(nodes, depth, objects~) =>
      @execution.preparation_canonical_json_units(nodes, depth, objects~)
    JsonForest(trees) => @execution.preparation_json_forest_units(trees)
  }
}

///|
/// Preserve the split between output and scratch when this constructor
/// extends an observation or request that is still live. Both owners
/// overlap until the enclosing constructor returns.
pub fn codec_layout_storage(
  retained : CodecLayout,
  receive~ : Array[CodecRead] = [],
  transform~ : Array[CodecLayout] = [],
  write~ : Array[CodecWrite] = [],
  base? : @execution.PreparationStorage,
) -> @execution.PreparationStorage? {
  guard retained.units() is Some(retained) &&
    codec_storage(retained, receive~, layouts=transform, write~)
    is Some(current) else {
    return None
  }
  guard base is Some(base) else { return Some(current) }
  guard @execution.compose_preparation_representation([
      base.retained,
      current.retained,
    ])
    is Some(held) &&
    @execution.compose_preparation_representation([
      base.workspace,
      current.workspace,
    ])
    is Some(scratch) else {
    return None
  }
  Some({ retained: held, workspace: scratch, })
}

///|
/// The original input, temporary projections and sinks coexist with the
/// returned value. A failed prefix cannot release a partially written result.
/// When reusing the workspace bound of a previous stage, its returned data
/// is already held by the caller. Only the private workspace is charged.
pub fn codec_capacity(
  retained : CodecLayout,
  receive~ : Array[CodecRead] = [],
  transform~ : Array[CodecLayout] = [],
  write~ : Array[CodecWrite] = [],
  workspace_of? : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  guard codec_layout_storage(retained, receive~, transform~, write~).bind(
      @execution.preparation_storage_capacity,
    )
    is Some(result) else {
    return None
  }
  match workspace_of {
    None => Some(result)
    Some(previous) =>
      @execution.add_execution_capacity(
        result,
        @execution.project_preparation_capacity(previous, WorkspaceOnly),
      )
  }
}
