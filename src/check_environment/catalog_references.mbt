///|
priv enum ReferenceHop {
  RefField(String, Bool)
  RefEach
}

///|
priv enum ReferenceRoute {
  ReferenceRoute(Bool, Array[ReferenceHop], String)
}

///|
priv enum ReferenceFrame {
  RefVisit(@decode.Cursor, Int32)
  RefNext(@decode.Cursor, Int32, Int32, Int32)
}

///|
pub(all) struct ReferenceLimits {
  max_work : Int32
  max_references : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ReferenceIssueKind {
  InvalidLimits
  WorkLimit
  ReferenceLimit
  InvalidSlot
  Resolution(CatalogIssue)
}

///|
pub(all) struct ReferenceIssue {
  kind : ReferenceIssueKind
  source : @decode.Cursor?
}

///|
struct CatalogReference {
  catalog : Catalog
  item : Member
  source : @decode.Cursor
  contract : ContractEnvelope
}

///|
struct CatalogReferences {
  contents : CatalogContents
  references : Array[CatalogReference]
  by_source : Map[Int32, CatalogReference]
  by_member : Map[Int32, (Int32, Int32)]
  work : Int32
}

///|
priv struct ReferenceReader {
  limits : ReferenceLimits
  mut work : Int32
  references : Array[CatalogReference]
  by_source : Map[Int32, CatalogReference]
  by_member : Map[Int32, (Int32, Int32)]
}

///|
priv suberror ReferenceStop {
  ReferenceStop(ReferenceIssue)
}

///|
fn[T] ref_fail(
  kind : ReferenceIssueKind,
  source : @decode.Cursor,
) -> T raise ReferenceStop {
  raise ReferenceStop({ kind, source: Some(source), })
}

///|
fn ref_charge(
  reader : ReferenceReader,
  amount : Int32,
  source : @decode.Cursor,
) -> Unit raise ReferenceStop {
  if amount > reader.limits.max_work - reader.work {
    ref_fail(WorkLimit, source)
  }
  reader.work += amount
}

///|
fn ref_object(
  reader : ReferenceReader,
  source : @decode.Cursor,
) -> @decode.ObjectView raise ReferenceStop {
  let count = match @decode.object_length(source) {
    Some(n) => n
    None => ref_fail(InvalidSlot, source)
  }
  ref_charge(reader, count, source)
  // Charge key text before building a lookup Map, even in a partially validated
  // container with many unexpected fields. The schema validator runs separately.
  for i in 0..<count {
    ref_charge(reader, @decode.field_at(source, i).unwrap().0.length(), source)
  }
  @decode.open_object(source).unwrap()
}

///|
fn read_reference(
  reader : ReferenceReader,
  catalog : Catalog,
  item : Member,
  source : @decode.Cursor,
  kind : String,
) -> Unit raise ReferenceStop {
  if reader.references.length() >= reader.limits.max_references {
    ref_fail(ReferenceLimit, source)
  }
  ignore(ref_object(reader, source))
  let obj = match @decode.closed_object(source, ["id", "version", "cid"]) {
    Ok(v) => v
    Err(_) => ref_fail(InvalidSlot, source)
  }
  let fields = []
  for name in ["id", "version", "cid"] {
    let value = string(obj, name) catch { _ => "" }
    if value == "" {
      ref_fail(InvalidSlot, source)
    }
    ref_charge(reader, value.length(), source)
    fields.push(value)
  }
  let entry = match
    resolve_catalog_contract(catalog, fields[0], fields[1], fields[2], kind) {
    Ok(v) => v
    Err(e) => ref_fail(Resolution(e), source)
  }
  let reference = { catalog, item, source, contract: entry, }
  reader.references.push(reference)
  reader.by_source[@decode.tree_index(member_body(item), source).unwrap()] = reference
}

///|
/// Checks every declared role slot, not just references used by Program inputs.
/// This is reference closure, not SourceView/Command body or issuer admission.
pub fn check_catalog_references(
  contents : CatalogContents,
  limits : ReferenceLimits,
) -> Result[CatalogReferences, ReferenceIssue] {
  if limits.max_work < 0 || limits.max_references < 0 {
    return Err({ kind: InvalidLimits, source: None, })
  }
  read_catalog_references(contents, reference_reader(limits))
}

///|
fn reference_reader(limits : ReferenceLimits) -> ReferenceReader {
  { limits, work: 0, references: [], by_source: Map([]), by_member: Map([]), }
}

///|
/// Observes the SAME original reader's charged work, including typed refusal.
/// Limits, cursor/role order and reference occurrences are not replayed.
pub fn observe_catalog_references(
  contents : CatalogContents,
  limits : ReferenceLimits,
) -> (Result[CatalogReferences, ReferenceIssue], Int32) {
  if limits.max_work < 0 || limits.max_references < 0 {
    return (Err({ kind: InvalidLimits, source: None, }), 0)
  }
  let reader = reference_reader(limits)
  let result = read_catalog_references(contents, reader)
  (result, reader.work)
}

///|
fn read_catalog_references(
  contents : CatalogContents,
  reader : ReferenceReader,
) -> Result[CatalogReferences, ReferenceIssue] {
  let routes = catalog_reference_routes()
  try {
    for catalog in contents.entries {
      ref_charge(reader, 1, member_body(catalog.item))
      for is_view in [true, false] {
        let items = if is_view { catalog.views } else { catalog.commands }
        for item in items {
          let root = member_body(item)
          ref_charge(reader, 1, root)
          let start = reader.references.length()
          for route in routes {
            let ReferenceRoute(for_view, hops, kind) = route
            if for_view != is_view {
              continue
            }
            let pending = [RefVisit(root, 0)]
            while pending.pop() is Some(frame) {
              match frame {
                RefNext(array, i, count, next) =>
                  if i < count {
                    ref_charge(reader, 1, array)
                    pending.push(RefNext(array, i + 1, count, next))
                    pending.push(
                      RefVisit(@decode.element_at(array, i).unwrap(), next),
                    )
                  }
                RefVisit(source, hop) => {
                  ref_charge(reader, 1, source)
                  if hop == hops.length() {
                    read_reference(reader, catalog, item, source, kind)
                    continue
                  }
                  match hops[hop] {
                    RefField(name, required) => {
                      let obj = ref_object(reader, source)
                      match @decode.lookup(obj, name) {
                        Some(child) => pending.push(RefVisit(child, hop + 1))
                        None => if required { ref_fail(InvalidSlot, source) }
                      }
                    }
                    RefEach => {
                      let count = match @decode.array_length(source) {
                        Some(v) => v
                        None => ref_fail(InvalidSlot, source)
                      }
                      pending.push(RefNext(source, 0, count, hop + 1))
                    }
                  }
                }
              }
            }
          }
          // All routes for one item are visited together. Retain a range,
          // not another array of references or deduplicated target CIDs.
          ref_charge(reader, 1, root)
          let index = @decode.tree_index(
            contents.registry.environment.root,
            root,
          ).unwrap()
          reader.by_member[index] = (start, reader.references.length() - start)
        }
      }
    }
    Ok({
      contents,
      references: reader.references,
      by_source: reader.by_source,
      by_member: reader.by_member,
      work: reader.work,
    })
  } catch {
    ReferenceStop(issue) => Err(issue)
  }
}

///|
pub fn reference_contents(v : CatalogReferences) -> CatalogContents {
  v.contents
}

///|
pub fn reference_usage(v : CatalogReferences) -> (Int32, Int32) {
  (v.work, v.references.length())
}

///|
pub fn catalog_reference_at(
  v : CatalogReferences,
  i : Int32,
) -> CatalogReference? {
  v.references.get(i)
}

///|
pub fn reference_catalog(v : CatalogReference) -> Catalog {
  v.catalog
}

///|
pub fn reference_member(v : CatalogReference) -> Member {
  v.item
}

///|
pub fn reference_source(v : CatalogReference) -> @decode.Cursor {
  v.source
}

///|
pub fn reference_contract(v : CatalogReference) -> ContractEnvelope {
  v.contract
}

///|
/// Resolves only a previously admitted reference occurrence in this exact arena.
pub fn catalog_reference_for_cursor(
  v : CatalogReferences,
  source : @decode.Cursor,
) -> CatalogReference? {
  match @decode.tree_index(v.contents.registry.environment.root, source) {
    Some(index) => v.by_source.get(index)
    None => None
  }
}

///|
fn member_reference_range(
  v : CatalogReferences,
  item : Member,
) -> (Int32, Int32)? {
  if !physical_equal(v.contents.registry.environment, member_environment(item)) {
    return None
  }
  @decode.tree_index(v.contents.registry.environment.root, member_body(item)).bind(index => {
      v.by_member.get(index)
    },
  )
}

///|
/// O(1) count for an admitted SourceView/Command item. None means the item
/// is outside this exact reference inventory, not a proven empty dependency set.
pub fn catalog_member_reference_count(
  v : CatalogReferences,
  item : Member,
) -> Int32? {
  member_reference_range(v, item).map(range => range.1)
}

///|
/// Retains role-occurrence order and repetitions. No copies or target relookup.
pub fn catalog_member_reference_at(
  v : CatalogReferences,
  item : Member,
  index : Int32,
) -> CatalogReference? {
  guard member_reference_range(v, item) is Some((start, count)) else {
    return None
  }
  if index < 0 || index >= count {
    return None
  }
  v.references.get(start + index)
}
