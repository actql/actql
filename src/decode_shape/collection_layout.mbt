///|
/// One group of equally shaped objects. Its count comes from the bounded
/// input, while the named quantities describe one instance. Item storage
/// can belong to an array or map already counted by another group.
pub(all) enum CollectionLayoutItem {
  Records(Int64, headers~ : Int64, references~ : Int64, words~ : Int64)
  Instances(Int64, CollectionConstructionExtent, copies~ : Int64)
  ReferenceArrays(Int64, arrays~ : Int64, items~ : Int64)
  ScalarArrays(Int64, arrays~ : Int64, items~ : Int64)
  Maps(Int64, maps~ : Int64, entries~ : Int64)
}

///|
/// Accumulate each dimension before expanding collection backing once.
/// No wrapped intermediate or negative dimension can be cancelled by
/// another item. Collection growth and Map storage have their usual owner.
pub fn collection_layout_extent(
  items : Array[CollectionLayoutItem],
) -> CollectionConstructionExtent? {
  let mut records = 0L
  let mut record_references = 0L
  let mut record_words = 0L
  let mut reference_arrays = 0L
  let mut reference_items = 0L
  let mut scalar_arrays = 0L
  let mut scalar_items = 0L
  let mut map_count = 0L
  let mut map_entries = 0L
  for item in items {
    match item {
      Records(count, headers~, references~, words~) => {
        records = @counts.checked_nonnegative_add_scaled_value(
          records, count, headers,
        )
        record_references = @counts.checked_nonnegative_add_scaled_value(
          record_references, count, references,
        )
        record_words = @counts.checked_nonnegative_add_scaled_value(
          record_words, count, words,
        )
      }
      Instances(count, extent, copies~) => {
        // A completed construction extent already includes its backing.
        let n = @counts.checked_nonnegative_add_scaled_value(0L, count, copies)
        records = @counts.checked_nonnegative_add_scaled_value(
          records,
          n,
          extent.record_headers,
        )
        record_references = @counts.checked_nonnegative_add_scaled_value(
          record_references,
          n,
          extent.reference_slots,
        )
        record_words = @counts.checked_nonnegative_add_scaled_value(
          record_words,
          n,
          extent.scalar_words,
        )
      }
      ReferenceArrays(count, arrays~, items~) => {
        reference_arrays = @counts.checked_nonnegative_add_scaled_value(
          reference_arrays, count, arrays,
        )
        reference_items = @counts.checked_nonnegative_add_scaled_value(
          reference_items, count, items,
        )
      }
      ScalarArrays(count, arrays~, items~) => {
        scalar_arrays = @counts.checked_nonnegative_add_scaled_value(
          scalar_arrays, count, arrays,
        )
        scalar_items = @counts.checked_nonnegative_add_scaled_value(
          scalar_items, count, items,
        )
      }
      Maps(count, maps~, entries~) => {
        map_count = @counts.checked_nonnegative_add_scaled_value(
          map_count, count, maps,
        )
        map_entries = @counts.checked_nonnegative_add_scaled_value(
          map_entries, count, entries,
        )
      }
    }
  }
  collection_construction_extent({
    records,
    record_references,
    record_words,
    reference_arrays,
    reference_items,
    scalar_arrays,
    scalar_items,
    maps: map_count,
    map_entries,
  })
}
