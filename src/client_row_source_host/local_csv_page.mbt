///|
/// Closed Local CSV page from bounded, already acquired original file bytes.
#derive(Eq, Debug)
pub(all) enum LocalCsvPageIssue {
  InvalidLocalCsvLimits
  InvalidLocalCsvColumns
  InvalidLocalCsvKey
  InvalidLocalCsvHeader
  InvalidLocalCsvWidth
  InvalidLocalCsvQuote
  InvalidLocalCsvSeparator
  InvalidLocalCsvEncoding
  InvalidLocalCsvValue
  InvalidLocalCsvInt64
  DuplicateLocalCsvKey
  LocalCsvBytesLimit
  LocalCsvFieldLimit
  LocalCsvRowsLimit
  LocalFilesPageBytesLimit
}

///|
/// Preserve the Local Source refusal code at each installed Host boundary.
pub fn local_csv_page_issue_code(issue : LocalCsvPageIssue) -> String {
  match issue {
    InvalidLocalCsvLimits => "InvalidLocalCsvLimits"
    InvalidLocalCsvColumns => "InvalidLocalCsvColumns"
    InvalidLocalCsvKey => "InvalidLocalCsvKey"
    InvalidLocalCsvHeader => "InvalidLocalCsvHeader"
    InvalidLocalCsvWidth => "InvalidLocalCsvWidth"
    InvalidLocalCsvQuote => "InvalidLocalCsvQuote"
    InvalidLocalCsvSeparator => "InvalidLocalCsvSeparator"
    InvalidLocalCsvEncoding => "InvalidLocalCsvEncoding"
    InvalidLocalCsvValue => "InvalidLocalCsvValue"
    InvalidLocalCsvInt64 => "InvalidLocalCsvInt64"
    DuplicateLocalCsvKey => "DuplicateLocalCsvKey"
    LocalCsvBytesLimit => "LocalCsvBytesLimit"
    LocalCsvFieldLimit => "LocalCsvFieldLimit"
    LocalCsvRowsLimit => "LocalCsvRowsLimit"
    LocalFilesPageBytesLimit => "LocalFilesPageBytesLimit"
  }
}

///|
priv struct LocalCsvCursor {
  bytes : Bytes
  mut offset : Int32
  width : Int32
  max_field_bytes : Int32
}

///|
fn read_local_csv_field(
  cursor : LocalCsvCursor,
) -> Result[String, LocalCsvPageIssue] {
  let bytes = cursor.bytes
  let length = bytes.length()
  let quoted = cursor.offset < length && bytes[cursor.offset] == b'"'
  if quoted {
    cursor.offset += 1
  }
  let start = cursor.offset
  let end = if quoted {
    for offset = cursor.offset {
      if offset == length {
        return Err(InvalidLocalCsvQuote)
      }
      if bytes[offset] != b'"' {
        continue offset + 1
      }
      if offset - start > cursor.max_field_bytes {
        return Err(LocalCsvFieldLimit)
      }
      if offset + 1 < length && bytes[offset + 1] == b'"' {
        continue offset + 2
      }
      cursor.offset = offset + 1
      break offset
    }
  } else {
    while cursor.offset < length {
      match bytes[cursor.offset] {
        b',' | b'\n' | b'\r' => break
        b'"' => return Err(InvalidLocalCsvQuote)
        _ => ()
      }
      if cursor.offset - start == cursor.max_field_bytes {
        return Err(LocalCsvFieldLimit)
      }
      cursor.offset += 1
    }
    cursor.offset
  }
  let text = @utf8.decode(bytes[start:end]) catch {
    _ => return Err(InvalidLocalCsvEncoding)
  }
  if text.contains("\u0000") {
    return Err(InvalidLocalCsvValue)
  }
  Ok(if quoted { text.replace_all(old="\"\"", new="\"") } else { text })
}

///|
fn read_local_csv_record(
  cursor : LocalCsvCursor,
) -> Result[Array[String], LocalCsvPageIssue] {
  let fields : Array[String] = []
  while true {
    if fields.length() == cursor.width {
      return Err(InvalidLocalCsvWidth)
    }
    match read_local_csv_field(cursor) {
      Ok(field) => fields.push(field)
      Err(issue) => return Err(issue)
    }
    if cursor.offset == cursor.bytes.length() {
      break
    }
    let separator = cursor.bytes[cursor.offset]
    cursor.offset += 1
    match separator {
      b',' => continue
      b'\n' => break
      b'\r' if cursor.offset < cursor.bytes.length() &&
        cursor.bytes[cursor.offset] == b'\n' => {
        cursor.offset += 1
        break
      }
      _ => return Err(InvalidLocalCsvSeparator)
    }
  }
  if fields.length() != cursor.width {
    return Err(InvalidLocalCsvWidth)
  }
  Ok(fields)
}

