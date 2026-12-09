///|
#derive(Eq, Debug)
pub(all) enum FieldType {
  Boolean
  Signed64
  Float64
  Utf8
}

///|
pub(all) struct Field {
  name : Bytes
  nullable : Bool
  kind : FieldType
}

///|
pub(all) struct Buffer {
  offset : Int64
  length : Int64
}

///|
fn zeros(out : Array[Byte], count : Int32) -> Unit {
  for _ in 0..<count {
    out.push(0)
  }
}

///|
fn align(out : Array[Byte], width : Int32, after~ : Int32 = 0) -> Unit {
  zeros(out, (width - (out.length() + after) % width) % width)
}

///|
fn le(out : Array[Byte], offset : Int32, value : UInt64, width : Int32) -> Unit {
  for index in 0..<width {
    out[offset + index] = (value >> (8 * index)).to_byte()
  }
}

///|
fn u16(out : Array[Byte], value : Int32) -> Unit {
  let offset = out.length()
  zeros(out, 2)
  le(out, offset, value.to_uint64(), 2)
}

///|
pub fn append_i32(out : Array[Byte], value : Int32) -> Unit {
  let offset = out.length()
  zeros(out, 4)
  le(out, offset, value.to_uint64(), 4)
}

///|
pub fn append_bits64(out : Array[Byte], value : UInt64) -> Unit {
  let offset = out.length()
  zeros(out, 8)
  le(out, offset, value, 8)
}

///|
fn pointer(out : Array[Byte], at : Int32, target : Int32) -> Unit {
  le(out, at, (target - at).to_uint64(), 4)
}

///|
fn table(
  out : Array[Byte],
  fields : ReadOnlyArray[Int32],
  size : Int32,
  alignment : Int32,
) -> Int32 {
  align(out, 2)
  let vtable = out.length()
  u16(out, 4 + fields.length() * 2)
  u16(out, size)
  for field in fields {
    u16(out, field)
  }
  align(out, alignment)
  let start = out.length()
  zeros(out, size)
  le(out, start, (start - vtable).to_uint64(), 4)
  start
}

///|
fn message(out : Array[Byte], tag : Byte, body_size : Int64) -> Int32 {
  let start = table(out, [4, 6, 8, 16], 24, 8)
  pointer(out, 8, start)
  le(out, start + 4, 4UL, 2) // MetadataVersion.V5
  out[start + 6] = tag
  le(out, start + 16, body_size.reinterpret_as_uint64(), 8)
  start
}

///|
fn finish_message(out : Array[Byte]) -> Bytes {
  // Both the stream prefix and all preceding bodies are 8-byte aligned.
  align(out, 8)
  le(out, 4, (out.length() - 8).to_uint64(), 4)
  Bytes::from_array(out)
}

///|
fn field_metadata(out : Array[Byte], field : Field) -> Int32 {
  let field_start = table(out, [4, 8, 9, 12], 16, 4)
  out[field_start + 8] = if field.nullable { 1 } else { 0 }
  let (tag, type_table) = match field.kind {
    Signed64 => {
      let start = table(out, [4, 8], 12, 4)
      le(out, start + 4, 64UL, 4)
      out[start + 8] = 1
      (2, start)
    }
    Float64 => {
      let start = table(out, [4], 8, 4)
      le(out, start + 4, 2UL, 2) // Precision.DOUBLE
      (3, start)
    }
    Utf8 => (5, table(out, [], 4, 4))
    Boolean => (6, table(out, [], 4, 4))
  }
  out[field_start + 9] = tag.to_byte()
  pointer(out, field_start + 12, type_table)
  align(out, 4)
  pointer(out, field_start + 4, out.length())
  append_i32(out, field.name.length())
  for byte in field.name {
    out.push(byte)
  }
  out.push(0)
  field_start
}

///|
/// Arrow IPC V5, little-endian, flat fields without dictionaries or metadata.
/// https://arrow.apache.org/docs/format/Columnar.html#serialization-and-interprocess-communication-ipc
pub fn schema_message(fields : ArrayView[Field]) -> Bytes {
  let out : Array[Byte] = [0xff, 0xff, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0]
  let root = message(out, 1, 0L)
  let schema = table(out, [0, 4], 8, 4)
  pointer(out, root + 8, schema)
  let vector = out.length()
  pointer(out, schema + 4, vector)
  append_i32(out, fields.length())
  zeros(out, fields.length() * 4)
  for index, field in fields {
    let position = field_metadata(out, field)
    pointer(out, vector + 4 + index * 4, position)
  }
  finish_message(out)
}

///|
pub fn batch_message(
  rows : Int32,
  nulls : ArrayView[Int32],
  buffers : ArrayView[Buffer],
  body_size : Int64,
) -> Bytes {
  let out : Array[Byte] = [0xff, 0xff, 0xff, 0xff, 0, 0, 0, 0, 0, 0, 0, 0]
  let root = message(out, 3, body_size)
  let batch = table(out, [8, 16, 20], 24, 8)
  pointer(out, root + 8, batch)
  le(out, batch + 8, rows.to_uint64(), 8)
  align(out, 8, after=4)
  pointer(out, batch + 16, out.length())
  append_i32(out, nulls.length())
  for count in nulls {
    append_bits64(out, rows.to_uint64())
    append_bits64(out, count.to_uint64())
  }
  align(out, 8, after=4)
  pointer(out, batch + 20, out.length())
  append_i32(out, buffers.length())
  for buffer in buffers {
    append_bits64(out, buffer.offset.reinterpret_as_uint64())
    append_bits64(out, buffer.length.reinterpret_as_uint64())
  }
  finish_message(out)
}

///|
pub fn end_message() -> Bytes {
  b"\xff\xff\xff\xff\x00\x00\x00\x00"
}
