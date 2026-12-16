///|
/// Largest native allocation for a managed UTF16 buffer or reference array.
/// The caller provides simultaneous logical costs separately. On JS neither
/// object occupies the native command allocator, so its span there is zero.
pub fn managed_text_reference_placement(
  utf16_slots : Int64,
  reference_slots? : Int64,
) -> Int64? {
  if utf16_slots < 0L || (reference_slots is Some(slots) && slots < 0L) {
    return None
  }
  guard managed_allocator_geometry()
    is Some((header, width, terminator, array_header, pointer)) else {
    return Some(0L)
  }
  guard header > 0L &&
    width == 2L &&
    terminator == width &&
    pointer >= 4L &&
    array_header >= 0L &&
    utf16_slots <= (9223372036854775807L - header - terminator) / width else {
    return None
  }
  let text = header + utf16_slots * width + terminator
  let references = match reference_slots {
    None => 0L
    Some(slots) => {
      if slots > (9223372036854775807L - array_header) / pointer {
        return None
      }
      array_header + slots * pointer
    }
  }
  Some(Int64::max(text, references))
}

///|
/// One managed byte buffer, with any required trailing space in the bound.
pub fn managed_byte_buffer_placement(bytes : Int64) -> Int64 {
  match managed_allocator_geometry() {
    Some((header, _, _, _, _)) => header + bytes
    None => 0L
  }
}

///|
/// A zero span expresses no allocation by the native backing on a JS scope.
pub fn valid_working_placement(contiguous_bytes : Int64) -> Bool {
  contiguous_bytes > 0L ||
  (contiguous_bytes == 0L && !has_managed_allocator_placement())
}

///|
/// One managed record with references and scalar words. The caller already
/// bounded these counts in the constructor inventory.
pub fn managed_record_placement(
  references : Int64,
  scalar_words : Int64,
) -> Int64 {
  match managed_allocator_geometry() {
    Some((header, _, _, _, pointer)) =>
      header + references * pointer + scalar_words * 8L
    None => 0L
  }
}

///|
/// One managed backing array of pointers.
pub fn managed_reference_array_placement(capacity : Int64) -> Int64 {
  match managed_allocator_geometry() {
    Some((_, _, _, array_header, pointer)) => array_header + capacity * pointer
    None => 0L
  }
}

///|
/// One managed backing array of fixed-width values, without references.
pub fn managed_fixed_value_array_placement(
  capacity : Int64,
  width : Int64,
) -> Int64 {
  match managed_allocator_geometry() {
    Some((_, _, _, array_header, _)) => array_header + capacity * width
    None => 0L
  }
}

///|
pub fn has_managed_allocator_placement() -> Bool {
  managed_allocator_geometry() is Some(_)
}