///|
/// Preserve the complete page's typed values and exact key uniqueness. The
/// File Source owner reserves the original raw buffer and page workspace and
/// admits the returned wire through the same RowRun.
pub fn encode_local_csv_page(
  bytes : Bytes,
  column_names : Array[String],
  integer_columns : Array[Bool],
  keys : Array[String],
  max_bytes : Int32,
  max_field_bytes : Int32,
  max_rows : Int32,
  max_page_bytes : Int32,
) -> Result[String, LocalCsvPageIssue] {
  let page = Ref("")
  visit_local_csv_pages(
    bytes,
    column_names,
    integer_columns,
    keys,
    max_bytes,
    max_field_bytes,
    max_rows,
    max_page_bytes,
    max_rows,
    wire => {
      page.val = wire
      Ok(())
    },
    issue => issue,
    single_page=true,
  ).map(_ => page.val)
}

///|
// Split only at validated record boundaries. Header, row count and key
// uniqueness belong to the file and survive every logical page.
fn[E] visit_local_csv_pages(
  bytes : Bytes,
  column_names : Array[String],
  integer_columns : Array[Bool],
  keys : Array[String],
  max_bytes : Int32,
  max_field_bytes : Int32,
  max_rows : Int32,
  max_page_bytes : Int32,
  rows_per_page : Int32,
  deliver : (String) -> Result[Unit, E],
  refuse : (LocalCsvPageIssue) -> E,
  single_page~ : Bool = false,
) -> Result[Int32, E] {
  if max_bytes <= 0 || max_field_bytes <= 0 || max_rows <= 0 {
    return Err(refuse(InvalidLocalCsvLimits))
  }
  if bytes.length() > max_bytes {
    return Err(refuse(LocalCsvBytesLimit))
  }
  let width = column_names.length()
  if width == 0 || width != integer_columns.length() {
    return Err(refuse(InvalidLocalCsvColumns))
  }
  let declared : Map[String, Bool] = Map([])
  for index in 0..<width {
    let name = column_names[index]
    if name.is_empty() || name.contains("\u0000") || declared.contains(name) {
      return Err(refuse(InvalidLocalCsvColumns))
    }
    declared[name] = integer_columns[index]
  }
  let offset = if bytes.length() >= 3 &&
    bytes[0] == 0xef &&
    bytes[1] == 0xbb &&
    bytes[2] == 0xbf {
    3
  } else {
    0
  }
  if offset == bytes.length() {
    return Err(refuse(InvalidLocalCsvHeader))
  }
  let cursor = { bytes, offset, width, max_field_bytes, }
  let header = match read_local_csv_record(cursor) {
    Ok(value) => value
    Err(issue) => return Err(refuse(issue))
  }
  let header_positions : Map[String, Int32] = Map([])
  let exact_integers : Array[Bool] = []
  for index in 0..<width {
    let name = header[index]
    guard declared.get(name) is Some(integer) &&
      !header_positions.contains(name) else {
      return Err(refuse(InvalidLocalCsvHeader))
    }
    header_positions[name] = index
    exact_integers.push(integer)
  }
  let key_fields : Array[Int32] = []
  for key in keys {
    guard header_positions.get(key) is Some(index) &&
      !key_fields.contains(index) else {
      return Err(refuse(InvalidLocalCsvKey))
    }
    key_fields.push(index)
  }
  let observed_keys : Map[String, Unit] = Map([])
  let mut page = StringBuilder()
  page.write_char('[')
  let mut count = 0
  let mut page_rows = 0
  let mut used_bytes = 2
  while cursor.offset < bytes.length() {
    let record = match read_local_csv_record(cursor) {
      Ok(value) => value
      Err(issue) => return Err(refuse(issue))
    }
    if count == max_rows {
      return Err(refuse(LocalCsvRowsLimit))
    }
    let row : Map[String, Json] = Map([])
    for index in 0..<width {
      let text = record[index]
      if exact_integers[index] &&
        (text.length() > 20 || @scalar.read_decimal_int64(text) is Err(_)) {
        return Err(refuse(InvalidLocalCsvInt64))
      }
      row[header[index]] = Json::string(text)
    }
    if !key_fields.is_empty() {
      let identity = Json::array(
        key_fields.map(index => Json::string(record[index])),
      ).stringify()
      if observed_keys.contains(identity) {
        return Err(refuse(DuplicateLocalCsvKey))
      }
      observed_keys[identity] = ()
    }
    let row_wire = Json::object(row).stringify()
    guard rows_per_page > 0 &&
      max_page_bytes >= 2 &&
      @scalar.admit_utf8_length(row_wire, max_page_bytes - 2) is Ok(row_bytes) else {
      return Err(refuse(LocalFilesPageBytesLimit))
    }
    if page_rows > 0 &&
      (page_rows == rows_per_page || row_bytes >= max_page_bytes - used_bytes) {
      if single_page {
        return Err(refuse(LocalFilesPageBytesLimit))
      }
      page.write_char(']')
      match deliver(page.to_string()) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      page = StringBuilder()
      page.write_char('[')
      page_rows = 0
      used_bytes = 2
    }
    if page_rows > 0 {
      page.write_char(',')
      used_bytes += 1
    }
    page.write_string(row_wire)
    used_bytes += row_bytes
    page_rows += 1
    count += 1
  }
  if used_bytes > max_page_bytes {
    return Err(refuse(LocalFilesPageBytesLimit))
  }
  page.write_char(']')
  deliver(page.to_string()).map(_ => count)
}
