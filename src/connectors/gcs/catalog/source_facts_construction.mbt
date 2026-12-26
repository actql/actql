///|
fn source_facts_decimal_digits(value : Int64) -> Int64 {
  let mut rest = value
  let mut digits = 1L
  while rest >= 10L {
    rest /= 10L
    digits += 1L
  }
  digits
}

///|
/// Quote the File Listing and Content facts of the adopted GCS Catalog.
/// The construction retains the original views while creating the facts and
/// their canonical strings.
/// The existing Common owner separately funds its snapshot and stringify.
/// Original CID strings are only measured; this grants no identity authority.
/// limits is the same eight original safe integers: listing items, examined
/// items, pages, attempts, listing bytes, duration, path bytes and page bytes.
pub fn source_facts_construction_capacity(
  view_count : Int32,
  scope_cid : String,
  version_cid : String,
  listing_schema_cid : String,
  content_schema_cid : String,
  limits : Array[Int64],
) -> @execution.ExecutionCapacity? {
  if (view_count != 2 && view_count != 3) || limits.length() != 8 {
    return None
  }
  let mut digits = 0L
  for value in limits {
    if value < 0L || value > 9007199254740991L {
      return None
    }
    digits += source_facts_decimal_digits(value)
  }
  // Exact ASCII templates with CID slots empty and variable numbers zero:
  // listing431B/20nodes/3objects/1array/17fields; content+lookup425B/
  // 16nodes/4objects/15fields. Fixed lookup numbers1/2 remain in the template.
  // CID text can fail later identity validation: quote JSON escaping from its
  // actual original UTF-16 extent, not an assumed valid71-character digest.
  let cid_units = 2L * scope_cid.length().to_int64() +
    2L * version_cid.length().to_int64() +
    listing_schema_cid.length().to_int64() +
    content_schema_cid.length().to_int64()
  let wire_units = 431L + 425L - 8L + digits + 6L * cid_units
  let views = view_count.to_int64()
  let nodes = 36L
  let objects = 7L
  let fields = 32L
  // Object key populations are1,14,2,2,6,2,5. Sum k*(k-1)=238
  // co-counts both ordered comparison directions, including comparator's
  // destructuring iterator/frame alternatives. No whole input wire is nodes.
  let comparisons = 238L
  guard @shape.collection_layout_extent([
      // Seven fact objects, selectable array, and one7-property shallow copy
      // per view. Original schema/request/acquisition Strings remain borrowed.
      Records(1L, headers=0L, references=0L, words=13L),
      Records(objects, headers=1L, references=0L, words=0L),
      Records(views, headers=1L, references=7L, words=0L),
      Records(fields, headers=0L, references=1L, words=0L),
      ReferenceArrays(1L, arrays=3L, items=2L),
      ReferenceArrays(views, arrays=0L, items=2L),
      Maps(objects, maps=1L, entries=0L),
      Maps(views, maps=1L, entries=7L),
      Maps(fields, maps=0L, entries=1L),
    ])
    is Some(raw) &&
    @execution.preparation_layout_units(
      [
        // canonicalJson(dataKeys=true): Object.entries/filter/map pairs,
        // key-set/map/sort scratch, encoded-member map/join, recursive options
        // objects, scalar callbacks and two view-map callback/control families.
        Records(1L, headers=16L, references=32L, words=16L),
        Records(fields, headers=4L, references=8L, words=4L),
        Records(nodes, headers=4L, references=8L, words=6L),
        Records(comparisons, headers=4L, references=8L, words=4L),
        Records(views, headers=4L, references=8L, words=4L),
        ReferenceArrays(1L, arrays=2L, items=4L),
        ReferenceArrays(objects, arrays=6L, items=0L),
        ReferenceArrays(fields, arrays=2L, items=10L),
        ReferenceArrays(nodes, arrays=0L, items=1L),
        Maps(objects, maps=1L, entries=0L),
        Maps(fields, maps=0L, entries=1L),
      ],
      [
        // Member fragments, comma joins, quoting and containers overlap at
        // four levels with four complete families each. The 32 fixed keys
        // contain 523 ASCII units.
        OwnedText(wire_units, copies=16L),
        OwnedText(523L, copies=2L),
        OwnedText(fields, copies=2L),
      ],
    )
    is Some(canonical) else {
    return None
  }
  @execution.preparation_retained_capacity([
    @execution.preparation_collection_units(raw),
    canonical,
  ])
}
