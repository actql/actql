///|
/// These physical scalars complete in one typed-admission step. An enum
/// may take additional steps, so its existing work accounting is retained.
pub fn projected_source_scalar_contract(contract : @contract.Contract) -> Bool {
  match contract.shape {
    @contract.Number
    | @contract.Signed64
    | @contract.Boolean
    | @contract.Decimal(..)
    | @contract.Date
    | @contract.Timestamp => true
    @contract.Text(bounds) => @contract.text_enumerant_count(bounds) is None
    _ => false
  }
}

///|
/// Bind a leaf already lexically validated by the preserving JSON grammar.
/// The opaque field ties decoded UTF-8 bytes to its original string. Domain
/// checks still use the same scalar validators as ordinary typed admission.
pub fn admit_projected_source_scalar(
  contract : @contract.Contract,
  field : @source.JsonProjectedField,
  limits : Limits,
  integer_token~ : String? = None,
) -> CheckedValue? {
  guard limits.max_nodes >= 1 &&
    limits.max_depth >= 0 &&
    limits.max_text_bytes >= 0 else {
    return None
  }
  let value = match (contract.shape, field.value) {
    (_, @source.Null) => return checked_null_value(contract)
    (@contract.Number, @source.Number(number)) => {
      guard number_value(number) is Some(value) else { return None }
      value
    }
    (@contract.Boolean, @source.Bool(boolean)) => Boolean(boolean)
    (@contract.Signed64, @source.Number(_)) => {
      guard integer_token is Some(text) &&
        text.length() <= limits.max_text_bytes &&
        parse_canonical_signed64(text) is Some(value) else {
        return None
      }
      Signed64(value)
    }
    (_, @source.String(text)) => {
      guard field.text_bytes is Some(bytes) else { return None }
      return checked_source_text(contract, text, bytes, limits)
    }
    _ => return None
  }
  Some({ contract, value, })
}

///|
/// A decoded field supplied without an indexed JSON document. Measure its
/// original text here instead of accepting a caller-provided byte count.
pub fn admit_source_text_scalar(
  contract : @contract.Contract,
  text : String,
  limits : Limits,
) -> CheckedValue? {
  guard @scalar.utf8_length_within(text, limits.max_text_bytes) is Some(bytes) else {
    return None
  }
  checked_source_text(contract, text, bytes, limits)
}

///|
fn checked_source_text(
  contract : @contract.Contract,
  text : String,
  bytes : Int32,
  limits : Limits,
) -> CheckedValue? {
  guard limits.max_nodes >= 1 &&
    limits.max_depth >= 0 &&
    bytes <= limits.max_text_bytes else {
    return None
  }
  let value = match contract.shape {
    @contract.Text(bounds) => {
      guard admitted_text_matches_lengths(text, bytes, bounds) &&
        text_enum_accepts(text, bounds) else {
        return None
      }
      Text(text)
    }
    @contract.Signed64 => {
      guard parse_canonical_signed64(text) is Some(value) else { return None }
      Signed64(value)
    }
    @contract.Decimal(precision~, scale~) => {
      guard decimal(text, precision, scale) is Some(value) else { return None }
      Decimal(value)
    }
    @contract.Date => return checked_date_conversion(text, contract)
    @contract.Timestamp => {
      guard valid_timestamp(text) else { return None }
      Timestamp(text)
    }
    _ => return None
  }
  Some({ contract, value, })
}
