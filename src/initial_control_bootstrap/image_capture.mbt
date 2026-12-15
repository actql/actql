///|
#export_name("admit_startup_image_fact")
pub fn admit_startup_image_fact(
  bytes : Double,
  has_digest : () -> Bool,
) -> Bool {
  bytes >= 0.0 && has_digest()
}

///|
#export_name("admit_startup_image_release")
pub fn admit_startup_image_release(
  bytes : Double,
  has_digest : () -> Bool,
  version_length : () -> Double,
) -> Bool {
  guard admit_startup_image_fact(bytes, has_digest) else { return false }
  let length = version_length()
  length > 0.0 && length <= 256.0
}

///|
#export_name("select_startup_image_extent")
pub fn select_startup_image_extent(
  original_bytes : Double,
  release_bytes : Double,
  regular_file : Bool,
  is_size : (Double) -> Bool,
) -> Double {
  if !regular_file {
    -1.0
  } else if is_size(original_bytes) {
    original_bytes
  } else if release_bytes >= 0.0 && is_size(release_bytes) {
    release_bytes
  } else {
    -1.0
  }
}

///|
/// The port reads once at a time into its original backing. Hash only the
/// accepted prefix of each physical read. An empty read before the end is a
/// changed image, including when the original expected extent was valid.
#export_name("read_startup_image_extent")
pub fn read_startup_image_extent(
  size : Double,
  read_once : (Double, Double) -> Double,
  hash_prefix : (Double, Double) -> Unit,
) -> Bool {
  let mut offset = 0.0
  while offset < size {
    let remaining = size - offset
    let length = if remaining < 65536.0 { remaining } else { 65536.0 }
    let count = read_once(offset, length)
    guard count > 0.0 && count <= length else { return false }
    hash_prefix(offset, offset + count)
    offset += count
  }
  true
}

///|
#export_name("finish_startup_image_capture")
pub fn finish_startup_image_capture(
  bytes : Double,
  original_bytes : Double,
  release_bytes : Double,
  matches_original_digest : Bool,
  matches_release_digest : Bool,
  observed_eof : () -> Bool,
  inspect_generation : (((String) -> Bool) -> Bool) -> Bool,
) -> String {
  guard observed_eof() &&
    inspect_generation(matches => {
      matches("dev") &&
      matches("ino") &&
      matches("size") &&
      matches("mtimeNs") &&
      matches("ctimeNs")
    }) else {
    return "changed"
  }
  if bytes == original_bytes && matches_original_digest {
    if release_bytes < 0.0 {
      "unversioned"
    } else {
      "source"
    }
  } else if bytes == release_bytes && matches_release_digest {
    "release"
  } else {
    "changed"
  }
}
