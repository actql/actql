///|
let private_file_projection_magic : Bytes = b"AQLPFP01"

///|
pub let local_memory_private_file_platform : Byte = b'\x03'

///|
// This packet is meaningful only in its original memory filesystem.
let memory_private_file_projection_magic : Bytes = b"AQLMFP01"

///|
fn decode_memory_private_file_projection_original(
  original : Bytes,
) -> PrivateFileProjectionOriginal? {
  decode_private_file_projection_record(
    original,
    memory_private_file_projection_magic,
    platform => platform == local_memory_private_file_platform,
  )
}

///|
let private_file_projection_field_count : Int32 = 12

///|
let private_file_projection_prefix : Int32 = 106

///|
let private_file_projection_name_limit : Int32 = 128

///|
priv struct PrivateFileProjectionOriginal {
  platform : Byte
  fields : FixedArray[UInt64]
  name : Bytes
}

///|
fn decode_private_file_projection_original(
  original : Bytes,
) -> PrivateFileProjectionOriginal? {
  decode_private_file_projection_record(
    original,
    private_file_projection_magic,
    platform => platform == 1 || platform == 2,
  )
}

///|
fn decode_private_file_projection_record(
  original : Bytes,
  magic : Bytes,
  accepts_platform : (Byte) -> Bool,
) -> PrivateFileProjectionOriginal? {
  let prefix = private_file_projection_prefix
  guard original.length() > prefix &&
    original.length() <= prefix + private_file_projection_name_limit &&
    original[:8].to_owned() == magic else {
    return None
  }
  let platform = original[8]
  let name_length = original[9].to_int()
  if !accepts_platform(platform) || name_length != original.length() - prefix {
    return None
  }
  let name = original[prefix:].to_owned()
  let text = @utf8.decode(name) catch { _ => return None }
  if !valid_object_name(text) {
    return None
  }
  let fields = FixedArray::makei(private_file_projection_field_count, index => {
    original.unsafe_read_uint64_be(10 + 8 * index)
  })
  if fields[7] == 0UL ||
    fields[7] > 8192UL ||
    fields[9] >= 1000000000UL ||
    fields[11] >= 1000000000UL {
    return None
  }
  Some({ platform, fields, name, })
}

///|
// Encode the same generation packet as the Native private descriptor owner.
#warnings("-unused_value")
fn encode_private_file_projection_original(
  original : PrivateFileProjectionOriginal,
  magic : Bytes,
) -> Bytes {
  Bytes::makei(private_file_projection_prefix + original.name.length(), index => {
    if index < 8 {
      magic[index]
    } else if index == 8 {
      original.platform
    } else if index == 9 {
      original.name.length().to_byte()
    } else if index < private_file_projection_prefix {
      let at = index - 10
      (original.fields[at / 8] >> (56 - 8 * (at % 8))).to_byte()
    } else {
      original.name[index - private_file_projection_prefix]
    }
  })
}

///|
/// Match only the configured name. File-generation and account checks remain
/// prerequisites of the physical owner.
pub fn private_file_projection_name_matches(
  original : Bytes,
  name : String,
) -> Bool {
  decode_private_file_projection_original(original) is Some(value) &&
  value.name == @utf8.encode(name)
}

///|
/// Inspect an already authenticated inventory entry without lending a file.
/// A different root, backend, name or inspection failure cannot prove absence.
pub fn Root::private_file_projection_is_absent(
  self : Root,
  original : Bytes,
  name : String,
  platform : Byte?,
) -> Result[Bool, NativeFilesystemIssue] {
  let decoded = if platform == Some(local_memory_private_file_platform) {
    decode_memory_private_file_projection_original(original)
  } else {
    decode_private_file_projection_original(original)
  }
  guard decoded is Some(facts) &&
    (platform is None || platform == Some(facts.platform)) &&
    facts.name == @utf8.encode(name) else {
    return Err(GenerationMismatch)
  }
  self
  .private_ownership()
  .bind(root => {
    guard root.device == facts.fields[0] && root.inode == facts.fields[1] else {
      return Err(GenerationMismatch)
    }
    self.inspect_generation(name).map(generation => generation is None)
  })
}

///|
fn comparable_private_file_projections(
  left : Bytes,
  right : Bytes,
) -> (PrivateFileProjectionOriginal, PrivateFileProjectionOriginal)? {
  match
    (
      decode_private_file_projection_original(left),
      decode_private_file_projection_original(right),
    ) {
    (Some(a), Some(b)) => Some((a, b))
    (None, None) =>
      match
        (
          decode_memory_private_file_projection_original(left),
          decode_memory_private_file_projection_original(right),
        ) {
        (Some(a), Some(b)) => Some((a, b))
        _ => None
      }
    _ => None
  }
}

///|
/// Compare file device and inode even when the two selected roots differ.
pub fn private_file_projection_same_file(left : Bytes, right : Bytes) -> Bool? {
  guard comparable_private_file_projections(left, right) is Some((left, right)) else {
    return None
  }
  Some(left.fields[2] == right.fields[2] && left.fields[3] == right.fields[3])
}

///|
/// Compare both the root and file device/inode pairs.
pub fn private_file_projection_same_root_and_file(
  left : Bytes,
  right : Bytes,
) -> Bool? {
  guard comparable_private_file_projections(left, right) is Some((left, right)) else {
    return None
  }
  Some(
    left.fields[0] == right.fields[0] &&
    left.fields[1] == right.fields[1] &&
    left.fields[2] == right.fields[2] &&
    left.fields[3] == right.fields[3],
  )
}

///|
/// The mechanism that lends a managed descriptor belongs to the Node backend.
#cfg(not(target="js"))
pub fn PrivateFileProjection::open_reader_with_custody(
  _self : Self,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err({ original_issue: UnsupportedTarget, reader: None, })
}

///|
#cfg(not(target="js"))
pub fn PrivateFileProjection::check_reader(
  _self : Self,
  _reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
