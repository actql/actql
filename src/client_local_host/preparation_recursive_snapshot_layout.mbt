///|
/// Constructor inventory for an already completed original Result, BEFORE
/// snapshot emission/parsing. This does not fund the preceding execution or
/// output export: their same checked Plan remains independently responsible.
fn recursive_snapshot_layout(
  logical_bytes : Int32,
  logical_nodes : Int32,
  logical_depth : Int32,
  fields : Int32,
  name_bytes : Int32,
  sealed_replay~ : Bool = false,
) -> ScalarSnapshotLayout? {
  // The logical {sort:"relation",value:ROWS} adds two value nodes and one
  // open container to the bare rows Array. Keys are not value nodes. Byte
  // length is kept as a conservative bound, without re-emitting the rows.
  if logical_bytes < 1 ||
    logical_nodes < 3 ||
    logical_depth < 2 ||
    fields < 0 ||
    name_bytes < 0 {
    return None
  }
  let nodes = logical_nodes - 2
  let depth = logical_depth - 1
  let n = nodes.to_int64()
  let d = depth.to_int64() + 1L
  let edges = n - 1L
  let f = fields.to_int64()
  // Independent maxima for parser Arrays and Objects are intentional. Each
  // can be bounded by the original node count without guessing value types.
  // Fields <=edges; key lexemes add <=edges to the parser node envelope.
  if 2L * n - 1L > 2147483647L || depth > nodes {
    return None
  }
  let facts : ClosedValuesLexicalFacts = {
    input_bytes: logical_bytes,
    node_upper: (2L * n - 1L).to_int(),
    arrays: nodes,
    objects: nodes - 1,
    fields_upper: nodes - 1,
    quoted_tokens: (2L * n - 1L).to_int(),
    quoted_utf16_units: logical_bytes,
    longest_quoted_utf16: logical_bytes,
    longest_atom_utf16: 25,
    depth_upper: depth,
  }
  let source = closed_values_source_inventories(facts)
  // All containers share one node envelope; treating every non-root node as
  // an Object also bounds all canonical field tuples and duplicate-key maps.
  guard compilation_canonical_layout({
      nodes,
      arrays: 1,
      objects: nodes - 1,
      fields: nodes - 1,
      depth,
      largest_object: nodes - 1,
    })
    is Some(canonical) else {
    return None
  }
  let strings : @execution.PreparationRepresentationUnits = {
    record_headers: 2L * n - 1L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: logical_bytes.to_int64(),
    owned_wire_bytes: 0L,
  }
  let snapshot : @execution.PreparationRepresentationUnits = {
    record_headers: 1L,
    reference_slots: 5L,
    scalar_words: 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let retention = if sealed_replay {
    sealed_snapshot_descriptor_layout(f)
  } else {
    @execution.compose_preparation_representation([
      canonical.tree,
      strings,
      snapshot,
      closed_values_program_arrays(1L, f, false),
    ])
  }
  guard retention is Some(retained) &&
    closed_values_units_subtract(source.source_retained, strings)
    is Some(private_source) else {
    return None
  }
  // CursorAdmission retains at most three continuation variants per open
  // ancestor. Object key/tuple/sort holdings sum to <=all original edges;
  // parents remain held while a nested child is admitted.
  let live_objects = Int64::min(edges, d)
  let pending = 3L * d
  let admission : @execution.PreparationRepresentationUnits = {
    record_headers: 8L + pending + d + 6L * live_objects + n,
    reference_slots: 9L +
    6L * pending +
    2L * d +
    2L * live_objects +
    4L * n +
    edges,
    scalar_words: 17L + 4L * pending + d + 28L * live_objects + 6L * edges,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let keys = closed_values_program_arrays(
    live_objects + edges,
    2L * edges,
    true,
  )
  let maps = closed_values_program_maps(live_objects, edges, true)
  let frames = closed_values_program_arrays(1L, pending, true)
  // The original stepped cell emitter holds only active ancestry. Two further
  // canonical emitters produce snapshot text and its logical hash. All three
  // are summed, including the Export->Admit transition; no premature credit.
  guard compilation_canonical_emitter_layout(logical_depth) is Some(emitter) &&
    compilation_writer_ancestry_layout(
      logical_nodes,
      logical_depth,
      nodes - 1,
      3,
      2,
      logical_bytes,
    )
    is Some(writers) &&
    scalar_snapshot_name_normalization_layout(name_bytes) is Some(normalization) else {
    return None
  }
  let emit_frames = closed_values_program_arrays(3L, 6L * d + 6L, true)
  // Completed snapshot13/23/21, captured snapshot13/29/35, outer1/2/4,
  // decode/field/contract return carriers6/8/8. Borrowed row/schema owners
  // remain in their existing output reservation; no value copy is hidden here.
  let controls : @execution.PreparationRepresentationUnits = {
    record_headers: 33L,
    reference_slots: 62L,
    scalar_words: 68L,
    owned_utf16_units: logical_bytes.to_int64(),
    owned_wire_bytes: 0L,
  }
  let whole_source = if sealed_replay {
    []
  } else {
    [
      private_source,
      source.source_growth_peak,
      source.indexed_additional,
      source.key_admission_peak,
    ]
  }
  guard @execution.compose_preparation_representation(
      [
        ..whole_source,
        source.parser_ancestry_peak,
        source.decoder_ancestry_peak,
        source.parser_controls_peak,
        source.decoder_controls_peak,
        admission,
        keys,
        maps,
        frames,
        canonical.temporary,
        emitter,
        emitter,
        emitter,
        emit_frames,
        writers,
        normalization,
        controls,
        closed_values_program_arrays(2L + f, 2L * f, true),
      ],
    )
    is Some(temporary) &&
    @execution.preparation_representation_cost(retained) is Some(_) &&
    @execution.preparation_representation_cost(temporary) is Some(_) else {
    return None
  }
  Some({ retained, temporary, })
}

///|
/// Price the original recursive Result snapshot for either Local owner.
/// The occurrence supplies the same admitted schema and name geometry.
pub fn original_recursive_result_snapshot_capacity(
  occurrence : @execution.ManagedResultOccurrence,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int64, Int64)? {
  let schema = @results.port_schema(
    @execution.managed_result_occurrence_port(occurrence),
  )
  guard recursive_snapshot_layout(
      bytes,
      nodes,
      depth,
      @schema.field_count(schema),
      @schema.field_reference_name_bytes(schema),
    )
    is Some(layout) else {
    return None
  }
  snapshot_layout_capacity(layout)
}

///|
fn snapshot_retained_capacity(
  units : @execution.PreparationRepresentationUnits,
) -> Int64? {
  @execution.preparation_representation_cost(units).bind(bytes => {
    @execution.checked_preparation_add_product(bytes, 1L, 96L)
  })
}

///|
fn snapshot_layout_capacity(layout : ScalarSnapshotLayout) -> (Int64, Int64)? {
  guard snapshot_retained_capacity(layout.retained) is Some(retained) &&
    @execution.preparation_representation_cost(layout.temporary)
    is Some(temporary) else {
    return None
  }
  Some((retained, temporary))
}

///|
/// The receipt's logical writer supplies the width-independent node count and
/// the actual wire length. The admitted schema proves each present cell is a
/// JSON leaf. The enclosing relation adds two nodes and one open container to
/// the bare rows. Key strings are extra parser nodes, not logical value nodes.
fn completed_scalar_snapshot_layout(
  schema : @schema.Schema,
  bytes : Int32,
  nodes : Int32,
  rows : Int32,
  depth : Int32,
  sealed_replay~ : Bool = false,
) -> ScalarSnapshotLayout? {
  if bytes < 1 || rows < 0 || depth != (if rows == 0 { 2 } else { 3 }) {
    return None
  }
  let fields = @schema.field_count(schema)
  let name_bytes = @schema.field_reference_name_bytes(schema)
  let cells = nodes.to_int64() - 3L - rows.to_int64()
  let lexical = nodes.to_int64() - 2L + cells
  if name_bytes < 0 ||
    cells < 0L ||
    cells > rows.to_int64() * fields.to_int64() ||
    lexical > 2147483647L {
    return None
  }
  let may_hold_text = if client_local_scalar_schema_width(schema) is Some(_) {
    false
  } else {
    if !client_local_json_leaf_schema(schema) {
      return None
    }
    true
  }
  let quoted_units = if may_hold_text {
    bytes.to_int64()
  } else {
    Int64::min(bytes.to_int64(), rows.to_int64() * name_bytes.to_int64())
  }
  let facts : ClosedValuesLexicalFacts = {
    input_bytes: bytes,
    node_upper: lexical.to_int(),
    objects: rows,
    arrays: 1,
    fields_upper: cells.to_int(),
    quoted_tokens: (if may_hold_text { 2L * cells } else { cells }).to_int(),
    quoted_utf16_units: quoted_units.to_int(),
    longest_quoted_utf16: if may_hold_text {
      bytes
    } else {
      name_bytes
    },
    longest_atom_utf16: 25,
    depth_upper: 2,
  }
  scalar_snapshot_layout_from_facts(fields, name_bytes, facts, sealed_replay~)
}

///|
fn completed_snapshot_capacity_estimate(
  schema : @schema.Schema,
  bytes : Int32,
  nodes : Int32,
  rows : Int32,
  depth : Int32,
  sealed_replay~ : Bool = false,
) -> @counts.CapacityEstimate[(Int64, Int64)]? {
  guard recursive_snapshot_layout(
      bytes,
      nodes,
      depth,
      @schema.field_count(schema),
      @schema.field_reference_name_bytes(schema),
      sealed_replay~,
    ).bind(snapshot_layout_capacity)
    is Some(upper_bound) else {
    return None
  }
  let estimate = match
    completed_scalar_snapshot_layout(
      schema,
      bytes,
      nodes,
      rows,
      depth,
      sealed_replay~,
    ).bind(snapshot_layout_capacity) {
    Some((retained, temporary)) if retained <= upper_bound.0 &&
      temporary <= upper_bound.1 => Some((retained, temporary))
    _ => None
  }
  Some({ upper_bound, estimate, })
}

///|
/// The sealed snapshot retains its descriptor, reopen closures and the copied
/// field array. Result contracts, field strings and the Store remain with
/// their original owners. Reader backings and row material belong to replay.
fn sealed_snapshot_descriptor_layout(
  fields : Int64,
) -> @execution.PreparationRepresentationUnits? {
  let descriptor : @execution.PreparationRepresentationUnits = {
    // Snapshot, seal ref, replay source, reader and replay records, three
    // callbacks, and the accompanying result, option and field carriers.
    record_headers: 16L,
    reference_slots: 32L,
    scalar_words: 20L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  @execution.compose_preparation_representation([
    descriptor,
    closed_values_program_arrays(1L, fields, false),
  ])
}

///|
/// One sealed reader can own a chunk, a partial row backing and the Strings
/// completed in that chunk. Its consumer materializes only the current row.
/// The existing recursive inventory bounds that row even for Array/Struct.
fn sealed_snapshot_replay_workspace(
  schema : @schema.Schema,
  bytes : Int32,
  nodes : Int32,
  rows : Int32,
  depth : Int32,
  row_bytes : Int32,
  chunk_bytes : Int32,
) -> Int64? {
  guard bytes >= 2 &&
    nodes >= 3 &&
    rows >= 0 &&
    depth >= 2 &&
    row_bytes > 0 &&
    chunk_bytes > 0 else {
    return None
  }
  let row = Int32::min(row_bytes, bytes)
  let chunk = Int32::min(chunk_bytes, bytes)
  // A complete row needs at least "{}" and a separator, except for a row
  // crossing the chunk boundary. That row is also covered by the partial
  // backing. Count both old/new pending Array backing during append growth.
  let pending = Int32::min(rows, chunk / 3 + 2).to_int64()
  let frame : @execution.PreparationRepresentationUnits = {
    record_headers: 24L + pending,
    reference_slots: 64L + 3L * pending,
    scalar_words: 64L,
    owned_utf16_units: chunk.to_int64() + 3L * row.to_int64(),
    owned_wire_bytes: 2L * chunk.to_int64() + row.to_int64(),
  }
  guard @execution.preparation_representation_cost(frame) is Some(frame_cost) else {
    return None
  }
  if rows == 0 {
    return Some(frame_cost)
  }
  // Each value consumes at least one encoded byte. Allow the three outer
  // logical wrapper nodes in addition to the largest row's payload bound.
  let row_nodes = Int64::min(nodes.to_int64(), row.to_int64() + 3L).to_int()
  guard recursive_snapshot_layout(
      row,
      row_nodes,
      Int32::min(depth, row_nodes - 1),
      @schema.field_count(schema),
      @schema.field_reference_name_bytes(schema),
    ).bind(snapshot_layout_capacity)
    is Some((material, scratch)) &&
    @execution.checked_preparation_add_product(frame_cost, material, 1L)
    is Some(window) else {
    return None
  }
  @execution.checked_preparation_add_product(window, scratch, 1L)
}
