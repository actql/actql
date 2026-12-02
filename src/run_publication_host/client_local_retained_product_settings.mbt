///|
pub fn client_local_journal_settings_manifest_point() -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
      key: CLIENT_LOCAL_SETTINGS_MANIFEST_KEY,
    },
    max_body_bytes: 8192L,
  }
}

///|
/// The adopted role inventory selects the command's settings input. Its
/// physical contents and the current Account still belong to their Read.
pub(all) enum ClientLocalRetainedProductSettings {
  SdkProduct
  SdkEffectProduct(Array[String])
  OperatorProduct(String)
} derive(Eq, Debug)

///|
fn local_product_manifest_object(
  body : Bytes,
) -> Result[@decode.ObjectView, ClientLocalOriginalCodecIssue] {
  let bindings = client_local_model_configuration_limit()
  let model_files = client_local_model_configuration_file_limit(bindings)
  guard client_local_configuration_selection_limits(model_files, bindings)
    is Some((bytes, nodes, depth)) else {
    return Err(ConfigurationLimit)
  }
  let syntax = match
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
    }) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let object = match
    @decode.admit(syntax, {
      max_nodes: nodes,
      max_depth: depth,
      max_string_bytes: 4096,
      max_total_string_bytes: bytes,
    }).bind(value => {
      @decode.closed_object(value, ["files", "managed_root", "version"])
    }) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  guard @decode.lookup(object, "version") is Some(version) &&
    @decode.text(version) is Ok(version) &&
    version == CLIENT_LOCAL_SETTINGS_MANIFEST_VERSION else {
    return Err(InvalidOriginal)
  }
  Ok(object)
}

