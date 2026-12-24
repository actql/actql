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
  let object = match @decode.closed_object(cursor, keys) {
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
  let encoded = match
    client_local_original_record_body(keys.mapi((i, key) => (key, fields[i]))) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if encoded != body {
    return Err(InvalidOriginal)
  }
  Ok(fields)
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
const CLIENT_LOCAL_MODEL_SIGNING_FILE_LIMIT : Int32 = 5

///|
pub const CLIENT_LOCAL_ORDINARY_HOST_FILE_LIMIT : Int32 = 11

///|
const CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES : Int32 = 8192

///|
const CLIENT_LOCAL_PLACED_FILE_SITE_FILE_LIMIT : Int32 = 16

///|
/// Restrict the ordinary inventory independently of the checked Model
/// selection. One separately selected Host file keeps its existing slot.
pub fn client_local_configuration_file_count_supported(
  count : Int32,
  includes_host : Bool,
  model_files : Int32,
  model_bindings : Int32,
  http_effect~ : Bool = false,
  model_signing_files~ : Int32 = 0,
  file_site_placement~ : Bool = false,
  source_files~ : Int32 = 0,
) -> Bool {
  if count < 0 ||
    source_files < 0 ||
    source_files > count ||
    client_local_configuration_selection_limits(
      model_files,
      model_bindings,
      http_effect~,
      model_signing_files~,
      source_files~,
    )
    is None {
    return false
  }
  let ordinary = count -
    source_files -
    model_files -
    model_signing_files -
    (if http_effect { 3 } else { 0 })
  if file_site_placement {
    return includes_host &&
      ordinary >= 1 &&
      count - source_files <= CLIENT_LOCAL_PLACED_FILE_SITE_FILE_LIMIT
  }
  let host_slots = if includes_host { 1 } else { 0 }
  ordinary >= host_slots &&
  ordinary <= CLIENT_LOCAL_ORDINARY_HOST_FILE_LIMIT - 1 + host_slots
}

///|
/// One additional file contributes its object plus five field values.
pub fn client_local_configuration_selection_limits(
  model_files : Int32,
  model_bindings : Int32,
  http_effect~ : Bool = false,
  model_signing_files~ : Int32 = 0,
  source_files~ : Int32 = 0,
) -> (Int32, Int32, Int32)? {
  if source_files < 0 ||
    model_bindings < 0 ||
    model_bindings > client_local_model_configuration_limit() ||
    model_files < 0 ||
    model_files > client_local_model_configuration_file_limit(model_bindings) ||
    model_signing_files < 0 ||
    model_signing_files > CLIENT_LOCAL_MODEL_SIGNING_FILE_LIMIT ||
    (model_signing_files > 0 && model_bindings == 0) {
    None
  } else {
    Some(
      (
        CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES,
        Int64::min(
          CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES.to_int64(),
          128L +
          6L *
          (
            model_files.to_int64() +
            model_signing_files.to_int64() +
            source_files.to_int64()
          ) +
          (if http_effect { 18L } else { 0L }),
        ).to_int(),
        4,
      ),
    )
  }
}

///|
/// Encode the original Native selection order and domain without doing I/O.
/// The Host's existing selection Owner validates names, pins files and roots,
/// and retains exact bytes. This codec cannot establish those physical facts.
pub fn client_local_configuration_selection_body(
  files : Array[ClientLocalOriginalConfigurationFile],
  managed : ClientLocalOriginalManagedRoot?,
  model_files~ : Int32 = 0,
  model_bindings~ : Int32 = 0,
  http_effect~ : Bool = false,
  model_signing_files~ : Int32 = 0,
  file_site_placement~ : Bool = false,
  source_files~ : Int32 = 0,
) -> Result[Bytes, ClientLocalOriginalCodecIssue] {
  if !client_local_configuration_file_count_supported(
      files.length(),
      files.any(file => file.name == "host.json"),
      model_files,
      model_bindings,
      http_effect~,
      model_signing_files~,
      file_site_placement~,
      source_files~,
    ) {
    return Err(ConfigurationLimit)
  }
  guard client_local_configuration_selection_limits(
      model_files,
      model_bindings,
      http_effect~,
      model_signing_files~,
      source_files~,
    )
    is Some((bytes, nodes, depth)) else {
    return Err(ConfigurationLimit)
  }
  let writer = @encode.writer(bytes, nodes, depth) catch {
    _ => return Err(Encoding)
  }
  try {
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
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(Encoding)
  }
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
/// One immutable manifest and its original selected source file bodies.
struct ClientLocalJournalSettingsOriginal {
  manifest : Bytes
  files : Array[ClientLocalJournalSettingsFile]
}

///|
/// The existing role selection supplies the same ordered file loans and any
/// admitted Model counts. This encoder owns their retained manifest.
pub fn prepare_client_local_journal_settings_original(
  files : Array[ClientLocalJournalSettingsFile],
  managed : ClientLocalOriginalManagedRoot?,
  model_files~ : Int32 = 0,
  model_bindings~ : Int32 = 0,
  http_effect~ : Bool = false,
  model_signing_files~ : Int32 = 0,
  file_site_placement~ : Bool = false,
  source_files~ : Int32 = 0,
) -> Result[ClientLocalJournalSettingsOriginal, ClientLocalOriginalCodecIssue] {
  for index in 1..<files.length() {
    if files[index - 1].description.name.lexical_compare(
        files[index].description.name,
      ) >=
      0 {
      return Err(InvalidOriginal)
    }
  }
  client_local_configuration_selection_body(
    files.map(file => file.description),
    managed,
    model_files~,
    model_bindings~,
    http_effect~,
    model_signing_files~,
    file_site_placement~,
    source_files~,
  ).map(manifest => { manifest, files: files.copy(), })
}

///|
pub fn ClientLocalJournalSettingsOriginal::manifest(
  self : ClientLocalJournalSettingsOriginal,
) -> Bytes {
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
      body: self.manifest,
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
