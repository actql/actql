///|
/// Calibrated accounting for Local representations. These coefficients are
/// estimates for the logical resource ledger, not limits on allocator or RSS
/// usage. The same sizing rules consume one coefficient table per target.
priv struct ValueStorageCoefficients {
  boolean : Int64
  integer : Int64
  float : Int64
  text_header : Int64
  text_unit : Int64
  array_header : Int64
  array_slot : Int64
  object_header : Int64
  object_slot : Int64
}

///|
pub fn estimated_row_storage_bytes(width : Int32) -> Int64 {
  // Charge both the row's cell array and its place in the relation's row array.
  // This storage is present even when every cell contains an immediate Null.
  let sizes = value_storage_coefficients
  sizes.array_header + (width.to_int64() + 1L) * sizes.array_slot
}

///|
pub fn estimated_text_storage_bytes(length : Int32) -> Int64 {
  let sizes = value_storage_coefficients
  sizes.text_header + length.to_int64() * sizes.text_unit
}

///|
fn estimated_number_storage_bytes(number : Double) -> Int64 {
  let sizes = value_storage_coefficients
  // The calibrated integer case is the JS target's small-integer range.
  if number >= -1073741824.0 &&
    number <= 1073741823.0 &&
    number == number.to_int().to_double() {
    sizes.integer
  } else {
    sizes.float
  }
}

///|
/// Only the current value's storage. The existing bounded traversal accounts
/// for child values. Container estimates include their own entry storage.
pub fn estimated_admitted_value_storage_bytes(value : @admitted.Value) -> Int64 {
  let sizes = value_storage_coefficients
  match value {
    @admitted.Null => 0L
    @admitted.Boolean(_) => sizes.boolean
    @admitted.Number(number) => estimated_number_storage_bytes(number)
    @admitted.Text(text) | @admitted.Date(text) | @admitted.Timestamp(text) =>
      estimated_text_storage_bytes(text.length())
    @admitted.Array(items) =>
      sizes.array_header +
      @admitted.element_count(items).to_int64() * sizes.array_slot
    @admitted.Object(items) =>
      sizes.object_header +
      @admitted.element_count(items).to_int64() * sizes.object_slot
    @admitted.JsonData(_) | @admitted.Signed64(_) => sizes.integer
    @admitted.Vector(items) =>
      sizes.array_header + @admitted.element_count(items).to_int64() * 8L
    @admitted.Decimal(decimal) =>
      sizes.object_header +
      estimated_text_storage_bytes(decimal.coefficient.length())
    @admitted.Reference(reference) =>
      sizes.object_header +
      estimated_text_storage_bytes(@admitted.reference_wire(reference).length())
    @admitted.Binary(value) =>
      // Keep the previous allowance until the Base64 producer is calibrated
      // independently of its JS intermediate string representation.
      256L + 8L * @admitted.bytes_wire_text(value).length().to_int64()
  }
}

///|
/// Captured values are counted when their existing admission traversal visits
/// them. This scalar path owns only immediate runtime values.
fn estimated_runtime_value_storage_bytes(value : Value) -> Int64 {
  match value {
    Null | Captured(_) => 0L
    Number(number) => estimated_number_storage_bytes(number)
    Boolean(_) => value_storage_coefficients.boolean
    Text(text) => estimated_text_storage_bytes(text.length())
  }
}
