///|
/// Construction of the original measuring Writer, not a byte-output sink.
/// Arguments describe actual simultaneously live keys and container depth;
/// they are not codec policy allowances or permission to construct the writer.
/// Input Strings and emitter/scanner continuations remain separately owned.
/// A proved ordered emitter can exclude its ordered frames from Map backing.
pub fn measuring_writer_construction_extent(
  live_keys : Int32,
  depth : Int32,
  unordered_depth~ : Int32 = depth,
) -> @shape.CollectionConstructionExtent? {
  if live_keys < 0 ||
    depth < 0 ||
    unordered_depth < 0 ||
    unordered_depth > depth ||
    (unordered_depth == 0 && live_keys != 0) {
    return None
  }
  // MeasureOutput is a payload-free variant. The Writer/frame owner already
  // includes Writer.output. Conservatively count a sink header, plus the
  // three-word tuple returned by finish_measurement_usage.
  let frames = writer_frame_construction_extent(
    live_keys,
    depth,
    unordered_depth~,
  )
  guard @shape.collection_construction_extent({
      records: 2L,
      record_references: 0L,
      record_words: 3L,
      reference_arrays: 0L,
      reference_items: 0L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(finish) else {
    return None
  }
  @shape.add_collection_construction_extents(frames, finish)
}

///|
/// The key measuring writer retains the existing six geometry counters and
/// its three-word key observer, and returns two key extents with geometry.
pub fn measuring_key_writer_construction_extent(
  live_keys : Int32,
  depth : Int32,
) -> @shape.CollectionConstructionExtent? {
  measuring_writer_construction_extent(live_keys, depth).bind(extent => {
    @shape.add_collection_construction_extents(extent, {
      record_headers: 4L,
      reference_slots: 3L,
      scalar_words: 20L,
    })
  })
}