///|
fn local_product_manifest_names(
  body : Bytes,
) -> Result[Array[String], ClientLocalOriginalCodecIssue] {
  let object = match local_product_manifest_object(body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.lookup(object, "files") is Some(files) &&
    @decode.elements(files) is Ok(files) &&
    files.length() <=
    11 +
    client_local_model_configuration_file_limit(
      client_local_model_configuration_limit(),
    ) else {
    return Err(InvalidOriginal)
  }
  let names : Array[String] = []
  for file in files {
    guard @decode.closed_object(file, [
        "content_cid", "device", "inode", "name", "size",
      ])
      is Ok(fields) &&
      @decode.lookup(fields, "name") is Some(name) &&
      @decode.text(name) is Ok(name) &&
      !name.is_empty() &&
      name != "account.json" &&
      !name.contains("/") &&
      !name.contains("\\") &&
      (names.is_empty() || names[names.length() - 1].lexical_compare(name) < 0) else {
      return Err(InvalidOriginal)
    }
    names.push(name)
  }
  Ok(names)
}

///|
/// Physical markers borrowed from the same original state directory.
pub(all) struct ClientLocalRetainedJournalMarkers {
  state_identity : (UInt64, UInt64)
  configuration_generation : (UInt64, UInt64, Int64)
  database_generation : (UInt64, UInt64, Int64)
  configuration : Bytes
  journal : Bytes
}

///|
/// An owned, empty Journal with canonical initialization and both exact
/// markers has an interrupted installation. This classification needs no
/// SQLite open and cannot authorize repair or select retained settings.
pub fn client_local_retained_journal_initialization_interrupted(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  physical : ClientLocalInitializationPhysical,
  initialization : Bytes,
  markers : ClientLocalRetainedJournalMarkers,
  initializing_marker : Bytes,
) -> Bool {
  markers.database_generation.2 == 0L &&
  markers.state_identity == physical.root &&
  markers.configuration_generation.2 == account_original.length().to_int64() &&
  physical.source_generation.2 == markers.configuration_generation.2 &&
  account.retains_original_bytes(account_original) &&
  initializing_marker == markers.journal &&
  client_local_initialization_record_settings_cid(initialization)
  is Ok(settings_cid) &&
  valid_client_request_cid(settings_cid) &&
  client_local_initialization_record_body(
    account,
    physical,
    content_cid="sha256:" + @sha.hex(account_original),
    settings_cid~,
  )
  is Ok(expected) &&
  expected == initialization &&
  client_local_journal_markers_match(
    initialization,
    markers.configuration_generation,
    (markers.database_generation.0, markers.database_generation.1),
    markers.configuration,
    markers.journal,
  )
}

///|
/// An authenticated retained manifest is installation data and supplies no
/// authority to open a managed directory or a Publication Store.
pub struct ClientLocalRetainedSettingsManifest {
  priv body : Bytes
}

///|
pub fn ClientLocalRetainedSettingsManifest::original_bytes(
  self : ClientLocalRetainedSettingsManifest,
) -> Bytes {
  self.body
}

///|
pub fn ClientLocalRetainedSettingsManifest::managed_root(
  self : ClientLocalRetainedSettingsManifest,
) -> Result[ClientLocalOriginalManagedRoot, ClientLocalOriginalCodecIssue] {
  guard local_product_manifest_object(self.body) is Ok(object) &&
    @decode.lookup(object, "managed_root") is Some(managed) &&
    @decode.closed_object(managed, ["device", "inode", "path"]) is Ok(fields) &&
    @decode.lookup(fields, "device") is Some(device) &&
    @decode.text(device) is Ok(device) &&
    @decode.lookup(fields, "inode") is Some(inode) &&
    @decode.text(inode) is Ok(inode) &&
    @decode.lookup(fields, "path") is Some(path) &&
    @decode.text(path) is Ok(path) &&
    !path.is_empty() else {
    return Err(InvalidOriginal)
  }
  try {
    let device_value = @string.parse_uint64(device)
    let inode_value = @string.parse_uint64(inode)
    if device_value.to_string() != device || inode_value.to_string() != inode {
      return Err(InvalidOriginal)
    }
    Ok({ device: device_value, inode: inode_value, path, })
  } catch {
    _ => Err(InvalidOriginal)
  }
}

///|
/// Accept only the current retained adoption singleton and its generation-zero
/// manifest. Candidate files and the caller's Project do not enter selection.
pub fn select_client_local_retained_settings_manifest(
  installation : ClientLocalJournalInstallationOriginal,
  markers : ClientLocalRetainedJournalMarkers,
  adoption_row : ClientJournalPhysicalRow?,
  manifest : ClientJournalPhysicalRow,
) -> Result[ClientLocalRetainedSettingsManifest, ClientLocalOriginalCodecIssue] {
  guard select_client_local_journal_adoption(
      installation,
      markers.state_identity,
      markers.configuration_generation,
      markers.database_generation,
      markers.configuration,
      markers.journal,
      RetainedMarker(markers.journal),
    )
    is Ok(adoption) &&
    confirm_client_local_journal_adoption(adoption, adoption_row) &&
    manifest.key == CLIENT_LOCAL_SETTINGS_MANIFEST_KEY &&
    manifest.revision == 0L &&
    client_local_initialization_record_settings_cid(installation.initialization)
    is Ok(expected) &&
    expected == "sha256:" + @sha.hex(manifest.body) else {
    return Err(InvalidOriginal)
  }
  Ok({ body: manifest.body, })
}

///|
pub fn select_client_local_retained_product_settings(
  installation : ClientLocalJournalInstallationOriginal,
  markers : ClientLocalRetainedJournalMarkers,
  adoption_row : ClientJournalPhysicalRow?,
  manifest : ClientJournalPhysicalRow,
) -> Result[ClientLocalRetainedProductSettings, ClientLocalOriginalCodecIssue] {
  select_client_local_retained_settings_manifest(
    installation, markers, adoption_row, manifest,
  ).bind(ClientLocalRetainedSettingsManifest::product_settings)
}

///|
pub fn ClientLocalRetainedSettingsManifest::product_settings(
  self : ClientLocalRetainedSettingsManifest,
) -> Result[ClientLocalRetainedProductSettings, ClientLocalOriginalCodecIssue] {
  let names = match local_product_manifest_names(self.body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let sdk = client_local_product_sdk_settings()
  let required = sdk.file_names()
  if names.length() == required.length() &&
    required.all(name => names.contains(name)) {
    return Ok(SdkProduct)
  }
  if names.length() == required.length() + 3 &&
    required.all(name => names.contains(name)) &&
    names.contains("host.json") &&
    names.contains("effect-host-attestation.json") &&
    names.contains("effect-reviewer.json") {
    return Ok(SdkEffectProduct(names))
  }
  // The selected operator decoder admits the actual model bindings and
  // re-encodes the complete manifest under its existing binding-specific cap.
  if names.contains("config.json") &&
    names.contains(sdk.environment) &&
    names.contains("runtime.json") &&
    !names.contains(sdk.sdk_read) {
    return Ok(OperatorProduct("config.json"))
  }
  Err(InvalidOriginal)
}
