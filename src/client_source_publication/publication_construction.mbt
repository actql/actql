///|
// Root cursor and transient member indexes are live across Catalog phases.
// These quantities go into execution only. The original callback continues
// to hold each adopted Catalog increment for the lifetime of the Read.
priv struct PublicationConstruction {
  reserve : @program_check.SourceCatalogFunding
  mut live : @check_environment.RegistryConstructionExtent
}

///|
let publication_no_extent : @check_environment.RegistryConstructionExtent = {
  record_headers: 0L,
  reference_slots: 0L,
  scalar_words: 0L,
  owned_utf16_units: 0L,
  owned_wire_bytes: 0L,
}

///|
// Original admission, funding/reader alternatives and binder continuations.
// This excludes the Source parser, index tree and per-section collections.
let publication_scope_extent : @check_environment.RegistryConstructionExtent = {
  ..publication_no_extent,
  record_headers: 32L,
  reference_slots: 48L,
  scalar_words: 32L,
}

///|
let publication_preflight_extent : @check_environment.RegistryConstructionExtent = {
  let source = @source.json_source_preflight_control_extent()
  {
    ..publication_no_extent,
    record_headers: source.record_headers,
    reference_slots: source.reference_slots,
    scalar_words: source.scalar_words,
  }
}

///|
let publication_entry_extent : @check_environment.RegistryConstructionExtent = add_publication_extent(
  publication_scope_extent, publication_preflight_extent,
)

///|
// Each argument comes from the same bounded publication and Environment.
// The sum of the live root, two member indexes and one phase fits Int64.
fn add_publication_extent(
  a : @check_environment.RegistryConstructionExtent,
  b : @check_environment.RegistryConstructionExtent,
) -> @check_environment.RegistryConstructionExtent {
  {
    record_headers: a.record_headers + b.record_headers,
    reference_slots: a.reference_slots + b.reference_slots,
    scalar_words: a.scalar_words + b.scalar_words,
    owned_utf16_units: a.owned_utf16_units + b.owned_utf16_units,
    owned_wire_bytes: a.owned_wire_bytes + b.owned_wire_bytes,
  }
}

///|
fn PublicationConstruction::require(
  self : Self,
  next : @check_environment.RegistryConstructionExtent,
  retained? : @check_environment.RegistryConstructionExtent = publication_no_extent,
) -> Unit raise PublicationStop {
  if !(self.reserve)(retained, add_publication_extent(self.live, next)) {
    raise PublicationStop(Limit)
  }
}

///|
// The fixed emitter list and its three field pairs, the width tuple, writer
// continuation and typed refusal. Request traversal is separately priced.
let publication_input_controls : @check_environment.RegistryConstructionExtent = {
  ..publication_no_extent,
  record_headers: 16L,
  reference_slots: 24L,
  scalar_words: 16L,
}

///|
fn publication_collection_extent(
  value : @shape.CollectionConstructionExtent,
) -> @check_environment.RegistryConstructionExtent {
  {
    ..publication_no_extent,
    record_headers: value.record_headers,
    reference_slots: value.reference_slots,
    scalar_words: value.scalar_words,
  }
}

///|
fn parse_publication_relation_path(
  name : String,
  construction : PublicationConstruction?,
) -> Array[@query_syntax.NamePart] raise PublicationStop {
  let limits : @query_syntax.LexicalLimits = {
    max_source_bytes: 1024,
    max_tokens: 256,
    max_literal_bytes: 1024,
    max_work: 16384,
  }
  if construction is Some(scope) {
    let quote = @query_syntax.relation_path_construction(name, limits).unwrap_or_else(() => {
        raise PublicationStop(Limit)
      },
    )
    scope.require(
      {
        ..publication_collection_extent(quote.execution),
        owned_utf16_units: quote.execution_utf16_units,
        owned_wire_bytes: quote.execution_wire_bytes,
      },
      retained={
        ..publication_collection_extent(quote.retained),
        owned_utf16_units: quote.retained_utf16_units,
      },
    )
  }
  @query_syntax.parse_relation_path(name, limits).unwrap_or_else(() => {
    raise PublicationStop(Publication)
  })
}

