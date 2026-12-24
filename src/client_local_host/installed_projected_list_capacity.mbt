///|
/// The list retains the typed column plan together with subsequent responses.
/// The adopted Contracts and path strings remain borrowed by this plan.
pub fn installed_projected_list_column_capacity(
  columns : Array[@list.Column],
) -> @execution.ExecutionCapacity? {
  let count = columns.length().to_int64()
  guard @shape.reference_array_retained_extent(
      1L,
      columns.capacity().to_int64(),
    )
    is Some(array) else {
    return None
  }
  let mut extent : @shape.CollectionConstructionExtent = {
    record_headers: count + array.record_headers,
    reference_slots: 3L * count + array.reference_slots,
    scalar_words: array.scalar_words,
  }
  for column in columns {
    guard installed_projected_column_source_extent(column.source)
      is Some(source) &&
      @shape.add_collection_construction_extents(extent, source) is Some(next) else {
      return None
    }
    extent = next
  }
  guard @execution.preparation_representation_cost({
      record_headers: extent.record_headers,
      reference_slots: extent.reference_slots,
      scalar_words: extent.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) else {
    return None
  }
  @execution.execution_capacity(bytes, bytes)
}

///|
fn installed_projected_column_source_extent(
  source : @list.ColumnSource,
) -> @shape.CollectionConstructionExtent? {
  let (path, extra_headers, extra_references, extra_words) = match source {
    At(path) | DecimalText(path) | NumberTokenDecimal(path) =>
      (path, 0L, 0L, 0L)
    SplitText(path, ..)
    | SplitNonemptyText(path, ..)
    | ScalarText(path, _)
    | TimestampText(path, ..)
    | DateText(path, ..)
    | ObjectFields(path, _)
    | ObjectProjection(path, _)
    | ArrayElements(path, _) => (path, 0L, 1L, 0L)
    ObjectText(path, ..) => (path, 0L, 2L, 0L)
    TaggedValue(tag, _) => (tag.path, 1L, 5L, 1L)
    KeyedArrayElements(path, _, _) => (path, 1L, 5L, 1L)
    // The variant retains one callback reference. The declared Contract is
    // borrowed by the reader when it checks the projected cell.
    Derived(_) =>
      return Some({ record_headers: 1L, reference_slots: 1L, scalar_words: 0L, })
  }
  guard @shape.reference_array_retained_extent(1L, path.capacity().to_int64())
    is Some(array) else {
    return None
  }
  let mut extent : @shape.CollectionConstructionExtent = {
    record_headers: 1L + extra_headers + array.record_headers,
    reference_slots: 1L + extra_references + array.reference_slots,
    scalar_words: 1L + extra_words + array.scalar_words,
  }
  if source is (ObjectFields(_, children) | ObjectProjection(_, children)) {
    guard @shape.map_retained_extent(
        1L,
        @map_capacity.map_bucket_capacity(children).to_int64(),
        children.length().to_int64(),
      )
      is Some(map) &&
      @shape.add_collection_construction_extents(extent, map) is Some(next) else {
      return None
    }
    extent = next
    for _, child in children {
      guard installed_projected_column_source_extent(child) is Some(child) &&
        @shape.add_collection_construction_extents(extent, child) is Some(next) else {
        return None
      }
      extent = next
    }
  }
  if source
    is (ArrayElements(_, item)
    | TaggedValue(_, item)
    | KeyedArrayElements(_, item, _)) {
    guard installed_projected_column_source_extent(item) is Some(child) &&
      @shape.add_collection_construction_extents(extent, child) is Some(next) else {
      return None
    }
    extent = next
  }
  Some(extent)
}
