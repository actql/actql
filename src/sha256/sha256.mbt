///|
let initial_state : FixedArray[UInt32] = [
  0x6a09e667U, 0xbb67ae85U, 0x3c6ef372U, 0xa54ff53aU, 0x510e527fU, 0x9b05688cU, 0x1f83d9abU,
  0x5be0cd19U,
]

///|
let round_constants : FixedArray[UInt32] = [
  0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U, 0x923f82a4U,
  0xab1c5ed5U, 0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U, 0x72be5d74U, 0x80deb1feU,
  0x9bdc06a7U, 0xc19bf174U, 0xe49b69c1U, 0xefbe4786U, 0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU,
  0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU, 0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U,
  0xc6e00bf3U, 0xd5a79147U, 0x06ca6351U, 0x14292967U, 0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU,
  0x53380d13U, 0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U, 0xa2bfe8a1U, 0xa81a664bU,
  0xc24b8b70U, 0xc76c51a3U, 0xd192e819U, 0xd6990624U, 0xf40e3585U, 0x106aa070U, 0x19a4c116U,
  0x1e376c08U, 0x2748774cU, 0x34b0bcb5U, 0x391c0cb3U, 0x4ed8aa4aU, 0x5b9cca4fU, 0x682e6ff3U,
  0x748f82eeU, 0x78a5636fU, 0x84c87814U, 0x8cc70208U, 0x90befffaU, 0xa4506cebU, 0xbef9a3f7U,
  0xc67178f2U,
]

///|
fn rotate_right(value : UInt32, bits : Int32) -> UInt32 {
  (value >> bits) | (value << (32 - bits))
}

///|
fn block_word(input : FixedArray[Byte], offset : Int32) -> UInt32 {
  // The caller reads one of the 16 words in the 64-byte block.
  (input.unsafe_get(offset).to_uint() << 24) |
  (input.unsafe_get(offset + 1).to_uint() << 16) |
  (input.unsafe_get(offset + 2).to_uint() << 8) |
  input.unsafe_get(offset + 3).to_uint()
}

///|
/// Incremental SHA-256 state with one 64-byte block and a fixed word schedule.
struct Hasher {
  state : FixedArray[UInt32]
  words : FixedArray[UInt32]
  block : FixedArray[Byte]
  mut used : Int32
  mut length : UInt64
  mut closed : Bool
}

///|
#derive(Debug)
pub(all) suberror HashFailure {
  ClosedHasher
  MessageTooLong
  InvalidAsciiRange
}

///|
/// Creates a single-use incremental state. Updates retain no input buffers.
pub fn hasher() -> Hasher {
  {
    state: initial_state.copy(),
    words: FixedArray::make(64, 0U),
    block: FixedArray::make(64, 0x00),
    used: 0,
    length: 0UL,
    closed: false,
  }
}

///|
fn compress(h : Hasher) -> Unit {
  for index = 0; index < 16; index = index + 1 {
    h.words.unsafe_set(index, block_word(h.block, index * 4))
  }
  compress_words(h)
}

///|
fn compress_words(h : Hasher) -> Unit {
  let state = h.state
  let words = h.words
  let mut a = state[0]
  let mut b = state[1]
  let mut c = state[2]
  let mut d = state[3]
  let mut e = state[4]
  let mut f = state[5]
  let mut g = state[6]
  let mut h = state[7]
  // The block loader fills words 0 through 15. Each later round extends
  // the schedule by one word using only earlier indices in the same buffer.
  for index = 0; index < 64; index = index + 1 {
    let word = if index < 16 {
      words.unsafe_get(index)
    } else {
      let earlier = words.unsafe_get(index - 15)
      let later = words.unsafe_get(index - 2)
      let s0 = rotate_right(earlier, 7) ^
        rotate_right(earlier, 18) ^
        (earlier >> 3)
      let s1 = rotate_right(later, 17) ^ rotate_right(later, 19) ^ (later >> 10)
      let next = words.unsafe_get(index - 16) +
        s0 +
        words.unsafe_get(index - 7) +
        s1
      words.unsafe_set(index, next)
      next
    }
    let sigma1 = rotate_right(e, 6) ^ rotate_right(e, 11) ^ rotate_right(e, 25)
    let choose = (e & f) ^ (e.lnot() & g)
    let temp1 = h + sigma1 + choose + round_constants.unsafe_get(index) + word
    let sigma0 = rotate_right(a, 2) ^ rotate_right(a, 13) ^ rotate_right(a, 22)
    let majority = (a & b) ^ (a & c) ^ (b & c)
    let temp2 = sigma0 + majority
    h = g
    g = f
    f = e
    e = d + temp1
    d = c
    c = b
    b = a
    a = temp1 + temp2
  }
  state[0] = state[0] + a
  state[1] = state[1] + b
  state[2] = state[2] + c
  state[3] = state[3] + d
  state[4] = state[4] + e
  state[5] = state[5] + f
  state[6] = state[6] + g
  state[7] = state[7] + h
}

