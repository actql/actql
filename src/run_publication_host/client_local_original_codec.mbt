///|
#derive(Eq, Debug)
pub(all) enum ClientLocalOriginalCodecIssue {
  Encoding
  InvalidOriginal
  ConfigurationLimit
}

///|
/// Pure encoding of the existing ordered Local custody preimages.
/// Raw bodies are metadata, not adopted/current evidence or an Allow decision.
pub fn client_local_original_record_body(
  fields : Array[(String, String)],
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  let writer = @encode.writer(8192, 64, 4) catch { _ => return Err(Encoding) }
  try {
    @encode.begin_object(writer)
    for field in fields {
      @encode.key(writer, field.0)
      @encode.string_value(writer, field.1)
    }
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Decode only the original closed, canonically ordered raw string fields.
/// This preserves Native's limits and rejects normalized or repaired copies.
pub fn client_local_original_record_fields(
  body : Bytes,
  keys : Array[String],
) -> Result[Array[String], ClientLocalOriginalCodecIssue] {
  client_local_original_record_fields_with_optional(body, keys, None).map(pair => {
    pair.0
  })
}

///|
fn client_local_original_record_fields_with_optional(
  body : Bytes,
  keys : Array[String],
  optional_key : String?,
) -> Result[(Array[String], String?), ClientLocalOriginalCodecIssue] {
  let value = match
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 8192,
      max_nodes: 64,
      max_depth: 4,
    }) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let cursor = match
    @decode.admit(value, {
      max_nodes: 64,
      max_depth: 4,
      max_string_bytes: 4096,
      max_total_string_bytes: 8192,
    }) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let allowed = match optional_key {
    None => keys
    Some(key) => {
      let allowed = keys.copy()
      allowed.push(key)
      allowed
    }
  }
  let object = match @decode.closed_object(cursor, allowed) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let fields : Array[String] = []
  for key in keys {
    guard @decode.lookup(object, key) is Some(value) &&
      @decode.text(value) is Ok(text) else {
      return Err(InvalidOriginal)
    }
    fields.push(text)
  }
  let pairs = keys.mapi((i, key) => (key, fields[i]))
  let optional = match optional_key {
    Some(key) if @decode.lookup(object, key) is Some(value) => {
      guard @decode.text(value) is Ok(text) else { return Err(InvalidOriginal) }
      pairs.push((key, text))
      Some(text)
    }
    _ => None
  }
  let encoded = match client_local_original_record_body(pairs) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if encoded != body {
    return Err(InvalidOriginal)
  }
  Ok((fields, optional))
}

///|
/// Original selected-file facts; neither a filename nor a CID grants access.
pub(all) struct ClientLocalOriginalConfigurationFile {
  content_cid : String
  device : UInt64
  inode : UInt64
  name : String
  size : Int64
}

///|
pub(all) struct ClientLocalOriginalManagedRoot {
  device : UInt64
  inode : UInt64
  path : String
}

///|
/// The ordinary Native installer admits two Task bindings in one selection.
pub fn client_local_model_configuration_limit() -> Int32 {
  2
}

///|
/// Per binding, at most eleven nonsecret originals are selected. Shared
/// Provider evidence may occupy the same file in multiple bindings.
pub fn client_local_model_configuration_file_limit(bindings : Int32) -> Int32 {
  11 *
  Int32::max(0, Int32::min(bindings, client_local_model_configuration_limit()))
}

///|
const CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES : Int32 = 8192

///|
// The shortest file object still has five keys and three decimal digits.
let client_local_manifest_minimum_file_bytes : Int32 = (
  #|{"content_cid":"","device":"0","inode":"0","name":"","size":"0"}
).length()

///|
/// Bound the writer inventory by its encoded byte envelope before reading
/// installation files. The writer checks the actual names and generations.
pub fn client_local_configuration_manifest_limits(
  files : Int32,
  funded~ : Bool = false,
) -> (Int32, Int32, Int32)? {
  let maximum = if funded {
    CLIENT_RUN_JOURNAL_BODY_BYTES
  } else {
    CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES
  }
  let minimum_bytes = files.to_int64() *
    client_local_manifest_minimum_file_bytes.to_int64()
  if files < 0 || minimum_bytes > maximum.to_int64() {
    return None
  }
  Some((maximum, 7 + 6 * files, 4))
}

///|
/// Encode the original Native selection order and domain without doing I/O.
/// The Host's existing selection Owner validates names, pins files and roots,
/// and retains exact bytes. This codec cannot establish those physical facts.
pub fn client_local_configuration_selection_body(
  files : Array[ClientLocalOriginalConfigurationFile],
  managed : ClientLocalOriginalManagedRoot?,
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  encode_local_settings_manifest(files, managed, None)
}

///|
fn encode_local_settings_manifest(
  files : Array[ClientLocalOriginalConfigurationFile],
  managed : ClientLocalOriginalManagedRoot?,
  fund : ((Int32, Int32, Int32, Bool) -> Bool)?,
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  guard client_local_configuration_manifest_limits(
      files.length(),
      funded=fund is Some(_),
    )
    is Some((maximum, nodes, depth)) else {
    return Err(ConfigurationLimit)
  }
  try {
    let (bytes, nodes, depth) = match fund {
      None => (maximum, nodes, depth)
      Some(prepare) => {
        guard prepare(0, nodes, depth, false) else {
          return Err(ConfigurationLimit)
        }
        let measurement = @encode.measuring_writer(maximum, nodes, depth)
        write_local_settings_manifest(measurement, files, managed)
        let (bytes, values, nesting) = @encode.finish_measurement_usage(
          measurement,
        )
        guard prepare(bytes, values, nesting, true) else {
          return Err(ConfigurationLimit)
        }
        (bytes, values, nesting)
      }
    }
    let writer = @encode.writer(bytes, nodes, depth)
    write_local_settings_manifest(writer, files, managed)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(ConfigurationLimit)
    _ => Err(Encoding)
  }
}

