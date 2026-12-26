///|
// Named Describe and Catalog recovery retain three metadata families
// (original sync, observation and resource projection). Two independent
// sets of decoded strings can overlap, one for the prior plan and one for
// the current observation. Each family internally borrows its own strings.
// The caller adds the separate listing, binding or raw response it keeps.
fn sf_read_metadata_construction_inventory(
  fields : Int64,
  references : Int64,
  bytes : Int64,
  observation : Int32,
  encoded_units : Int64,
) -> @execution.PreparationRepresentationUnits? {
  @execution.preparation_layout_units(
    [
      // ResourceMetadata and FieldMetadata with optional controls.
      Records(3L, headers=2L, references=4L, words=5L),
      Records(fields, headers=3L * 5L, references=3L * 8L, words=3L * 17L),
      ReferenceArrays(1L, arrays=3L, items=0L),
      ReferenceArrays(fields, arrays=3L, items=3L),
      ReferenceArrays(references, arrays=0L, items=3L),
      Maps(1L, maps=1L, entries=0L),
      Maps(fields, maps=0L, entries=1L),
      // JSON key, digest and binding headers plus referenceTo item strings.
      Records(1L, headers=64L, references=0L, words=0L),
      Records(fields, headers=6L, references=0L, words=0L),
      Records(references, headers=2L, references=0L, words=0L),
    ],
    [
      OwnedText(bytes, copies=2L),
      OwnedText(observation.to_int64(), copies=3L),
      OwnedText(encoded_units, copies=1L),
      // Observation, resource, response and run identifiers.
      OwnedText(71L, copies=8L),
    ],
  )
}

///|

