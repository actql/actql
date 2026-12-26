///|
/// Checked bounds for a catalog containing named fields. Response geometry
/// further restricts the observed projection without changing these limits.
pub(all) struct CatalogLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_fields : Int32
  max_name_units : Int32
}

///|
fn CatalogLimits::accepts_body(self : CatalogLimits, bytes : Int32) -> Bool {
  bytes >= 0 &&
  bytes <= self.max_bytes &&
  self.max_bytes >= 1 &&
  self.max_nodes >= 1 &&
  self.max_depth >= 1 &&
  self.max_fields >= 1 &&
  self.max_name_units >= 1
}

///|
/// Indexed fields and per-field option lists share the same object bound.
/// The width of copied maps still includes unknown scalar keys.
pub fn option_catalog_projection(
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
    // Each selected field can own option views and modification flags.
    // Unknown keys contribute map entries even for a single wide object.
    // The final map count includes each option's duplicate-name check.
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
pub fn option_catalog_retained(
  body_bytes : Int32,
  object_units : Int32,
  limits : CatalogLimits,
  object_bound? : Int32,
) -> @execution.PreparationRepresentationUnits? {
  if !limits.accepts_body(body_bytes) ||
    object_units < 0 ||
    object_bound.unwrap_or(0) < 0 {
    return None
  }
  let full = Int32::min(Int32::max(1, body_bytes), limits.max_nodes)
  // Every field and option is an object. Unknown objects are included
  // in this bound. The full text is retained independently below.
  let n = object_bound
    .map(value => Int32::min(full, Int32::max(1, value)))
    .unwrap_or(full)
    .to_int64()
  let f = Int64::min(n, limits.max_fields.to_int64())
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
/// Select a schema from a catalog of scalar or multi-valued fields, keeping
/// its original bytes and names until the outer declaration is released.
pub fn option_schema_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  object_units : Int32,
  limits : CatalogLimits,
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_schema_nodes : Int32,
  max_schema_depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard option_schema_peak(
      body_bytes, encoded_units, object_units, limits, max_columns, max_name_bytes,
      max_schema_bytes, max_schema_nodes, max_schema_depth,
    )
    is Some((peak, schema_bytes)) else {
    return None
  }
  let n = Int32::min(Int32::max(1, body_bytes), limits.max_nodes).to_int64()
  let f = Int64::min(n, limits.max_fields.to_int64())
  guard option_catalog_retained(body_bytes, object_units, limits)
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
/// Schema emission and digest work share the indexed document and typed
/// option projection. Return the checked schema size to the final owner.
pub fn option_schema_peak(
  body_bytes : Int32,
  encoded_units : Int32,
  object_units : Int32,
  limits : CatalogLimits,
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_schema_nodes : Int32,
  max_schema_depth : Int32,
) -> (@execution.ExecutionCapacity, Int32)? {
  if !limits.accepts_body(body_bytes) ||
    encoded_units < 0 ||
    object_units < 0 ||
    max_columns < 1 ||
    max_name_bytes < 1 ||
    max_schema_bytes < 1 ||
    max_schema_nodes < 1 ||
    max_schema_depth < 1 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let n = Int32::min(b, limits.max_nodes)
  let f = Int32::min(n, limits.max_fields)
  if f > 1073741822 {
    return None
  }
  // A fixed decimal takes five nodes. A multi-valued field emits an array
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
  guard option_catalog_projection(n, f) is Some(metadata) &&
    codec_object_fields(f + 1, Int32::min(b, max_name_bytes), 2 * f + 1)
    is Some(contract) &&
    @execution.preparation_layout_units(
      [
        // Cover the primitive, decimal and array cases together with the
        // input tuple and field lookup result.
        Records(1L, headers=8L, references=12L, words=8L),
        Records(f.to_int64(), headers=12L, references=20L, words=12L),
        ReferenceArrays(1L, arrays=2L, items=1L),
        ReferenceArrays(f.to_int64(), arrays=0L, items=2L),
        Maps(1L, maps=1L, entries=0L),
        Maps(f.to_int64(), maps=0L, entries=1L),
      ],
      [
        OwnedText(encoded_units.to_int64(), copies=1L),
        OwnedText(object_units.to_int64(), copies=1L),
        OwnedText(sb.to_int64(), copies=1L),
        OwnedWire(body_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(contracts) else {
    return None
  }
  codec_peak(
    receive=[Normalized(b, n, limits.max_depth)],
    transform=[
      @execution.preparation_collection_units(metadata),
      contract,
      contracts,
    ],
    write=[Text(sb, sn, max_schema_depth), Digest(0, 0)],
  ).map(capacity => (capacity, sb))
}
