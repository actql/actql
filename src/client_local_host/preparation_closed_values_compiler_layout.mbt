///|
/// Pinned builtin Array growth: empty append arrays start at eight slots and
/// double (arraycore_nonjs.mbt::array_growth_capacity). JS exposes only logical
/// length; this common logical spare-capacity envelope covers that length too.
/// This is not a claim about either engine's allocator or physical heap size.
fn closed_values_append_capacity(length : Int32) -> Int64? {
  if length < 0 {
    return None
  }
  if length == 0 {
    return Some(0L)
  }
  let mut capacity = 8L
  while capacity < length.to_int64() {
    capacity *= 2L
  }
  Some(capacity)
}

///|
/// Logical sorting frame/view envelope for the pinned builtin sort_by, not
/// engine stack/RSS. Only the smaller partition recurses, so repeatedly halving
/// field count bounds all live quick-sort frames. Each level counts all named
/// argument/loop/local slots (including shadows): eight reference slots and
/// fifteen scalar slots, plus two tuple results, three views and two predecessor
/// Options: (8 headers,13 refs,27 words). Fixed nonrecursive helper frames are model-A runtime baseline, not
/// per-request owners. Pivot's two allocated closures/counter box/tuple, two
/// partition tuple results, heap slice view and comparator closure contribute
/// (8,5,9); these are allocated objects, not baseline frames.
/// Both schema-name and Field sorts are synchronous and share this peak, not
/// two retained arrays or one frame per comparison. ASCII comparison borrows
/// strings. This constructor convention excludes opaque runtime stack backing.
fn closed_values_sort_scratch_layout(
  fields : Int32,
) -> @execution.PreparationRepresentationUnits? {
  if fields <= 0 {
    return None
  }
  let mut size = fields
  let mut depth = 1L
  while size > 1 {
    size = size / 2
    depth += 1L
  }
  Some({
    record_headers: 8L + 8L * depth,
    reference_slots: 5L + 13L * depth,
    scalar_words: 9L + 27L * depth,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
/// The checked source census is available before constructing the new backing.
/// Split graphs borrow the logical lineage index. The physical direction
/// additionally retains the checked Content and Model receiving edges.
fn serialization_topology_capacity(
  program : @syntax.ProgramPreparationData,
  stages : Int32,
  graph_work : Int32,
) -> (Int64, Int64)? {
  let stages = stages.to_int64()
  let serializers = program.serializations.to_int64()
  let models = program.model_steps.to_int64()
  // Each occupied producer slot costs work in the existing walk. Counting all
  // possible original pairs up to that same work also bounds partial graphs.
  let producers = Int64::min(
    serializers * models,
    Int64::max(0L, graph_work.to_int64()),
  )
  let growing_arrays = Int64::min(stages, serializers) +
    Int64::min(serializers, producers)
  let arrays = stages + serializers
  // At most one checked Content input per Model Task. The sparse index
  // borrows the existing two DataEdges for each retained input.
  let model_inputs = if serializers == 0L { 0L } else { models }
  let input_maps = if model_inputs == 0L { 0L } else { 1L }
  // Prepared owns one scalar Array per Stage. The shared DAG index holds one
  // key and one producer Array per serializer. The coordinates own two words.
  guard @shape.reference_array_retained_extent(
      arrays,
      8L * growing_arrays + 2L * (serializers + producers),
    )
    is Some(array) &&
    @shape.map_retained_extent(1L, 8L + 4L * serializers, serializers)
    is Some(index) &&
    @shape.map_retained_extent(
      input_maps,
      8L * input_maps + 4L * model_inputs,
      model_inputs,
    )
    is Some(input_index) &&
    @shape.add_collection_construction_extents(array, index) is Some(topology) &&
    @shape.add_collection_construction_extents(topology, input_index)
    is Some(held) &&
    @execution.preparation_representation_cost({
      record_headers: held.record_headers +
      serializers +
      producers +
      model_inputs,
      reference_slots: held.reference_slots + stages + 2L + 2L * model_inputs,
      scalar_words: held.scalar_words + 2L * (serializers + producers),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) else {
    return None
  }
  // Each walk visits original Step and Input coordinates at most once per
  // map entry. Different serializers use these two scratch maps in series.
  let scratch_maps = if serializers == 0L { 0L } else { 2L }
  let scratch_keys = if serializers == 0L {
    0L
  } else {
    program.operations.to_int64() + program.input_slots.to_int64()
  }
  guard @shape.collection_construction_extent({
      // Key/value tuples, plus the walk closure, seed pair, seed array and
      // transient lookup/return alternatives at one synchronous boundary.
      // The candidate receiver array coexists with the physical index,
      // whose entries borrow two original DataEdges apiece.
      records: serializers +
      producers +
      scratch_keys +
      8L * scratch_maps +
      model_inputs,
      record_references: stages + 3L + 10L * scratch_maps + 2L * model_inputs,
      record_words: 2L * (serializers + producers + scratch_keys) +
      8L * scratch_maps,
      reference_arrays: serializers + input_maps,
      reference_items: producers + model_inputs,
      scalar_arrays: stages,
      scalar_items: serializers,
      maps: 1L + scratch_maps + input_maps,
      map_entries: serializers + scratch_keys + model_inputs,
    })
    is Some(peak) &&
    @execution.preparation_representation_cost({
      record_headers: peak.record_headers,
      reference_slots: peak.reference_slots,
      scalar_words: peak.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(construction) else {
    return None
  }
  Some((retained, construction))
}