///|
fn PublicationConstruction::prepare_alias_schema(
  self : Self,
  root : @decode.Cursor,
  count : Int,
) -> Unit raise PublicationStop {
  self.require(@check_environment.relation_schema_fields_inspection_extent())
  guard @check_environment.relation_schema_fields_construction(root)
    is Some((held, peak)) else {
    raise PublicationStop(Limit)
  }
  // object_field_names returns one Array of original key references. That
  // exact array survives the reader and is borrowed by the final Input.
  let fields = publication_reference_array(count.to_int64())
  self.require(
    add_publication_extent(peak, fields),
    retained=add_publication_extent(held, fields),
  )
}

///|
fn publication_reference_array(
  items : Int64,
) -> @check_environment.RegistryConstructionExtent {
  publication_collection_extent(
    @shape.collection_construction_extent({
      records: 0L,
      record_references: 0L,
      record_words: 0L,
      reference_arrays: 1L,
      reference_items: items,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    }).unwrap(),
  )
}

///|
fn PublicationConstruction::prepare_alias_collection(
  self : Self,
  count : Int,
) -> Unit raise PublicationStop {
  let n = count.to_int64()
  let array = publication_reference_array(n)
  // The original schema pair, Input, Captured variant, shared per-alias
  // "source_N" and empty graph bindings are retained. Source paths, fields
  // and captured Cursors have their own quotes.
  let empty = publication_reference_array(0L)
  let retained = add_publication_extent(array, {
    ..publication_no_extent,
    record_headers: (4L + empty.record_headers) * n,
    reference_slots: (8L + empty.reference_slots) * n,
    scalar_words: (1L + empty.scalar_words) * n,
    owned_utf16_units: 11L * n,
  })
  // One PublishedAlias and its Relation variant per member accompany
  // both output arrays until the final binder returns. Original refs borrow.
  let temporary = add_publication_extent(array, {
    ..publication_no_extent,
    record_headers: 2L * n,
    reference_slots: 5L * n,
  })
  self.require(add_publication_extent(retained, temporary), retained~)
  self.live = add_publication_extent(self.live, temporary)
}

///|
fn PublicationConstruction::prepare_alias_context(
  self : Self,
  count : Int,
) -> Unit raise PublicationStop {
  let array = publication_reference_array(count.to_int64())
  let retained = add_publication_extent(array, {
    ..publication_no_extent,
    record_headers: 4L,
    reference_slots: 28L,
    scalar_words: 6L,
  })
  // bind_query_context creates one output Input array and validates one
  // temporary filter at a time. Names/schema fields are unqualified and
  // borrowed; the fixed lookup/cursor/Result frames are the binder scratch.
  let peak = add_publication_extent(
    retained,
    add_publication_extent(array, {
      ..publication_no_extent,
      record_headers: 36L,
      reference_slots: 49L,
      scalar_words: 38L,
    }),
  )
  self.require(peak, retained~)
}

///|
fn publication_input_emitter_extent(
  nodes : Int,
) -> @check_environment.RegistryConstructionExtent? {
  if nodes == 0 {
    return Some(publication_input_controls)
  }
  @stage_syntax.admitted_source_emission_construction_extent(nodes).map(emitter => {
    ..publication_input_controls,
    record_headers: emitter.record_headers +
    publication_input_controls.record_headers,
    reference_slots: emitter.reference_slots +
    publication_input_controls.reference_slots,
    scalar_words: emitter.scalar_words + publication_input_controls.scalar_words,
  })
}

///|
fn publication_input_measure_extent(
  nodes : Int,
  emitter : @check_environment.RegistryConstructionExtent,
) -> @check_environment.RegistryConstructionExtent? {
  @encode.measuring_writer_construction_extent(
    Int::min(16384, nodes + 4),
    Int::min(32, nodes + 1),
  ).map(writer => {
    add_publication_extent(emitter, {
      ..publication_no_extent,
      record_headers: writer.record_headers,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
    })
  })
}

