///|
// Semantic DATA validation after the existing closed shape/limits admission.
// This proves no Source completion, Resource association or physical custody;
// the original Row/capture issuer must bind the same actual captured input.
fn completed_file_listing_reports_consistent(
  value : @json.CanonicalValue,
  max_wire_bytes : Int,
) -> Bool {
  guard @json.object_field(value, "file_listing_reports") is Some(reports) else {
    return true
  }
  guard @json.object_field(reports, "row_count") is Some(@json.Number(count)) else {
    return false
  }
  if @json.object_field(reports, "rows") is Some(@json.Array(rows)) {
    return count == @json.array_count(rows).to_double() &&
      completed_file_listing_rows_consistent(rows, 0, max_wire_bytes)
  }
  guard @json.object_field(reports, "page_cids") is Some(@json.Array(pages)) else {
    return false
  }
  let length = @json.array_count(pages)
  length > 0 && length.to_double() <= count
}

///|
fn completed_file_listing_page_consistent(
  value : @json.CanonicalValue,
  max_wire_bytes : Int,
) -> Bool {
  guard @json.object_field(value, "first_row_ordinal")
    is Some(@json.Number(first)) &&
    @json.object_field(value, "rows") is Some(@json.Array(rows)) &&
    @json.array_count(rows) > 0 &&
    first >= 0.0 &&
    first + (@json.array_count(rows) - 1).to_double() <= 2147483647.0 else {
    return false
  }
  completed_file_listing_rows_consistent(rows, first.to_int(), max_wire_bytes)
}

///|
fn completed_file_listing_rows_consistent(
  rows : @json.FrozenArray[@json.CanonicalValue],
  first : Int,
  max_wire_bytes : Int,
) -> Bool {
  for index in 0..<@json.array_count(rows) {
    guard @json.array_at(rows, index) is Some(row) &&
      @json.object_field(row, "row_ordinal") is Some(@json.Number(ordinal)) &&
      ordinal == (first + index).to_double() &&
      @json.object_field(row, "resource_ref_cid")
      is Some(@json.String(resource)) &&
      valid_contract_cid(resource) else {
      return false
    }
    match
      (
        @json.object_field(row, "reported_media_type"),
        @json.object_field(row, "media_type"),
      ) {
      (Some(@json.Null), Some(@json.Null)) => ()
      (Some(@json.String(reported)), Some(@json.String(projected))) =>
        if @contract.normalize_content_media_type_case(reported, max_wire_bytes) !=
          Ok(projected) {
          return false
        }
      _ => return false
    }
  }
  true
}
