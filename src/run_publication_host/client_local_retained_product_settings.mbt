///|
pub fn client_local_journal_settings_manifest_point(
  funded~ : Bool = false,
) -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
      key: CLIENT_LOCAL_SETTINGS_MANIFEST_KEY,
    },
    max_body_bytes: (if funded {
      CLIENT_RUN_JOURNAL_BODY_BYTES
    } else {
      CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES
    }).to_int64(),
  }
}

///|
pub fn client_local_journal_settings_file_point(
  original : ClientLocalOriginalConfigurationFile,
) -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
      key: CLIENT_LOCAL_SETTINGS_FILE_KEY_PREFIX + original.name,
    },
    max_body_bytes: original.size,
  }
}

///|
/// The adopted role inventory selects the command's settings input. Its
/// physical contents and the current Account still belong to their Read.
#derive(Eq, Debug)
pub(all) enum ClientLocalRetainedProductSettings {
  SdkProduct(Array[String])
  SdkEffectProduct(Array[String])
  OperatorProduct(String)
}

///|
/// The file names and content CIDs from the already adopted settings manifest.
pub fn client_local_retained_product_manifest_files(
  body : Bytes,
) -> Result[Array[(String, String)], ClientLocalOriginalCodecIssue] {
  client_local_retained_product_manifest_descriptions(body).map(files => {
    files.map(file => (file.name, file.content_cid))
  })
}

///|
/// Recover the exact adopted file identity from the original manifest.
pub fn client_local_retained_product_manifest_descriptions(
  body : Bytes,
) -> Result[
  Array[ClientLocalOriginalConfigurationFile],
  ClientLocalOriginalCodecIssue,
] {
  admit_client_local_settings_manifest(body).map(original => original.files)
}

///|
/// Admit the exact stored body after reserving its decoder and file descriptors.
/// Unfunded consumers keep the original bounded intake.
pub fn admit_client_local_settings_manifest(
  body : Bytes,
  fund~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[ClientLocalSettingsManifest, ClientLocalOriginalCodecIssue] {
  let bytes = body.length()
  let depth = 4
  let nodes = match fund {
    None => {
      guard bytes <= CLIENT_LOCAL_SETTINGS_MANIFEST_BYTES else {
        return Err(InvalidOriginal)
      }
      bytes
    }
    Some(prepare) => {
      guard bytes > 0 && bytes <= CLIENT_RUN_JOURNAL_BODY_BYTES else {
        return Err(InvalidOriginal)
      }
      // The closed manifest permits one object with five values per file.
      let nodes = 7 + 6 * (bytes / client_local_manifest_minimum_file_bytes)
      guard prepare(bytes, nodes, depth) else { return Err(ConfigurationLimit) }
      nodes
    }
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
  guard @decode.lookup(object, "files") is Some(files) &&
    @decode.elements(files) is Ok(files) &&
    @decode.lookup(object, "version") is Some(version) &&
    @decode.text(version) is Ok(version) &&
    version == CLIENT_LOCAL_SETTINGS_MANIFEST_VERSION else {
    return Err(InvalidOriginal)
  }
  let originals : Array[ClientLocalOriginalConfigurationFile] = []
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
      (
        originals.is_empty() ||
        originals[originals.length() - 1].name.lexical_compare(name) < 0
      ) &&
      @decode.lookup(fields, "content_cid") is Some(content_cid) &&
      @decode.text(content_cid) is Ok(content_cid) &&
      valid_client_request_cid(content_cid) else {
      return Err(InvalidOriginal)
    }
    guard @decode.nonempty_text_field(fields, "device") is Some(device_wire) &&
      @decode.nonempty_text_field(fields, "inode") is Some(inode_wire) &&
      @decode.nonempty_text_field(fields, "size") is Some(size_wire) else {
      return Err(InvalidOriginal)
    }
    let device : UInt64 = @string.from_str(device_wire) catch {
      _ => return Err(InvalidOriginal)
    }
    let inode : UInt64 = @string.from_str(inode_wire) catch {
      _ => return Err(InvalidOriginal)
    }
    let size : Int64 = @string.from_str(size_wire) catch {
      _ => return Err(InvalidOriginal)
    }
    guard device.to_string() == device_wire &&
      inode.to_string() == inode_wire &&
      size >= 0L &&
      size.to_string() == size_wire else {
      return Err(InvalidOriginal)
    }
    originals.push({ name, device, inode, size, content_cid, })
  }
  Ok({ body, files: originals, })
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
/// Accept only the current retained adoption singleton and its generation-zero
/// manifest. Candidate files and the caller's Project do not enter selection.
pub fn select_client_local_retained_product_settings(
  installation : ClientLocalJournalInstallationOriginal,
  markers : ClientLocalRetainedJournalMarkers,
  adoption_row : ClientJournalPhysicalRow?,
  manifest : ClientJournalPhysicalRow,
) -> Result[ClientLocalRetainedProductSettings, ClientLocalOriginalCodecIssue] {
  guard select_client_local_journal_adoption(
      installation,
      markers.state_identity,
      markers.configuration_generation,
      markers.database_generation,
      markers.configuration,
      markers.journal,
      RetainedMarker(markers.journal),
    )
    is Ok(adoption) else {
    return Err(InvalidOriginal)
  }
  select_client_local_retained_product_settings_from_adoption(
    installation, adoption, adoption_row, manifest,
  )
}

///|
/// Select the retained role from the adoption chosen in this Store Read.
pub fn select_client_local_retained_product_settings_from_adoption(
  installation : ClientLocalJournalInstallationOriginal,
  adoption : ClientLocalJournalAdoptionSelection,
  adoption_row : ClientJournalPhysicalRow?,
  manifest : ClientJournalPhysicalRow,
  settings_manifest~ : ClientLocalSettingsManifest? = None,
) -> Result[ClientLocalRetainedProductSettings, ClientLocalOriginalCodecIssue] {
  guard adoption is ObserveRetainedOriginal(_) &&
    confirm_client_local_journal_adoption(adoption, adoption_row) &&
    manifest.key == CLIENT_LOCAL_SETTINGS_MANIFEST_KEY &&
    manifest.revision == 0L &&
    manifest.body == installation.settings_original else {
    return Err(InvalidOriginal)
  }
  let settings = match settings_manifest {
    Some(original) if original.body == manifest.body => original
    Some(_) => return Err(InvalidOriginal)
    None =>
      match admit_client_local_settings_manifest(manifest.body) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  let names = settings.files.map(file => file.name)
  let sdk = client_local_product_sdk_settings()
  let required = sdk.file_names(include_file_read=names.contains(sdk.file_read))
  if names.length() == required.length() &&
    required.all(name => names.contains(name)) {
    return Ok(SdkProduct(names))
  }
  if names.length() == required.length() + 3 &&
    required.all(name => names.contains(name)) &&
    names.contains("host.json") &&
    names.contains("effect-host-attestation.json") &&
    names.contains("effect-reviewer.json") {
    return Ok(SdkEffectProduct(names))
  }
  // The selected operator decoder admits the actual model bindings and
  // re-encodes the complete manifest from the same original selection.
  if names.contains("config.json") &&
    names.contains(sdk.environment) &&
    names.contains("runtime.json") &&
    !names.contains(sdk.sdk_read) {
    return Ok(OperatorProduct("config.json"))
  }
  Err(InvalidOriginal)
}