///|
fn write_local_settings_manifest(
  writer : @encode.Writer,
  files : Array[ClientLocalOriginalConfigurationFile],
  managed : ClientLocalOriginalManagedRoot?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "files")
  @encode.begin_array(writer)
  for file in files {
    @encode.begin_object(writer)
    @encode.key(writer, "content_cid")
    @encode.string_value(writer, file.content_cid)
    @encode.key(writer, "device")
    @encode.string_value(writer, file.device.to_string())
    @encode.key(writer, "inode")
    @encode.string_value(writer, file.inode.to_string())
    @encode.key(writer, "name")
    @encode.string_value(writer, file.name)
    @encode.key(writer, "size")
    @encode.string_value(writer, file.size.to_string())
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "managed_root")
  match managed {
    None => @encode.null_value(writer)
    Some(root) => {
      @encode.begin_object(writer)
      @encode.key(writer, "device")
      @encode.string_value(writer, root.device.to_string())
      @encode.key(writer, "inode")
      @encode.string_value(writer, root.inode.to_string())
      @encode.key(writer, "path")
      @encode.string_value(writer, root.path)
      @encode.end_object(writer)
    }
  }
  @encode.key(writer, "version")
  @encode.string_value(writer, CLIENT_LOCAL_SETTINGS_MANIFEST_VERSION)
  @encode.end_object(writer)
}

///|
/// Exact bytes and generation from one selected source file loan.
struct ClientLocalJournalSettingsFile {
  description : ClientLocalOriginalConfigurationFile
  body : Bytes
}

///|
/// Compute the description from the same body that will be offered to the
/// Journal. Native supplies its existing physical digest and typed failures.
pub fn[E] select_client_local_journal_settings_file(
  name : String,
  body : Bytes,
  generation : (UInt64, UInt64, Int64),
  digest : (Bytes) -> Result[String, E],
  invalid : E,
  max_bytes~ : Int64? = Some(65536L),
) -> Result[ClientLocalJournalSettingsFile, E] {
  let (device, inode, size) = generation
  if size != body.length().to_int64() ||
    (max_bytes is Some(bound) && size > bound) ||
    name.is_empty() ||
    name == "." ||
    name == ".." ||
    name.contains("/") ||
    name.contains("\\") ||
    name.contains("\u{0000}") {
    return Err(invalid)
  }
  digest(body).bind(content_cid => {
    if !valid_client_request_cid(content_cid) {
      return Err(invalid)
    }
    Ok({ description: { name, device, inode, size, content_cid, }, body, })
  })
}

///|
pub fn ClientLocalJournalSettingsFile::description(
  self : ClientLocalJournalSettingsFile,
) -> ClientLocalOriginalConfigurationFile {
  self.description
}

///|
/// The exact manifest and its ordered, already admitted file descriptions.
pub struct ClientLocalSettingsManifest {
  body : Bytes
  priv files : Array[ClientLocalOriginalConfigurationFile]
}

///|
pub fn ClientLocalSettingsManifest::descriptions(
  self : Self,
) -> ArrayView[ClientLocalOriginalConfigurationFile] {
  self.files[:]
}

///|
/// One immutable manifest and its original selected source file bodies.
struct ClientLocalJournalSettingsOriginal {
  manifest : ClientLocalSettingsManifest
  files : Array[ClientLocalJournalSettingsFile]
}

///|
/// The existing role selection supplies the same ordered file loans.
pub fn prepare_client_local_journal_settings_original(
  files : Array[ClientLocalJournalSettingsFile],
  managed : ClientLocalOriginalManagedRoot?,
  fund~ : ((Int32, Int32, Int32, Bool) -> Bool)? = None,
) -> Result[ClientLocalJournalSettingsOriginal, ClientLocalOriginalCodecIssue] {
  for index in 1..<files.length() {
    if files[index - 1].description.name.lexical_compare(
        files[index].description.name,
      ) >=
      0 {
      return Err(InvalidOriginal)
    }
  }
  let descriptions = files.map(file => file.description)
  encode_local_settings_manifest(descriptions, managed, fund).map(body => {
    manifest: { body, files: descriptions, },
    files: files.copy(),
  })
}

///|
pub fn ClientLocalJournalSettingsOriginal::manifest(
  self : ClientLocalJournalSettingsOriginal,
) -> Bytes {
  self.manifest.body
}

///|
pub fn ClientLocalJournalSettingsOriginal::manifest_original(
  self : Self,
) -> ClientLocalSettingsManifest {
  self.manifest
}

///|
/// Physical settings rows from the same originals used for the manifest.
pub fn ClientLocalJournalSettingsOriginal::rows(
  self : ClientLocalJournalSettingsOriginal,
) -> Array[ClientJournalPhysicalMutation] {
  let rows : Array[ClientJournalPhysicalMutation] = [
    {
      target: {
        namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
        key: CLIENT_LOCAL_SETTINGS_MANIFEST_KEY,
      },
      expected_revision: None,
      body: self.manifest.body,
    },
  ]
  for file in self.files {
    rows.push({
      target: {
        namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
        key: CLIENT_LOCAL_SETTINGS_FILE_KEY_PREFIX + file.description.name,
      },
      expected_revision: None,
      body: file.body,
    })
  }
  rows
}