///|
fn publication_input_writer_extent(
  bytes : Int,
  nodes : Int,
  depth : Int,
  emitter : @check_environment.RegistryConstructionExtent,
) -> @check_environment.RegistryConstructionExtent? {
  @encode.text_writer_construction_inventory(bytes, nodes, depth).map(writer => {
    add_publication_extent(emitter, {
      ..publication_no_extent,
      record_headers: writer.record_headers,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units,
    })
  })
}

///|
fn publication_source_extent(
  v : @source.JsonConstructionExtent,
) -> @check_environment.RegistryConstructionExtent {
  {
    ..publication_no_extent,
    record_headers: v.record_headers,
    reference_slots: v.reference_slots,
    scalar_words: v.scalar_words,
    owned_utf16_units: v.owned_utf16_units,
  }
}

///|
fn publication_index_extent(
  v : @decode.AdmissionConstructionUnits,
) -> @check_environment.RegistryConstructionExtent {
  {
    ..publication_no_extent,
    record_headers: v.record_headers,
    reference_slots: v.reference_slots,
    scalar_words: v.scalar_words,
  }
}

///|
priv struct PublicationRootQuote {
  grammar : @check_environment.RegistryConstructionExtent
  decoder : @check_environment.RegistryConstructionExtent
  returned : @check_environment.RegistryConstructionExtent
}

///|
fn publication_root_quote(
  geometry : @source.JsonSourceGeometry,
  limits : @source.ParseLimits,
) -> PublicationRootQuote? {
  let nodes = Int::max(1, Int::min(geometry.node_upper, limits.max_nodes))
  let depth = Int::max(1, Int::min(geometry.depth_upper, limits.max_depth))
  let fields = Int::min(geometry.fields, nodes - 1)
  let objects = Int::min(geometry.objects, nodes)
  let arrays = Int::min(geometry.arrays, nodes - objects)
  let spelling = geometry.quoted_raw_utf16_units.to_int64()
  // The decoder borrows original Strings/Spans. Normalized keys can expand;
  // numeric values are scalars and no JSON transport buffer survives.
  guard @canonical.nfc_lf_retained_output_units(spelling) is Some(keys) &&
    @source.json_source_geometry_construction_extent(geometry, nodes, depth)
    is Some(grammar) &&
    @source.json_tree_retained_construction_extent(
      nodes,
      fields,
      objects,
      arrays,
      spelling + keys,
    )
    is Some(tree) &&
    @source.json_index_borrowed_construction_extent(
      nodes,
      fields,
      spelling + keys,
      keep_spans=true,
      string_nodes=Some(
        Int::min(nodes, Int::max(0, geometry.quoted_tokens - geometry.fields)),
      ),
    )
    is Some(borrowed) &&
    @decode.admission_construction_inventory(
      nodes, fields, objects, arrays, depth,
    )
    is Some(index) else {
    return None
  }
  let indexed = publication_index_extent(index.indexed)
  let decoder = add_publication_extent(
    add_publication_extent(publication_source_extent(tree), indexed),
    add_publication_extent(
      publication_index_extent(index.keys),
      add_publication_extent(
        publication_index_extent(index.ancestry),
        publication_index_extent(index.controls),
      ),
    ),
  )
  Some({
    grammar: publication_source_extent(grammar),
    decoder,
    returned: add_publication_extent(
      publication_source_extent(borrowed),
      indexed,
    ),
  })
}

///|
fn publication_root_validation_extent(
  root : @decode.Cursor,
) -> @check_environment.RegistryConstructionExtent? {
  guard @decode.closed_object_construction_extent(root, 6, 0) is Some(closed) else {
    return None
  }
  Some({
    ..publication_no_extent,
    record_headers: closed.record_headers,
    reference_slots: closed.reference_slots,
    scalar_words: closed.scalar_words,
  })
}

///|
fn publication_members_extent(
  count : Int,
) -> @check_environment.RegistryConstructionExtent? {
  guard @shape.map_construction_extent(1L, count.to_int64()) is Some(map) else {
    return None
  }
  Some({
    ..publication_no_extent,
    record_headers: map.record_headers,
    reference_slots: map.reference_slots,
    scalar_words: map.scalar_words,
  })
}
