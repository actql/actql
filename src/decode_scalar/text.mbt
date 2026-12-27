///|
#derive(Debug, Eq)
pub(all) enum Utf8AdmissionIssue {
  InvalidLimit
  LimitExceeded
  MalformedUtf16(Int32)
}

///|
/// Optional projection of the typed result; all rejection reasons become None.
pub fn utf8_length_within(text : String, limit : Int32) -> Int32? {
  if text.length() > limit {
    return None
  }
  let prefix = ascii_prefix_length(text)
  if prefix == text.length() {
    return Some(prefix)
  }
  match
    scan_utf8_suffix(text, limit.to_int64(), 2147483647, Int64::to_int, prefix) {
    Ok(bytes) => Some(bytes)
    Err(_) => None
  }
}

///|
/// Exact raw UTF-8 byte length without normalization or byte allocation.
/// Counts the preserved scalar value; identifier normalization is a separate contract.
/// Error order: invalid limit, whole-string UTF-16 lower bound, then the first
/// malformed scalar or byte overflow encountered in a left-to-right scan.
pub fn admit_utf8_length(
  text : String,
  limit : Int32,
) -> Result[Int32, Utf8AdmissionIssue] {
  scan_utf8_length(text, limit.to_int64(), 2147483647, Int64::to_int)
}

///|
/// Same scan and error order as the Int API, without narrowing the allowance.
pub fn admit_utf8_length64(
  text : String,
  limit : Int64,
) -> Result[Int64, Utf8AdmissionIssue] {
  admit_utf8_window(text, limit, 2147483647)
}

///|
/// Use bounded Int accounting windows and an Int64 balance. Windows never split
/// or copy text and never perform their own UTF-16-length early rejection.
/// Refilling the accounting window cannot change which input error is reported.
/// Small windows let tests exercise refills without multi-gigabyte strings.
/// A window must fit one complete scalar, whose UTF-8 width is at most four bytes.
fn admit_utf8_window(
  text : String,
  limit : Int64,
  window : Int32,
) -> Result[Int64, Utf8AdmissionIssue] {
  scan_utf8_length(text, limit, window, x => x)
}

///|
fn[Length] scan_utf8_length(
  text : String,
  limit : Int64,
  window : Int32,
  length : (Int64) -> Length,
) -> Result[Length, Utf8AdmissionIssue] {
  if limit < 0 || window < 4 {
    return Err(InvalidLimit)
  }
  if text.length().to_int64() > limit {
    return Err(LimitExceeded)
  }
  // ASCII has the same UTF-16 and UTF-8 length. Account for its prefix in
  // whole windows and continue the scalar scan at the first non-ASCII unit.
  let ascii_index = ascii_prefix_length(text)
  if ascii_index == text.length() {
    return Ok(length(ascii_index.to_int64()))
  }
  scan_utf8_suffix(text, limit, window, length, ascii_index)
}

///|
fn ascii_prefix_length(text : String) -> Int32 {
  let mut ascii_index = 0
  while ascii_index < text.length() && text[ascii_index].to_int() < 0x80 {
    ascii_index += 1
  }
  ascii_index
}

///|
// The caller checked the UTF-16 lower bound and scanned the ASCII prefix.
fn[Length] scan_utf8_suffix(
  text : String,
  limit : Int64,
  window : Int32,
  length : (Int64) -> Length,
  ascii_index : Int32,
) -> Result[Length, Utf8AdmissionIssue] {
  let consumed = ascii_index / window * window
  let mut remaining = limit - consumed.to_int64()
  let mut allowance = if remaining > window.to_int64() {
    window
  } else {
    remaining.to_int()
  }
  let mut used = ascii_index - consumed
  let mut index = ascii_index
  while index < text.length() {
    let (next, width) = match utf8_scalar_extent(text, index) {
      Ok(extent) => extent
      Err(issue) => return Err(issue)
    }
    if width > allowance - used {
      remaining -= used.to_int64()
      used = 0
      allowance = if remaining > window.to_int64() {
        window
      } else {
        remaining.to_int()
      }
      if width > allowance {
        return Err(LimitExceeded)
      }
    }
    used += width
    index = next
  }
  Ok(length(limit - remaining + used.to_int64()))
}

///|
/// Check a bounded ASCII identifier used in a field or resource diagnostic.
pub fn ascii_identifier_within(name : String, limit : Int32) -> Bool {
  if name.is_empty() || name.length() > limit {
    return false
  }
  let mut first = true
  for character in name.iter() {
    if first {
      if !((character >= 'a' && character <= 'z') ||
        (character >= 'A' && character <= 'Z') ||
        character == '_') {
        return false
      }
      first = false
      continue
    }
    if !((character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9') ||
      character == '_') {
      return false
    }
  }
  true
}
