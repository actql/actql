///|
/// An immutable row key and its source column. The lower word of the packed
/// metadata caches up to four plain ASCII key bytes without a second String
/// or any additional per-column backing. A zero word uses ordinary quoting.
struct PreparedObjectKey {
  name : String
  column_and_ascii : UInt64
}

///|
pub fn prepare_object_key(name : String, column : Int32) -> PreparedObjectKey {
  let mut ascii = 0UL
  if name.length() <= 4 {
    for index in 0..<name.length() {
      let unit = name[index].to_int()
      if unit < 32 || unit >= 128 || unit == 34 || unit == 92 {
        ascii = 0UL
        break
      }
      ascii = ascii | (unit.to_uint64() << (8 * index))
    }
  }
  {
    name,
    column_and_ascii: (column.reinterpret_as_uint().to_uint64() << 32) | ascii,
  }
}

///|
pub fn PreparedObjectKey::name(key : Self) -> String {
  key.name
}

///|
pub fn PreparedObjectKey::column(key : Self) -> Int32 {
  (key.column_and_ascii >> 32).to_int()
}

///|
pub fn ordered_prepared_key(
  w : Writer,
  key : PreparedObjectKey,
) -> Unit raise EncodeFailure {
  let ascii_bits = key.column_and_ascii & 0xffffffffUL
  let name = key.name
  guard ascii_bits != 0 &&
    !construction_work_active(w) &&
    w.output is BufferedHashOutput(buffer) &&
    w.frames.last() is Some(OrderedObjectKey(previous, _)) else {
    ordered_key(w, name)
    return
  }
  // Comma, opening quote, checked ASCII key, closing quote and colon.
  let mut word = 34UL |
    (ascii_bits << 8) |
    (0x3a22UL << (8 * (name.length() + 1)))
  let mut size = name.length() + 3
  if previous is Some(_) {
    word = (word << 8) | 44UL
    size += 1
  }
  // On a byte boundary retain the ordinary writer's incremental refusal.
  if size > w.remaining_bytes || size > buffer.limit - buffer.bytes {
    ordered_key(w, name)
    return
  }
  let previous = enter_ordered_key(w, name)
  if previous is Some(value) && name.lexical_compare(value) <= 0 {
    fail(w, InvalidStructure)
  }
  emit_ascii_word(w, word, size)
  complete_ordered_key(w, name)
}
