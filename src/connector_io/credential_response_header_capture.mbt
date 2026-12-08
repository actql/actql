///|
struct CredentialResponseHeaderCapture {
  declaration : CredentialResponseHeaderNames
  fields : Array[(Int32, StringBuilder)]
  mut receive_fields : Bool
  mut last_field : Int32
  mut extent : Int32
  mut overflow : Bool
}

///|
pub fn CredentialResponseHeaderNames::capture(
  self : CredentialResponseHeaderNames,
) -> CredentialResponseHeaderCapture {
  {
    declaration: self,
    fields: [],
    receive_fields: false,
    last_field: -1,
    extent: 0,
    overflow: false,
  }
}

///|
fn header_delimiter(
  line : Bytes,
  start : Int32,
  end : Int32,
  delimiter : Byte,
) -> Int32 {
  for index in start..<end {
    if line[index] == delimiter {
      return index
    }
  }
  -1
}

///|
fn append_header_octets(
  text : StringBuilder,
  line : Bytes,
  start : Int32,
  end : Int32,
) -> Unit {
  // HTTP field values retain the original Latin-1 octet projection.
  for index in start..<end {
    text.write_char(line[index].to_int().unsafe_to_char())
  }
}

///|
fn header_space(value : Byte) -> Bool {
  value == b' ' || value == b'\t'
}

///|
/// Each line is delivered by the original HTTP exchange, including status
/// lines, interim responses and trailers. Only the final block is publishable.
pub fn CredentialResponseHeaderCapture::accept(
  self : CredentialResponseHeaderCapture,
  line : Bytes,
) -> Unit {
  let mut end = line.length()
  if end > 0 && line[end - 1] == b'\n' {
    end -= 1
  }
  if end > 0 && line[end - 1] == b'\r' {
    end -= 1
  }
  if end >= 5 &&
    line[0] == b'H' &&
    line[1] == b'T' &&
    line[2] == b'T' &&
    line[3] == b'P' &&
    line[4] == b'/' {
    let space = header_delimiter(line, 5, end, b' ')
    self.fields.clear()
    self.last_field = -1
    self.extent = 0
    self.overflow = false
    self.receive_fields = space >= 0 &&
      end - space >= 4 &&
      line[space + 1] >= b'2' &&
      line[space + 1] <= b'9'
    return
  }
  if end == 0 {
    self.receive_fields = false
  }
  if !self.receive_fields || self.overflow {
    return
  }
  let continuation = header_space(line[0])
  let mut start = 0
  let mut name_index = -1
  if continuation {
    if self.last_field < 0 {
      return
    }
  } else {
    self.last_field = -1
    let colon = header_delimiter(line, 0, end, b':')
    if colon < 0 {
      return
    }
    let name = StringBuilder()
    append_header_octets(name, line, 0, colon)
    guard self.declaration.names.search(name.to_string().to_lower())
      is Some(index) else {
      return
    }
    name_index = index
    start = colon + 1
  }
  while start < end && header_space(line[start]) {
    start += 1
  }
  while end > start && header_space(line[end - 1]) {
    end -= 1
  }
  let added = end - start + (if continuation { 1 } else { 3 })
  if added > 4 * CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES - 2 - self.extent ||
    header_delimiter(line, start, end, b'\x00') >= 0 {
    self.overflow = true
    return
  }
  let value = if continuation {
    let text = self.fields[self.last_field].1
    text.write_char(' ')
    text
  } else {
    let text = StringBuilder()
    self.last_field = self.fields.length()
    self.fields.push((name_index, text))
    text
  }
  append_header_octets(value, line, start, end)
  self.extent += added
}

///|
pub fn CredentialResponseHeaderCapture::observed(
  self : CredentialResponseHeaderCapture,
) -> Array[CredentialObservedHeader]? {
  if self.overflow {
    return None
  }
  self.declaration.observe(
    self.fields.map(entry => (entry.0, entry.1.to_string())),
  )
}
