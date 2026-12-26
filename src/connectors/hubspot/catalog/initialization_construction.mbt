///|
// Shared native PropertyMetadata/option projection. Source initialization and
// an already-authorized metadata recheck build the same Catalog family; a row
// ValueNode limit or row-wire writer does not describe this constructor.
fn property_projection_construction_extent(
  n : Int32,
  f : Int32,
  object_fields? : Int32,
) -> @shape.CollectionConstructionExtent? {
  let object_fields = object_fields.unwrap_or(n)
  if n < 1 || f < 0 || f > n || object_fields < 0 {
    return None
  }
  let child = @decode.indexed_child_construction_extent()
  @shape.collection_layout_extent([
    // PropertyMetadata1H6R; scalar text/flag/Presence/Some/Result families
    // <=32H40R32W per property. Each option owns view/lookup/text outcomes
    // <=8H10R8W. Counts co-cover malformed prefixes and modificationMetadata.
    // open_object copies every field into its view Map, including unknown
    // scalar fields. Object count bounds wrapper occurrences, not Map width.
    // All opened-object fields plus per-option seen entries (each option is
    // an object) and the property-name inventories. With byte-only n this is
    // exactly the existing 2*n+2*f envelope.
    Records(1L, headers=16L, references=24L, words=16L),
    Records(f.to_int64(), headers=33L, references=46L, words=32L),
    Records(n.to_int64(), headers=8L, references=10L, words=8L),
    Instances(f.to_int64(), child, copies=10L),
    Instances(n.to_int64(), child, copies=3L),
    Instances(1L, child, copies=4L),
    ReferenceArrays(1L, arrays=3L, items=0L),
    ReferenceArrays(f.to_int64(), arrays=1L, items=3L),
    ReferenceArrays(n.to_int64(), arrays=0L, items=1L),
    Maps(1L, maps=2L, entries=0L),
    Maps(f.to_int64(), maps=3L, entries=2L),
    Maps(n.to_int64(), maps=1L, entries=1L),
    Maps(object_fields.to_int64(), maps=0L, entries=1L),
  ])
}

///|
// One Catalog output model for both Source initialization and Effect metadata.
// Parser/index/sort/schema-writer forests do not escape with these originals.
fn property_catalog_retained_units(
  body_bytes : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  object_bound? : Int32,
) -> @execution.PreparationRepresentationUnits? {
  let full = Int32::min(Int32::max(1, body_bytes), limits.max_nodes)
  // The returned Catalog keeps property records and option String arrays,
  // not arbitrary parsed JSON nodes. Every option/property is an object;
  // include all objects (even unknown ones) as a conservative output bound.
  // Keep the complete original source-text envelope independently below.
  let n = object_bound
    .map(value => Int32::min(full, Int32::max(1, value)))
    .unwrap_or(full)
    .to_int64()
  let f = Int64::min(n, limits.max_properties.to_int64())
  @execution.preparation_layout_units(
    [
      Records(1L, headers=8L, references=16L, words=8L),
      Records(f, headers=4L, references=8L, words=4L),
      Records(n, headers=1L, references=2L, words=0L),
    ],
    [
      OwnedText(body_bytes.to_int64(), copies=1L),
      OwnedText(object_units.to_int64(), copies=1L),
      OwnedText(64L, copies=1L),
    ],
  )
}