///|
fn sf_read_observation_construction_inventory(
  limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_nodes~ : Int32? = None,
) -> @execution.PreparationExecutionInventory? {
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_fields < 1 ||
    limits.max_name_units < 1 ||
    max_observation_bytes < 1 ||
    binding_units < 0 ||
    resource_units < 1 {
    return None
  }
  guard @admitted.canonical_base64_wire_length(limits.max_bytes)
    is Some(encoded_units) else {
    return None
  }
  let bytes = limits.max_bytes.to_int64()
  let nodes = Int32::min(limits.max_bytes, limits.max_nodes).to_int64()
  // A completed field includes at least {"name":"a","type":"x"}; one
  // current failed field can allocate before that complete-prefix proof.
  let fields = Int32::min(limits.max_fields, limits.max_bytes / 23 + 1).to_int64()
  // Every retained referenceTo item spent a distinct original JSON node.
  // Copies borrow each String, never F independently full max_fields lists.
  guard @execution.checked_preparation_add_product(
      0L,
      fields,
      limits.max_fields.to_int64(),
    )
    is Some(reference_bound) else {
    return None
  }
  let references = Int64::min(nodes, reference_bound)
  // Binding(13), SiteCatalog(1), CatalogSync(5), Listing(4), selected entry(4),
  // two Described alternatives(1 each), CatalogObservation(6), result/evidence
  // (7+9), JS recovered binding/entry/root objects(13+4+6), and ten original
  // vector/Option/tuple carriers coexist with the current metadata family.
  guard @shape.collection_layout_extent([
      Records(1L, headers=24L, references=96L, words=32L),
      ReferenceArrays(1L, arrays=10L, items=16L),
      ScalarArrays(1L, arrays=1L, items=1L),
      Maps(1L, maps=2L, entries=2L),
    ])
    is Some(carriers) else {
    return None
  }
  // Fixed keys/version, use CID, digest/null and decimal generation spelling
  // fit within 1024 units. All other emitted Strings are these original
  // binding/name quantities, with the existing JSON writer's <=6 escaping.
  guard sf_observation_writer_bound(
      max_observation_bytes, binding_units, resource_units,
    )
    is Some(observation) &&
    sf_read_metadata_construction_inventory(
      fields, references, bytes, observation, encoded_units,
    )
    is Some(metadata) &&
    @execution.preparation_json_writer_units(observation, 25, 4) is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(digest) &&
    @execution.scale_preparation_units(digest, 3L) is Some(digests) &&
    @execution.preparation_indexed_json_bytes_units(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
      source_nodes~,
    )
    is Some(parse) else {
    return None
  }
  let child = @decode.indexed_child_construction_extent()
  // project_field's bounded scalar/lookup/result family is sequential per
  // field. Co-count 32 original indexed-child constructors, current reference
  // list growth, typed failure/span/path and per-resource sorting controls.
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=64L, references=96L, words=96L),
        Instances(1L, child, copies=32L),
        ReferenceArrays(1L, arrays=8L, items=16L),
        ReferenceArrays(nodes, arrays=0L, items=1L),
        ReferenceArrays(fields, arrays=0L, items=2L),
        ScalarArrays(1L, arrays=1L, items=1L),
        ScalarArrays(limits.max_depth.to_int64(), arrays=0L, items=1L),
        Maps(1L, maps=1L, entries=0L),
        Maps(fields, maps=0L, entries=1L),
      ],
      [
        // Recovery decodes the evidence while observation hashing owns
        // an independent UTF-8 buffer alongside the raw response.
        OwnedText(71L, copies=4L),
        OwnedWire(bytes, copies=1L),
        OwnedWire(observation.to_int64(), copies=1L),
      ],
    )
    is Some(projection) &&
    @execution.compose_preparation_representation([
      metadata,
      @execution.preparation_collection_units(carriers),
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([
      parse, projection, writer, digests,
    ])
    is Some(workspace) else {
    return None
  }
  Some({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
// Inventory-only upper member of this connector's closed scalar domain.
// The current 0.1 Decimal owner admits P<=38; the endpoint is checked in the
// independent vectors. This immutable builtin is NOT a Program/Parameter
// contract, admission, value issuer or replacement for any original query
// column Contract. Only its existing constructor inventory is consumed here.
let sf_read_value_inventory_contract : @contract.Contract = @contract.decimal_contract(
  38,
  0,
  nullable=false,
).unwrap()

///|
fn sf_read_query_construction_inventory(
  limits : @catalog.QueryPageLimits,
  columns : Int32,
  pages : Int32,
  api_units : Int32,
  soql_units : Int32,
  source_nodes~ : Int32? = None,
  value_nodes~ : Int32? = None,
) -> @execution.PreparationExecutionInventory? {
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_rows < 1 ||
    limits.max_locator_units < 1 ||
    columns < 1 ||
    pages < 1 ||
    api_units < 1 ||
    soql_units < 1 ||
    limits.max_nodes == 2147483647 {
    return None
  }
  let parser_nodes = Int32::max(
    1,
    Int32::min(limits.max_nodes, source_nodes.unwrap_or(limits.max_nodes)),
  )
  let limits = {
    ..limits,
    max_nodes: Int32::max(
      1,
      Int32::min(limits.max_nodes, value_nodes.unwrap_or(limits.max_nodes)),
    ),
  }
  let n = limits.max_nodes.to_int64()
  let width = columns.to_int64()
  let rows = limits.max_rows.to_int64()
  let (component_fields, names) = @catalog.address_component_role_bounds()
  let decimal_text_units = match sf_read_value_inventory_contract.shape {
    @contract.Decimal(precision~, ..) => precision + 3
    _ => return None
  }
  // Treat the admitted row/cell forest as one virtual Object root. Its N
  // field edges dominate Array edge storage without constructing that root.
  // A real compound has >=2 scalar children, so <=N/3 compound Objects exist.
  // Empty Arrays may consume the other nodes. In the same Value owner's affine
  // families, extrema are all scalar leaves, maximal compounds+scalar leaves,
  // and maximal compounds+empty Arrays. Take their coordinate maxima, not the
  // sum of three separately full Value phases or two copies of the node bound.
  let geometry : @decode.SubtreeConstructionGeometry = {
    nodes: limits.max_nodes + 1,
    arrays: 0,
    array_items: 0,
    objects: 1,
    fields: limits.max_nodes,
    texts: limits.max_nodes,
    max_object_fields: limits.max_nodes,
    max_key_utf16: names,
    max_text_utf16: Int32::max(limits.max_bytes, decimal_text_units),
    total_utf16: limits.max_bytes.to_int64() +
    n * (names.to_int64() + decimal_text_units.to_int64()),
    work: 0L,
  }
  let object_bound = limits.max_nodes / 3
  let phases = []
  for
    g in [
      geometry,
      {
        ..geometry,
        objects: object_bound + 1,
        texts: limits.max_nodes - object_bound,
      },
      {
        ..geometry,
        objects: object_bound + 1,
        arrays: limits.max_nodes - object_bound,
        texts: 0,
      },
    ] {
    guard @admitted.contract_value_phase_construction_inventory(
        sf_read_value_inventory_contract,
        g,
        limits.max_depth.to_int64(),
        limits.max_depth,
      )
      is Some(phase) else {
      return None
    }
    phases.push(phase)
  }
  // All returned cells coexist, but admit_query_cell runs serially. Its
  // converted input is one scalar, one multipicklist Array of Strings, or one
  // compound Object containing <=the original role-table scalar children.
  // Do not retain a page-sized Object traversal for every constructed cell.
  let current_geometries : Array[@decode.SubtreeConstructionGeometry] = [
    {
      nodes: 1,
      arrays: 0,
      array_items: 0,
      objects: 0,
      fields: 0,
      texts: 1,
      max_object_fields: 0,
      max_key_utf16: 0,
      max_text_utf16: Int32::max(limits.max_bytes, decimal_text_units),
      total_utf16: Int32::max(limits.max_bytes, decimal_text_units).to_int64(),
      work: 0L,
    },
    {
      nodes: limits.max_nodes,
      arrays: 1,
      array_items: limits.max_nodes - 1,
      objects: 0,
      fields: 0,
      texts: limits.max_nodes - 1,
      max_object_fields: 0,
      max_key_utf16: 0,
      max_text_utf16: limits.max_bytes,
      total_utf16: limits.max_bytes.to_int64(),
      work: 0L,
    },
    {
      nodes: component_fields + 1,
      arrays: 0,
      array_items: 0,
      objects: 1,
      fields: component_fields,
      texts: component_fields,
      max_object_fields: component_fields,
      max_key_utf16: names,
      max_text_utf16: Int32::max(limits.max_bytes, decimal_text_units),
      total_utf16: limits.max_bytes.to_int64() +
      component_fields.to_int64() * (names + decimal_text_units).to_int64(),
      work: 0L,
    },
  ]
  let current_values = []
  for index, current in current_geometries {
    let original = if index == 1 {
      // The original multipicklist conversion admits String items, never
      // Decimal coefficients. Its real Array traversal may reach max_nodes.
      @contract.array_contract(
        @contract.primitive(@contract.StringType, nullable=false),
        nullable=false,
      ).unwrap()
    } else {
      sf_read_value_inventory_contract
    }
    guard @admitted.contract_value_phase_construction_inventory(
        original,
        current,
        limits.max_depth.to_int64(),
        Int32::min(2, limits.max_depth),
      )
      is Some(phase) else {
      return None
    }
    current_values.push(phase)
  }
  guard @execution.preparation_value_storage(
      phases,
      current_values,
      normalization=phases[0].normalization,
    )
    is Some(values) else {
    return None
  }
  guard @execution.preparation_json_input_units(
      limits.max_bytes,
      parser_nodes,
      limits.max_depth,
      PreservingAdmission,
    )
    is Some(parsed) &&
    @execution.preparation_admission_units(
      limits.max_nodes,
      Int32::min(component_fields, limits.max_nodes),
      1,
      1,
      Int32::min(2, limits.max_depth),
    )
    is Some(converted_index) &&
    @contract.object_construction_inventory(component_fields, names)
    is Some(object) else {
    return None
  }
  let path_units = 64L + api_units.to_int64() + 3L * soql_units.to_int64()
  // QueryPage's checked roots/cells and names arrays, the native pending page,
  // rows/columns returned by query_page_values, and shared typed-consumption
  // argument/charge carriers. All page rows exist before total-row refusal;
  // never replace max_rows by the smaller successful capture row bound.
  guard @execution.checked_preparation_add_product(0L, rows, width)
    is Some(cells) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=24L, references=48L, words=32L),
        Records(n, headers=4L, references=8L, words=4L),
        Records(rows, headers=4L, references=4L, words=4L),
        ReferenceArrays(1L, arrays=8L, items=0L),
        ReferenceArrays(rows, arrays=3L, items=0L),
        ReferenceArrays(width, arrays=0L, items=4L),
        ReferenceArrays(rows, arrays=0L, items=2L),
        ReferenceArrays(cells, arrays=0L, items=3L),
        Records(1L, headers=8L, references=0L, words=0L),
      ],
      [
        // Current decimal text, split multipicklist and canonical date output
        // coexist with the converted cell. The original spans remain borrowed.
        OwnedText(object.scratch_utf16_units, copies=1L),
        OwnedText(limits.max_bytes.to_int64(), copies=4L),
        OwnedText(path_units, copies=2L),
        OwnedText(128L, copies=1L),
      ],
    )
    is Some(converted) &&
    @execution.preparation_layout_units(
      [
        // ReadProjection(12), QueryRead(10), both native page limits(5+8),
        // plan/contract/component/name arrays, query-result/page evidence and
        // original protocol/current/transport/consume callbacks. Each selected
        // compound has <=10 original components; their FieldMetadata is borrowed.
        Records(1L, headers=40L, references=128L, words=64L),
        Records(width, headers=12L, references=28L, words=4L),
        Records(pages.to_int64(), headers=3L, references=6L, words=4L),
        ReferenceArrays(1L, arrays=12L, items=0L),
        ReferenceArrays(width, arrays=4L, items=16L),
        ReferenceArrays(pages.to_int64(), arrays=0L, items=2L),
        Maps(1L, maps=2L, entries=0L),
        Maps(width, maps=1L, entries=12L),
        Instances(width, object.retained, copies=1L),
        Records(1L, headers=4L, references=0L, words=0L),
        Records(pages.to_int64(), headers=1L, references=0L, words=0L),
        // Per possible component: primitive Text/Decimal Contract and its
        // original Some plus the caller's (role,Contract) input tuple. The
        // object assembler's fields/sort/NFC remain with its original owner.
        Instances(
          component_fields.to_int64(),
          { record_headers: 5L, reference_slots: 9L, scalar_words: 5L, },
          copies=width,
        ),
      ],
      [
        OwnedText(path_units, copies=1L),
        OwnedText(limits.max_locator_units.to_int64(), copies=pages.to_int64()),
        OwnedText(2L * 71L, copies=pages.to_int64()),
      ],
      base=values.retained,
    )
    is Some(retained) &&
    @execution.compose_preparation_representation([
      parsed,
      converted,
      converted_index,
      values.workspace,
      @execution.preparation_collection_units(object.scratch),
    ])
    is Some(workspace) else {
    return None
  }
  Some({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Closed native Describe/recovery/query constructor envelope for the existing
/// installed Source. Original profile/limits supply these DATA bounds before
/// callbacks. No Source initialization, declaration/Environment regeneration,
/// permission, Ledger or replacement checked Contract is supplied here.
pub fn native_read_construction_capacity(
  describe : @catalog.DescribeLimits,
  query : @catalog.QueryPageLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  columns : Int32,
  pages : Int32,
  api_units : Int32,
  soql_units : Int32,
  query_geometry~ : @source.JsonSourceGeometry? = None,
  describe_geometry~ : @source.JsonSourceGeometry? = None,
  value_nodes~ : Int32? = None,
) -> @execution.ExecutionCapacity? {
  guard sf_read_observation_construction_inventory(
      describe,
      max_observation_bytes,
      binding_units,
      resource_units,
      // Only this parser/index workspace follows the same original body.
      // Retained prior/current metadata and failed prefixes keep the full
      // existing Describe limits; the reader's monotonic quote covers both.
      source_nodes=describe_geometry.map(geometry => geometry.node_upper),
    )
    is Some(metadata) &&
    sf_read_query_construction_inventory(
      query,
      columns,
      pages,
      api_units,
      soql_units,
      source_nodes=query_geometry.map(geometry => geometry.node_upper),
      value_nodes~,
    )
    is Some(query) &&
    @execution.compose_preparation_representation([
      metadata.retained,
      query.retained,
    ])
    is Some(retained) else {
    return None
  }
  // A current query body can exist only after both metadata consumers
  // completed. Their results coexist, but their parsing workspace is gone.
  @execution.preparation_phase_capacity(
    retained,
    [[metadata.workspace], [query.workspace]],
    completed=if query_geometry is Some(_) { 1 } else { 0 },
  )
}

///|
/// The existing named Describe constructor, including its retained evidence,
/// normalizing parser, native metadata, binding projection and recovery peak.
/// An Effect metadata occurrence consumes these SAME Owner quantities; this
/// supplies neither HTTP/secret backing nor a Run, read decision or grant.
pub fn named_describe_construction_capacity(
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_geometry~ : @source.JsonSourceGeometry? = None,
) -> @execution.ExecutionCapacity? {
  guard sf_read_observation_construction_inventory(
      describe,
      max_observation_bytes,
      binding_units,
      resource_units,
      source_nodes=source_geometry.map(geometry => geometry.node_upper),
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_execution_capacity(inventory)
}

///|
/// Lexical geometry of this original received body only. Its caller funds the
/// decoded Source String and fixed preflight controls before entering here.
/// This neither validates Describe grammar nor supplies metadata/authority;
/// a refused preflight leaves the original consumer's full envelope intact.
pub fn named_describe_response_geometry(
  body : Bytes,
  limits : @catalog.DescribeLimits,
) -> @source.JsonSourceGeometry? {
  if body.length() > limits.max_bytes {
    return None
  }
  let text = @utf8.decode(body[:], ignore_bom=false) catch { _ => return None }
  let preflight = match
    @source.start_json_source_preflight(text, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  defer @source.cancel_json_source_preflight(preflight)
  for tick = 0 {
    match @source.advance_json_source_preflight(preflight, 4096) {
      Ok(JsonSourceContinue(..)) => continue tick + 1
      Ok(JsonSourceReady(geometry, ..)) => break Some(geometry)
      _ => break None
    }
  }
}

///|
// Pre-entry backing for that exact Source decode and lexical scan. The later
// Describe parser reuses this workspace sequentially; no grammar tree or
// metadata family is allocated by this fixed-control prelude.
fn sf_read_describe_preflight_capacity(
  max_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @execution.json_source_preflight_capacity(max_bytes)
}

///|
/// Fixed observation keys, version, digest slots and decimal generation.
/// The binding and selected resource are independently escaped JSON text.
fn sf_observation_writer_bound(
  maximum : Int32,
  binding_units : Int32,
  resource_units : Int32,
) -> Int32? {
  @execution.preparation_writer_bound(maximum, [(1024L, 1L)], escaped_utf16=[
    (binding_units.to_int64(), 1L),
    (resource_units.to_int64(), 1L),
  ])
}
