///|
/// Unbounded primitive contracts; this does not infer a type from a value.
#derive(Eq, Debug)
pub(all) enum Primitive {
  StringType
  NumberType
  BooleanType
  DateType
  TimestampType
  JsonType
  Signed64Type
  BytesType
}

///|
pub fn primitive(kind : Primitive, nullable~ : Bool) -> Contract {
  let shape = match kind {
    StringType =>
      Text({
        min_length: None,
        max_codepoints: None,
        max_utf8_bytes: None,
        enumeration: None,
      })
    NumberType => Number
    BooleanType => Boolean
    DateType => Date
    TimestampType => Timestamp
    JsonType => Json
    Signed64Type => Signed64
    BytesType => Bytes
  }
  { shape, nullable, }
}

///|
/// Changes only root nullability, preserving all nested constraints.
pub fn with_nullability(value : Contract, nullable : Bool) -> Contract {
  { ..value, nullable, }
}

///|
/// Construct only the checked reference type, never a reference value or
/// issuer authority. Apply the same media text contract as schema admission.
pub fn content_reference_contract(
  media_type : String?,
  nullable~ : Bool,
  max_name_bytes~ : Int32,
) -> Contract? {
  if max_name_bytes < 0 {
    return None
  }
  if media_type is Some(media) {
    if admit_content_media_type_descriptor(media, max_name_bytes) is Err(_) {
      return None
    }
  }
  Some({ nullable, shape: ContentRef(media_type~), })
}

///|
/// Root nullability of an admitted contract. Nested field nullability is
/// inspected through the corresponding nested contract instead.
pub fn contract_nullable(value : Contract) -> Bool {
  value.nullable
}

///|
/// The kind of a non-null value-level ResourceRef. This does not establish
/// that the reference exists or that the caller may use its target.
pub fn nonnull_resource_ref_kind(value : Contract) -> String? {
  if value.nullable {
    return None
  }
  match value.shape {
    ResourceRef(resource_kind~) => Some(resource_kind)
    _ => None
  }
}

///|
fn valid_size_bound(value : Int64?) -> Bool {
  match value {
    None => true
    Some(n) => n >= 0L && n <= 9007199254740991L
  }
}

///|
pub fn string_contract(
  nullable~ : Bool,
  min_length~ : Int64? = None,
  max_codepoints~ : Int64? = None,
  max_utf8_bytes~ : Int64? = None,
) -> Contract? {
  if !valid_size_bound(min_length) ||
    !valid_size_bound(max_codepoints) ||
    !valid_size_bound(max_utf8_bytes) {
    return None
  }
  Some({
    nullable,
    shape: Text({
      min_length,
      max_codepoints,
      max_utf8_bytes,
      enumeration: None,
    }),
  })
}

///|
/// Detach the caller's enum vector only after its complete metadata budget and
/// Unicode have been checked. Bounds intersect membership, never prune or
/// normalize the retained declaration. No reference/operation is authorized.
pub fn string_enum_contract(
  enumerants : Array[String],
  limits : Limits,
  nullable~ : Bool,
  min_length~ : Int64? = None,
  max_codepoints~ : Int64? = None,
  max_utf8_bytes~ : Int64? = None,
) -> Contract? {
  guard string_contract(
      nullable~,
      min_length~,
      max_codepoints~,
      max_utf8_bytes~,
    )
    is Some({ shape: Text(bounds), .. }) else {
    return None
  }
  if limits.max_nodes < 2 ||
    enumerants.length() > limits.max_nodes - 2 ||
    limits.max_depth < (if enumerants.is_empty() { 1 } else { 2 }) ||
    limits.max_text_bytes < 0 {
    return None
  }
  let mut remaining = limits.max_text_bytes
  for value in enumerants {
    guard @scalar.admit_utf8_length(value, remaining) is Ok(size) else {
      return None
    }
    remaining -= size
  }
  Some({
    nullable,
    shape: Text({ ..bounds, enumeration: Some({ values: enumerants.copy(), }), }),
  })
}

///|
pub fn decimal_contract(
  precision : Int32,
  scale : Int32,
  nullable~ : Bool,
) -> Contract? {
  if precision < 1 || precision > 38 || scale < 0 || scale > precision {
    return None
  }
  Some({ nullable, shape: Decimal(precision~, scale~), })
}

///|
pub fn vector_contract(dimensions : Double, nullable~ : Bool) -> Contract? {
  if dimensions < 1.0 || @scalar.read_integer_number(dimensions) is None {
    return None
  }
  Some({ nullable, shape: Vector(dimensions~), })
}

///|
pub fn array_contract(
  items : Contract,
  nullable~ : Bool,
  max_items~ : Int64? = None,
) -> Contract? {
  if !valid_size_bound(max_items) {
    return None
  }
  Some({ nullable, shape: Array(items, max_items~), })
}

///|
#derive(Eq, Debug)
pub(all) enum ConstructionIssue {
  InvalidConstructionLimits
  ConstructionLimit
  InvalidConstructionName(String)
  NonCanonicalConstructionName(String)
  InvalidConstructionUnicode
  DuplicateConstructionName(String)
}

///|
/// Assembles already admitted children without traversing them again. Limits
/// bound this call's fields and UTF-8 names, not the resulting recursive tree.
/// The caller accounts for cumulative tree work. Names are checked, not repaired.
pub fn object_contract(
  entries : Array[(String, Contract)],
  nullable~ : Bool,
  max_fields~ : Int32,
  max_name_bytes~ : Int32,
) -> Result[Contract, ConstructionIssue] {
  if max_fields < 0 || max_name_bytes < 0 {
    return Err(InvalidConstructionLimits)
  }
  if entries.length() > max_fields {
    return Err(ConstructionLimit)
  }
  let mut remaining = max_name_bytes
  let seen : Map[String, Bool] = Map([])
  let values : Array[Field] = []
  for (name, contract) in entries {
    match @scalar.admit_utf8_length(name, remaining) {
      Ok(size) => remaining -= size
      Err(@scalar.MalformedUtf16(_)) => return Err(InvalidConstructionUnicode)
      Err(_) => return Err(ConstructionLimit)
    }
    match @canonical.normalize_nfc_lf(name) {
      Ok(normalized) =>
        if normalized != name {
          return Err(NonCanonicalConstructionName(name))
        }
      Err(_) => return Err(InvalidConstructionUnicode)
    }
    if !nonblank(name) ||
      name.contains(".") ||
      name == "__cid" ||
      name.has_prefix("__actql_") {
      return Err(InvalidConstructionName(name))
    }
    if seen.contains(name) {
      return Err(DuplicateConstructionName(name))
    }
    seen[name] = true
    values.push({ name, contract, })
  }
  values.sort_by((a, b) => @canonical.compare_utf16(a.name, b.name))
  Ok({
    nullable,
    shape: Object({ values, name_bytes: max_name_bytes - remaining, }),
  })
}

///|
/// Read-only indexed access; unlike fields(), this does not copy the field array.
pub fn field_at(fields : Fields, index : Int32) -> Field? {
  if index < 0 || index >= fields.values.length() {
    None
  } else {
    Some(fields.values[index])
  }
}

///|
pub fn field_count(fields : Fields) -> Int32 {
  fields.values.length()
}

///|
/// Exact original UTF-8 name bytes; no normalization or repeated traversal.
pub fn field_name_bytes(fields : Fields) -> Int32 {
  fields.name_bytes
}