///|
/// Account response projection/recheck and its fixed native JSON export. Input
/// Bytes/base64 comparison are included; credential/physical Site are not.
pub fn account_initialization_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  portal_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  if body_bytes < 0 ||
    encoded_units < 0 ||
    portal_units < 0 ||
    max_bytes < 1 ||
    body_bytes > max_bytes ||
    max_nodes < 1 ||
    max_depth < 1 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let n = Int32::min(b, max_nodes)
  guard @execution.preparation_indexed_json_parse_units(b, n, max_depth, false)
    is Some(parsed) &&
    @execution.preparation_layout_units(
      [
        // One account ObjectView/Map, lookup cursor/Options and integer/decimal
        // Results; identity/recheck outcomes, fixed account-or-refusal export.
        // Decimal normalization digit builder and old/new backing; lexeme copy
        // and final canonical coefficient remain separate text units below.
        Records(1L, headers=48L, references=64L, words=48L),
        ReferenceArrays(1L, arrays=8L, items=32L),
        ScalarArrays(1L, arrays=2L, items=32L),
        ScalarArrays(b.to_int64(), arrays=0L, items=3L),
        Maps(1L, maps=4L, entries=8L),
        Maps(n.to_int64(), maps=0L, entries=1L),
      ],
      [
        OwnedText(b.to_int64(), copies=4L),
        OwnedText(encoded_units.to_int64(), copies=1L),
        OwnedText(portal_units.to_int64(), copies=1L),
        OwnedText(256L, copies=1L),
        OwnedWire(body_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(account) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @execution.preparation_json_writer_units(256, 8, 3) is Some(exported) else {
    return None
  }
  @execution.preparation_retained_capacity([parsed, account, exported, hash])
}

///|
/// ProjectProperties + names snapshot + ObjectSchemaWire for ONE original
/// properties body. Aggregate options belong to its input N, not F*N. The
/// native catalog stays in the provider runtime; only its schema DATA crosses
/// to the separately funded common declaration restore. No parse occurs here.
pub fn object_initialization_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_schema_nodes : Int32,
  max_schema_depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard object_initialization_peak_capacity(
      body_bytes, encoded_units, object_units, limits, max_columns, max_name_bytes,
      max_schema_bytes, max_schema_nodes, max_schema_depth,
    )
    is Some((peak, schema_bytes)) else {
    return None
  }
  let n = Int32::min(Int32::max(1, body_bytes), limits.max_nodes).to_int64()
  let f = Int64::min(n, limits.max_properties.to_int64())
  guard property_catalog_retained_units(body_bytes, object_units, limits)
    is Some(catalog) &&
    @execution.preparation_layout_units(
      [
        // Host result/view/Buffer records and copied names escape. The view and
        // array borrow the Catalog names and schema String.
        Records(1L, headers=8L, references=24L, words=8L),
        Records(f, headers=0L, references=1L, words=0L),
      ],
      [
        OwnedText(schema_bytes.to_int64(), copies=1L),
        OwnedText(71L, copies=1L),
        OwnedWire(body_bytes.to_int64(), copies=1L),
      ],
      base=catalog,
    )
    is Some(output) &&
    @execution.preparation_workspace_capacity(output, []) is Some(retained) &&
    @execution.add_execution_capacity(
      retained,
      @execution.project_preparation_capacity(peak, PeakAsWorkspace),
    )
    is Some(result) else {
    return None
  }
  // The existing parent composer holds this complete peak until the original
  // successful-return cut selects retained-only. Failure never spends it.
  Some(result)
}

///|
// Preserve the complete old constructor peak, including malformed prefixes.
// The schema extent is the same already-computed output bound, not another
// parse, copied String or a maximum newly treated as initialized storage.
fn object_initialization_peak_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_schema_nodes : Int32,
  max_schema_depth : Int32,
) -> (@execution.ExecutionCapacity, Int32)? {
  if body_bytes < 0 ||
    encoded_units < 0 ||
    object_units < 0 ||
    limits.max_bytes < 1 ||
    body_bytes > limits.max_bytes ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_properties < 1 ||
    limits.max_name_units < 1 ||
    max_columns < 1 ||
    max_name_bytes < 1 ||
    max_schema_bytes < 1 ||
    max_schema_nodes < 1 ||
    max_schema_depth < 1 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let n = Int32::min(b, limits.max_nodes)
  let f = Int32::min(n, limits.max_properties)
  if f > 1073741822 {
    return None
  }
  // Number's fixed38/10 decimal has five JSON nodes; checkbox emits an array
  // with three-node String item (six total). All other carriers have three.
  let primitive = "{\"nullable\":false,\"type\":\"timestamp\"}"
    .length()
    .to_int64()
  let decimal = "{\"nullable\":true,\"precision\":38,\"scale\":10,\"type\":\"decimal\"}"
    .length()
    .to_int64()
  let array = "{\"items\":{},\"nullable\":true,\"type\":\"array\"}"
    .length()
    .to_int64() -
    2L +
    primitive
  guard @execution.preparation_writer_bound(
      max_schema_bytes,
      [
        (2L + 5L, 1L),
        (primitive, 1L),
        (Int64::max(decimal, array) + 4L, f.to_int64()),
      ],
      escaped_utf16=[(body_bytes.to_int64(), 1L)],
    )
    is Some(sb) &&
    @execution.preparation_writer_bound(max_schema_nodes, [
      (4L, 1L),
      (f.to_int64(), 6L),
    ])
    is Some(sn) else {
    return None
  }
  guard @execution.preparation_indexed_json_parse_units(
      b,
      n,
      limits.max_depth,
      true,
    )
    is Some(parsed) &&
    property_projection_construction_extent(n, f) is Some(metadata) &&
    @contract.object_construction_inventory(
      f + 1,
      Int32::min(b, max_name_bytes),
    )
    is Some(object) &&
    @contract.checked_emission_construction_extent(2 * f + 1) is Some(emission) &&
    @execution.preparation_json_writer_units(sb, sn, max_schema_depth)
    is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @execution.preparation_layout_units(
      [
        // Per selected property: primitive/TextLimits, Decimal or Array+item,
        // property lookup Some/Result and input tuple; alternatives co-counted.
        Records(1L, headers=8L, references=12L, words=8L),
        Records(f.to_int64(), headers=12L, references=20L, words=12L),
        ReferenceArrays(1L, arrays=2L, items=1L),
        ReferenceArrays(f.to_int64(), arrays=0L, items=2L),
        Maps(1L, maps=1L, entries=0L),
        Maps(f.to_int64(), maps=0L, entries=1L),
      ],
      [
        OwnedText(object.scratch_utf16_units, copies=1L),
        OwnedText(encoded_units.to_int64(), copies=1L),
        OwnedText(object_units.to_int64(), copies=1L),
        OwnedText(sb.to_int64(), copies=1L),
        OwnedWire(body_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(contracts) else {
    return None
  }
  @execution.preparation_retained_capacity([
    parsed,
    @execution.preparation_collection_units(metadata),
    @execution.preparation_collection_units(object.retained),
    @execution.preparation_collection_units(object.scratch),
    @execution.preparation_collection_units(emission),
    contracts,
    writer,
    hash,
  ]).map(capacity => (capacity, sb))
}