///|
fn append(h : Hasher, byte : Byte) -> Unit {
  h.block[h.used] = byte
  h.used += 1
  if h.used == 64 {
    compress(h)
    h.used = 0
  }
}

///|
fn admit_length(h : Hasher, length : UInt64) -> Unit raise HashFailure {
  if h.closed {
    raise ClosedHasher
  }
  // SHA-256 encodes the original bit length in 64 bits.
  if length > 0x1fffffffffffffffUL - h.length {
    h.closed = true
    raise MessageTooLong
  }
  h.length += length
}

///|
/// Adds bytes without copying the complete input. Length overflow closes the state.
pub fn update(h : Hasher, input : Bytes) -> Unit raise HashFailure {
  admit_length(h, input.length().to_uint64())
  absorb(h, input, input.length())
}

///|
fn absorb(h : Hasher, input : Bytes, end : Int32) -> Unit {
  let mut offset = 0
  // Complete a buffered partial block before reading full blocks directly.
  while h.used != 0 && offset < end {
    append(h, input[offset])
    offset += 1
  }
  // `end` is within the input. The loop admits a full 64-byte block
  // before addressing its 16 words.
  while end - offset >= 64 {
    for index = 0; index < 16; index = index + 1 {
      let start = offset + index * 4
      h.words.unsafe_set(index, input.unsafe_read_uint32_be(start))
    }
    compress_words(h)
    offset += 64
  }
  while offset < end {
    append(h, input[offset])
    offset += 1
  }
}

///|
pub fn update_byte(h : Hasher, byte : Byte) -> Unit raise HashFailure {
  admit_length(h, 1UL)
  append(h, byte)
}

///|
/// Adds a checked ASCII span with one length admission. The UTF-16 code units
/// are the UTF-8 bytes only when every unit is ASCII. A malformed span closes
/// the hasher so a partially absorbed input cannot be finalized as valid.
pub fn update_ascii_range(
  h : Hasher,
  input : String,
  start : Int32,
  end : Int32,
) -> Unit raise HashFailure {
  if h.closed {
    raise ClosedHasher
  }
  if start < 0 || end < start || end > input.length() {
    h.closed = true
    raise InvalidAsciiRange
  }
  let length = end - start
  admit_length(h, length.to_uint64())
  let used = h.used
  if length < 64 - used {
    // The span cannot complete this block. Keep the same left-to-right
    // ASCII admission and record the accepted prefix if a unit is rejected.
    for offset in 0..<length {
      let unit = input[start + offset].to_int()
      if unit >= 128 {
        h.used = used + offset
        h.closed = true
        raise InvalidAsciiRange
      }
      h.block[used + offset] = unit.to_byte()
    }
    h.used = used + length
    return
  }
  let mut index = start
  while h.used != 0 && index < end {
    let unit = input[index].to_int()
    if unit >= 128 {
      h.closed = true
      raise InvalidAsciiRange
    }
    append(h, unit.to_byte())
    index += 1
  }
  // The range check above and the full-block guard bound each code-unit read.
  while end - index >= 64 {
    for word in 0..<16 {
      let offset = index + word * 4
      let first = input.unsafe_get(offset).to_int()
      let second = input.unsafe_get(offset + 1).to_int()
      let third = input.unsafe_get(offset + 2).to_int()
      let fourth = input.unsafe_get(offset + 3).to_int()
      // UTF-16 units are nonnegative. The combined high bits reject any
      // non-ASCII unit before this word is absorbed; a failed state stays closed.
      if (first | second | third | fourth) >= 128 {
        h.closed = true
        raise InvalidAsciiRange
      }
      h.words.unsafe_set(
        word,
        (first.reinterpret_as_uint() << 24) |
        (second.reinterpret_as_uint() << 16) |
        (third.reinterpret_as_uint() << 8) |
        fourth.reinterpret_as_uint(),
      )
    }
    compress_words(h)
    index += 64
  }
  while index < end {
    let unit = input[index].to_int()
    if unit >= 128 {
      h.closed = true
      raise InvalidAsciiRange
    }
    append(h, unit.to_byte())
    index += 1
  }
}

///|
fn finish_bytes(h : Hasher) -> Bytes {
  let bit_length = h.length * 8UL
  append(h, 0x80)
  while h.used != 56 {
    append(h, 0x00)
  }
  for byte in bit_length.to_be_bytes() {
    append(h, byte)
  }
  h.closed = true
  let output : Array[Byte] = []
  for word in h.state {
    output.push((word >> 24).to_byte())
    output.push((word >> 16).to_byte())
    output.push((word >> 8).to_byte())
    output.push(word.to_byte())
  }
  Bytes::from_array(output)
}

