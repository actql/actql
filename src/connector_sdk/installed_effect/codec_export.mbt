///|
/// A serialized document embedded as a string in a second JSON document.
/// The fixed syntax contains unescaped keys, punctuation and empty values.
/// Literal text inserted into it needs no escaping. Each variable unit may
/// need a six-unit escape whose backslash is escaped again in the export.
/// The two bounded fields count UTF16 units or Unicode scalars. Even two
/// surrogate units per non-BMP scalar fit under both escape bounds.
pub fn nested_json_text_bounds(
  syntax : String,
  literal : String,
  envelope : String,
  key_units~ : UInt32,
  value_characters~ : UInt32,
) -> (Int64, Int64) {
  let mut quotes = 0L
  for index in 0..<syntax.length() {
    if syntax[index] == '"' {
      quotes += 1L
    }
  }
  // All five dimensions fit in 32 bits. The full expansion fits in Int64.
  let fixed = syntax.length().to_int64() + literal.length().to_int64()
  let variable = key_units.to_int64() + value_characters.to_int64()
  let inner = fixed + 6L * variable
  (inner, envelope.length().to_int64() + inner + quotes + variable)
}

///|
/// Bound the emitted JSON before any later HTTP quota. Count serialized
/// UTF16 text at three bytes per unit and unescaped input at six. Refuse
/// unrepresentable parser dimensions before narrowing to Int32.
pub fn codec_export_limits(
  nodes : Int32,
  depth : Int32,
  fixed~ : Array[(Int64, Int64)] = [],
  serialized_units~ : Int64 = 0L,
  escaped_units~ : Int64 = 0L,
) -> @source.ParseLimits? {
  guard nodes > 0 &&
    depth >= 0 &&
    @execution.preparation_count([..fixed, (serialized_units, 3L)], escaped_utf16=[
      (escaped_units, 1L),
    ])
    is Some(bytes) &&
    bytes > 0L &&
    bytes <= 2147483647L else {
    return None
  }
  Some({ max_input_bytes: bytes.to_int(), max_nodes: nodes, max_depth: depth, })
}
