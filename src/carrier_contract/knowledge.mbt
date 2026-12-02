///|
/// A field-set constraint, not row-order, uniqueness, or acquisition evidence.
#derive(Eq, Debug)
pub(all) enum FieldSet {
  Open
  Closed
}

///|
pub struct Field {
  name : @row.FieldName
  contract : @value.Contract?
  presence : @row.Presence
}

///|
/// Unknown is not Absent, and a known field need not have a known value type.
pub enum Lookup {
  Unknown
  Absent
  Present(Field)
}

///|
struct Knowledge {
  field_set : FieldSet
  entries : Array[Field]
  complete : @row.Schema?
  has_qualified_fields : Bool
  has_conditional_fields : Bool
}

///|
pub fn unknown_rows() -> Knowledge {
  {
    field_set: Open,
    entries: [],
    complete: None,
    has_qualified_fields: false,
    has_conditional_fields: false,
  }
}

///|
pub fn typed_rows(schema : @row.Schema) -> Knowledge {
  {
    field_set: Closed,
    entries: @row.fields(schema).map(f => {
      name: f.name,
      contract: Some(f.contract),
      presence: f.presence,
    }),
    complete: Some(schema),
    has_qualified_fields: @row.has_qualified_fields(schema),
    has_conditional_fields: !@row.all_fields_required(schema),
  }
}

///|
/// Validates names/duplicates and copies entries. Child contracts are already
/// admitted and shared; limits cover this field-set construction, not children.
pub fn rows(
  fields : Array[(@row.FieldName, @value.Contract?)],
  field_set~ : FieldSet,
  max_fields~ : Int32,
  max_name_bytes~ : Int32,
) -> Result[Knowledge, @row.Issue] {
  if max_fields < 0 || max_name_bytes < 0 {
    return Err(@row.InvalidLimits)
  }
  if fields.length() > max_fields {
    return Err(@row.LimitExceeded)
  }
  let placeholder = @value.primitive(NumberType, nullable=false)
  // Reuse the exact provenance-aware name admission without exposing a
  // placeholder as inferred type evidence.
  let admitted = match
    @row.from_fields(
      fields.map(pair => (pair.0, pair.1.unwrap_or(placeholder))),
      max_fields~,
      max_name_bytes~,
    ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let types : Map[String, @value.Contract?] = Map([])
  let mut all_typed = true
  for (name, contract) in fields {
    types[@row.reference_name(name)] = contract
    if contract is None {
      all_typed = false
    }
  }
  let entries = @row.fields(admitted).map(f => {
    name: f.name,
    contract: types[@row.reference_name(f.name)],
    presence: f.presence,
  })
  Ok({
    field_set,
    entries,
    complete: if field_set == Closed && all_typed {
      Some(admitted)
    } else {
      None
    },
    has_qualified_fields: @row.has_qualified_fields(admitted),
    has_conditional_fields: false,
  })
}

///|
pub fn field_set(rows : Knowledge) -> FieldSet {
  rows.field_set
}

///|
/// Known row fields' existence guarantee; independent of open field-set knowledge.
pub fn all_fields_required(rows : Knowledge) -> Bool {
  !rows.has_conditional_fields
}

///|
pub fn field_count(rows : Knowledge) -> Int32 {
  rows.entries.length()
}

///|
pub fn field_at(rows : Knowledge, index : Int32) -> Field? {
  if index < 0 || index >= rows.entries.length() {
    None
  } else {
    Some(rows.entries[index])
  }
}

///|
pub fn fields(rows : Knowledge) -> Array[Field] {
  rows.entries.copy()
}

///|
pub fn complete_schema(rows : Knowledge) -> @row.Schema? {
  rows.complete
}

///|
pub fn lookup(rows : Knowledge, name : @row.FieldName) -> Lookup {
  let mut lo = 0
  let mut hi = rows.entries.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if compare_knowledge_reference(rows.entries[mid].name, name) < 0 {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo < rows.entries.length() && rows.entries[lo].name == name {
    Present(rows.entries[lo])
  } else if rows.field_set == Closed {
    Absent
  } else {
    Unknown
  }
}

///|
/// Drive the existing virtual spelling comparator to completion. The 64-unit
/// fragment is its existing progress grain, never a name or schema limit.
fn compare_knowledge_reference(
  left : @row.FieldName,
  right : @row.FieldName,
) -> Int32 {
  let mut offset = 0
  while true {
    let (order, next, _) = @row.compare_reference_fragment(
      left, right, offset, 64,
    )
    if order is Some(value) {
      return value
    }
    offset = next
  } nobreak {
    abort("original spelling comparator loop cannot fall through")
  }
}

///|
let lookup_controls : @shape.CollectionConstructionExtent = @shape.add_collection_construction_extents(
  @row.reference_comparison_construction_extent(),
  // Only Present owns a new wrapper; Unknown/Absent are original inline tags.
  { record_headers: 1L, reference_slots: 1L, scalar_words: 1L, },
).unwrap()

///|
/// Existing lookup's selected constant controls; no names, fields or bodies copy.
pub fn lookup_construction_extent() -> @shape.CollectionConstructionExtent {
  lookup_controls
}