///|
/// Finalizes the digest and closes the state; subsequent updates or finishes fail.
pub fn finish_digest(h : Hasher) -> Bytes raise HashFailure {
  if h.closed {
    raise ClosedHasher
  }
  finish_bytes(h)
}

///|
pub fn hex_bytes(bytes : Bytes) -> String {
  let builder = StringBuilder(capacity=64)
  let digits : FixedArray[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  for byte in bytes {
    // Emit exactly two lowercase digits without allocating a temporary
    // StringBuilder and String for each of the 32 digest bytes.
    let value = byte.to_int()
    builder.write_char(digits[value >> 4])
    builder.write_char(digits[value & 15])
  }
  builder.to_string()
}

///|
pub fn finish_hex(h : Hasher) -> String raise HashFailure {
  hex_bytes(finish_digest(h))
}

///|
/// One-shot hashing uses the same fixed-size block state without copying input.
pub fn digest(input : Bytes) -> Bytes {
  digest_prefix(input, input.length())
}

///|
fn digest_prefix(input : Bytes, length : Int32) -> Bytes {
  let h = hasher()
  h.length = length.to_uint64()
  absorb(h, input, length)
  finish_bytes(h)
}

///|
pub fn hex(input : Bytes) -> String {
  hex_bytes(digest(input))
}

///|
/// Hash only the initialized prefix of a bounded backing, without slicing or
/// copying that backing. Invalid extents cannot produce a digest.
pub fn hex_prefix(input : Bytes, length : Int32) -> String? {
  guard length >= 0 && length <= input.length() else { return None }
  Some(hex_bytes(digest_prefix(input, length)))
}

///|
/// A text encoding failure at a zero-based UTF-16 code-unit offset.
#derive(Eq, Debug)
pub(all) enum TextEncodingError {
  UnpairedSurrogate(Int32)
}

///|
fn utf8_scalar_width(scalar : Int32) -> UInt64 {
  if scalar < 0x80 {
    1UL
  } else if scalar < 0x800 {
    2UL
  } else if scalar < 0x10000 {
    3UL
  } else {
    4UL
  }
}

///|
fn append_utf8_scalar(h : Hasher, scalar : Int32) -> Unit {
  if scalar < 0x80 {
    append(h, scalar.to_byte())
  } else if scalar < 0x800 {
    append(h, (0xc0 | (scalar >> 6)).to_byte())
    append(h, (0x80 | (scalar & 63)).to_byte())
  } else if scalar < 0x10000 {
    append(h, (0xe0 | (scalar >> 12)).to_byte())
    append(h, (0x80 | ((scalar >> 6) & 63)).to_byte())
    append(h, (0x80 | (scalar & 63)).to_byte())
  } else {
    append(h, (0xf0 | (scalar >> 18)).to_byte())
    append(h, (0x80 | ((scalar >> 12) & 63)).to_byte())
    append(h, (0x80 | ((scalar >> 6) & 63)).to_byte())
    append(h, (0x80 | (scalar & 63)).to_byte())
  }
}

///|
/// Absorb one already admitted Unicode scalar without constructing an
/// intermediate String or Bytes. The original message length owns the charge.
pub fn update_utf8_scalar(h : Hasher, value : Char) -> Unit raise HashFailure {
  let scalar = value.to_int()
  admit_length(h, utf8_scalar_width(scalar))
  append_utf8_scalar(h, scalar)
}

///|
/// Hashes the UTF-8 encoding without Unicode or newline normalization.
/// Input must represent Unicode scalar values. Unpaired surrogates are rejected
/// without returning a digest, rather than replaced or passed to a backend that may panic.
pub fn text_hex(input : String) -> Result[String, TextEncodingError] {
  let h = hasher()
  let mut index = 0
  while index < input.length() {
    let unit = input[index].to_int()
    let scalar = if unit >= 0xD800 && unit <= 0xDBFF {
      if index + 1 >= input.length() {
        return Err(UnpairedSurrogate(index))
      }
      let low = input[index + 1].to_int()
      if low < 0xDC00 || low > 0xDFFF {
        return Err(UnpairedSurrogate(index))
      }
      index = index + 2
      0x10000 + ((unit - 0xD800) << 10) + low - 0xDC00
    } else if unit >= 0xDC00 && unit <= 0xDFFF {
      return Err(UnpairedSurrogate(index))
    } else {
      index = index + 1
      unit
    }
    append_utf8_scalar(h, scalar)
    h.length += utf8_scalar_width(scalar)
  }
  Ok(hex_bytes(finish_bytes(h)))
}
