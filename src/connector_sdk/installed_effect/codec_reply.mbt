///|
/// Connector declarations describe counts and ownership. Only the shared
/// estimator converts them to storage units or combines simultaneous work.
pub(all) enum CodecLayout {
  Layout(
    Array[@shape.CollectionLayoutItem],
    Array[@execution.PreparationBacking],
  )
  StringValue(Int32)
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
    NativeTree(bytes, nodes, tree) =>
      @execution.preparation_native_json_units(bytes, nodes, tree)
    CanonicalTree(nodes, depth, objects~) =>
      @execution.preparation_canonical_json_units(nodes, depth, objects~)
    JsonForest(trees) => @execution.preparation_json_forest_units(trees)
  }
}

///|
/// The original input, temporary projections and sinks coexist with the
/// returned value. A failed prefix cannot release a partially written reply.
pub fn codec_capacity(
  retained : CodecLayout,
  receive~ : Array[CodecRead] = [],
  transform~ : Array[CodecLayout] = [],
  write~ : Array[CodecWrite] = [],
) -> @execution.ExecutionCapacity? {
  guard retained.units() is Some(held) else { return None }
  let work = Array(capacity=transform.length())
  for layout in transform {
    guard layout.units() is Some(units) else { return None }
    work.push(units)
  }
  codec_storage(held, receive~, transform=work, write~).bind(
    @execution.preparation_storage_capacity,
  )
}
