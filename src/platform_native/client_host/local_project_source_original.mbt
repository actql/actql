///|
priv struct NativeLocalProjectSourceDocument {
  path : String
  cid : String
  bytes : Int64
}

///|
priv struct NativeLocalProjectSourceOriginal {
  document : NativeLocalProjectSourceDocument
  adoption_cid : String
  signer : NativeLocalProjectSourceSigner
}

///|
pub struct NativeLocalProjectSourceSelection {
  directory : String
  connections : @host.ClientProjectConnections
  selection_cid : String
  priv adoption_cid : String
  priv standard_account : String?
  priv signer : NativeLocalProjectSourceSigner
  priv definitions : Map[String, String]
}

///|
let local_project_source_document_shape = "{\"directory\":\"\",\"connections\":\"\",\"standard_account\":\"\"}"

///|
let local_project_standard_account_max_bytes = 71L

///|
let local_project_source_selection_key = "project-source-selection"

///|
let local_project_source_selection_version = "actql-native-local-project-source-selection/0.1"

///|
let local_project_source_connections_max_bytes = 65536L

///|
let local_project_source_directory_max_bytes = 4096L

///|
// The signed record keeps the observed file size. The Read still funds the
// actual bytes before loading a document containing external definitions.
let local_project_source_document_max_bytes = 2147483518L

///|
let local_project_rest_definition_max_bytes = 65536

///|
fn local_project_source_original_data(
  host : NativeLocalHostConnection,
  row : @sqlite.NativeJournalValue,
  reads : NativeClientJournalReadAccess?,
) -> Result[NativeLocalProjectSourceOriginal, NativeLocalAdoptionIssue] {
  read_local_installation_authenticated_payload(host, row.body, reads~).bind(payload => {
    local_adoption_fields(payload, [
      "adoption_cid", "connections_cid", "revision", "size", "source_grant_key_projection",
      "source_grant_public_key", "version",
    ]).bind(fields => {
      let cid = fields[1]
      guard fields[0] == host.adoption_cid &&
        cid.has_prefix("sha256:") &&
        epoch_hex_bytes(cid[7:].to_owned()) is Some(_) &&
        row.revision >= 0L &&
        fields[2] == row.revision.to_string() &&
        fields[6] == local_project_source_selection_version else {
        return Err(CustodyLost)
      }
      let bytes = @string.parse_int64(fields[3]) catch {
        _ => return Err(CustodyLost)
      }
      guard bytes > 0L &&
        bytes <= local_project_source_document_max_bytes &&
        bytes.to_string() == fields[3] else {
        return Err(CustodyLost)
      }
      let projection = @base64.decode(fields[4]) catch {
        _ => return Err(CustodyLost)
      }
      guard @base64.encode(projection) == fields[4] &&
        !projection.is_empty() &&
        fields[5].length() == 113 else {
        return Err(CustodyLost)
      }
      Ok({
        document: {
          path: "project-source-" + cid[7:].to_owned() + ".json",
          cid,
          bytes,
        },
        adoption_cid: fields[0],
        signer: { projection, public_key: fields[5], },
      })
    })
  })
}

///|
fn NativeLocalHostConnection::project_source_original(
  self : Self,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeLocalProjectSourceOriginal?, NativeLocalAdoptionIssue] {
  match
    read_client_journal_value(
      self.database,
      "client_local_settings",
      local_project_source_selection_key,
      Some(reads),
    ) {
    Ok(row) =>
      local_project_source_original_data(self, row, Some(reads)).map(original => {
        Some(original)
      })
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Resolve the saved Project against the current signed selection. A second
/// encoding of the same installed files keeps the adopted origin.
fn NativeLocalHostConnection::select_project_origin(
  self : Self,
  cid : String,
  selected : NativeLocalProjectSourceOriginal?,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeLocalProjectSourceOriginal?, NativeLocalAdoptionIssue] {
  match selected {
    Some(original) if original.document.cid == cid => Ok(selected)
    _ if self.adoption_cid != cid ||
      !self.session.settings.files.any(file => {
        file.name == NATIVE_REGISTERED_MODEL_PROJECT_FILE
      }) => Err(CustodyLost)
    None => Ok(None)
    Some(original) =>
      self
      .adopted_project_document_cid(reads)
      .bind(adopted => {
        if adopted == Some(original.document.cid) {
          Ok(None)
        } else {
          Err(CustodyLost)
        }
      })
  }
}

///|
fn NativeLocalHostConnection::adopted_project_document_cid(
  self : Self,
  reads : NativeClientJournalReadAccess,
) -> Result[String?, NativeLocalAdoptionIssue] {
  guard run_metadata_construction(self.database, Some(reads)) is Some(prepare) else {
    return Err(ConfigurationLimit)
  }
  let fund = (retained, working) => {
    prepare(retained, working, native_read_metadata_working_placement(working)).map_err(issue => {
        NativeLocalAdoptionIssue::Journal(issue)
      },
    )
  }
  let read_issue = Ref(None)
  self
  .adopted_project_files(file => {
    let bytes = file.body.length().to_int64() * 2L
    match fund(bytes, bytes) {
      Err(issue) => {
        read_issue.val = Some(issue)
        Err(())
      }
      Ok(_) => Ok(@utf8.decode(file.body)) catch { _ => Err(()) }
    }
  })
  .map_err(issue => read_issue.val.unwrap_or(issue))
  .bind(original => {
    guard original is Some((wire, files)) else { return Ok(None) }
    guard self.owner_project_current(files) else { return Err(CustodyLost) }
    guard @host.client_project_connections_admission_construction_inventory(
        wire,
      ).bind(@execution.preparation_representation_cost)
      is Some(construction) &&
      local_project_source_body_quote(files.directory, wire, 0L, 0L)
      is Some(encoding) else {
      return Err(ConfigurationLimit)
    }
    fund(construction, construction).bind(_ => {
      guard @host.admit_client_project_connections(wire) is Ok(connections) else {
        return Err(CustodyLost)
      }
      // The adopted File view does not include newly registered HTTP sources
      // or an automatic Account. Those documents cannot alias the File view.
      guard native_local_project_http_connection_indices(connections).find_first(_ => {
            true
          },
        )
        is None else {
        return Ok(None)
      }
      fund(encoding, encoding).bind(_ => {
        local_adoption_digest(
          self.epoch.crypto,
          local_project_source_body(files.directory, wire),
        ).map(cid => Some(cid))
      })
    })
  })
}

///|
fn NativeLocalHostConnection::project_origin_is_current(
  self : Self,
  cid : String,
  reads : NativeClientJournalReadAccess,
) -> Bool {
  self.project_source_original(reads) is Ok(selected) &&
  self.select_project_origin(cid, selected, reads) is Ok(_)
}

///|
fn local_project_source_original_wire(
  host : NativeLocalHostConnection,
  original : NativeLocalProjectSourceDocument,
  prepare : (Int64) -> Bool,
) -> Result[String, NativeLocalAdoptionIssue] {
  local_adoption_read_observed(
    host.session.root,
    original.path,
    Some(original.bytes),
    prepare=Some(prepare),
  )
  .map_err(issue => host.session.retain_read_issue(issue))
  .bind(pair => {
    let (body, _) = pair
    guard body.length().to_int64() == original.bytes &&
      local_adoption_digest(host.epoch.crypto, body) is Ok(cid) &&
      cid == original.cid else {
      return Err(CustodyLost)
    }
    let wire = @utf8.decode(body) catch { _ => return Err(Encoding) }
    Ok(wire)
  })
}

///|
/// The selected file is immutable so an admitted Run can keep its original
/// configuration when explicit adoption selects a different file.
fn NativeLocalHostConnection::stage_project_source_original(
  self : Self,
  original : NativeLocalProjectSourceDocument,
  body : Bytes,
  selected : Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let root = self.session.root
  match root.inspect_generation(original.path) {
    Ok(None) if selected => Err(CustodyLost)
    Ok(None) => {
      // The installation Write serializes this exact private stage name.
      let stage = original.path + ".stage"
      match root.inspect_generation(stage) {
        Ok(Some(interrupted)) =>
          match root.reclaim_generation(stage, interrupted) {
            Ok(_) => ()
            Err(issue) => return Err(Filesystem(issue))
          }
        Ok(None) => ()
        Err(issue) => return Err(Filesystem(issue))
      }
      local_adoption_write(root, original.path, body)
      .map(_ => ())
      .map_err(issue => self.session.retain_read_issue(issue))
    }
    Ok(Some(_)) =>
      local_adoption_read(root, original.path, original.bytes)
      .map_err(issue => self.session.retain_read_issue(issue))
      .bind(existing => {
        if existing.0 == body {
          Ok(())
        } else {
          Err(CustodyLost)
        }
      })
    Err(issue) => Err(Filesystem(issue))
  }
}

///|
fn NativeClientRunRecord::read_project_source_selection(
  self : Self,
) -> Result[String?, NativeClientRunJournalIssue] {
  match self.local_run_policy_originals {
    None => Ok(None)
    Some(wire) =>
      @host.client_saved_run_project_source_selection(
        @utf8.encode(wire),
        self.request,
        self.definition,
      ).map_err(_ => CustodyLost)
  }
}

///|
// Use the same Write as adoption and first Run admission. Keep the selected
// document even after staging its successor, since this Write may roll back.
fn NativeLocalHostConnection::reclaim_unreferenced_project_sources(
  self : Self,
  current : String,
  incoming : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let retained : Map[String, Unit] = Map([(current, ()), (incoming, ())])
  run_journal_custody(
    self.database,
    self.journal.max_records,
    reads~,
    observe=Some((_, run) => {
      run
      .read_project_source_selection()
      .map(selection => if selection is Some(cid) { retained[cid] = () })
    }),
  )
  .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
  .bind(_ => {
    let root = self.session.root
    // Use the Local journal's related-originals budget for maintenance.
    let maximum = self.journal.max_records.to_int64() *
      NATIVE_LOCAL_RELATED_ORIGINALS_PER_RUN
    let prefix = "project-source-"
    let suffix = ".json"
    match
      root.scan_file_names(maximum, name => {
        if !name.has_prefix(prefix) || !name.has_suffix(suffix) {
          return Ok(())
        }
        let hash = name[prefix.length():name.length() - suffix.length()].to_owned()
        if epoch_hex_bytes(hash) is None || retained.contains("sha256:" + hash) {
          return Ok(())
        }
        root
        .inspect_generation(name)
        .bind(generation => {
          match generation {
            None => Ok(())
            Some(original) => root.reclaim_generation(name, original)
          }
        })
      }) {
      Ok(Ok(_)) | Err(@filesystem.CapacityExceeded) => Ok(())
      Ok(Err(issue)) | Err(issue) =>
        Err(self.session.retain_read_issue(Filesystem(issue)))
    }
  })
}

///|
fn NativeLocalHostConnection::select_project_source_original_locked(
  self : Self,
  original : NativeLocalProjectSourceDocument,
  stage : (String?, Bool) -> Result[Unit, NativeClientRunJournalIssue],
  create_signer : () -> Result[
    NativeLocalProjectSourceSigner,
    NativeClientRunJournalIssue,
  ],
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let existing = match
    read_client_journal_value(
      self.database,
      "client_local_settings",
      local_project_source_selection_key,
      reads,
    ) {
    Ok(row) => {
      guard row.revision < 9223372036854775807L &&
        local_project_source_original_data(self, row, reads) is Ok(previous) else {
        return Err(CustodyLost)
      }
      if previous.document.cid == original.cid {
        return stage(Some(previous.document.cid), true)
      }
      Some((row.revision, previous.signer, previous.document.cid))
    }
    Err(@sqlite.NotFound) => None
    Err(issue) => return Err(Physical(issue))
  }
  if operations.construction is OriginalConstruction(prepare) {
    // The selection packet contains the authenticated envelope and the bounded
    // signing projection and selection fields. The connections document has separate funding.
    guard prepare(4096, 24, 2) is Ok(_) else { return Err(CapacityExceeded) }
  }
  let revision = existing.map(value => value.0 + 1L).unwrap_or(0L)
  let signer = match existing {
    Some((_, signer, _)) => signer
    None =>
      match create_signer() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  guard local_adoption_record([
      ("adoption_cid", self.adoption_cid),
      ("connections_cid", original.cid),
      ("revision", revision.to_string()),
      ("size", original.bytes.to_string()),
      ("source_grant_key_projection", @base64.encode(signer.projection)),
      ("source_grant_public_key", signer.public_key),
      ("version", local_project_source_selection_version),
    ])
    is Ok(payload) else {
    return Err(Encoding)
  }
  guard local_installation_packet(self, payload, reads~) is Ok(packet) else {
    return Err(CustodyLost)
  }
  if existing is Some((previous, _, prior_cid)) {
    return stage(Some(prior_cid), false).bind(_ => {
      compare_exchange_client_journal_value(
        self.database,
        "client_local_settings",
        local_project_source_selection_key,
        previous,
        packet,
        operations,
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    })
  }
  stage(None, false).bind(_ => {
    insert_client_journal_value(
      self.database,
      "client_local_settings",
      local_project_source_selection_key,
      packet,
      operations,
    )
    .map(_ => ())
    .map_err(issue => Physical(issue))
  })
}

///|
fn NativeLocalHostConnection::adopt_project_source_document(
  self : Self,
  body : Bytes,
  operations : NativeClientJournalOperationAccess,
  preserve_original~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let bytes = body.length().to_int64()
  guard bytes > 0L && bytes <= local_project_source_document_max_bytes else {
    return Err(ConfigurationLimit)
  }
  let cid = match local_adoption_digest(self.epoch.crypto, body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = {
    path: "project-source-" + cid[7:].to_owned() + ".json",
    cid,
    bytes,
  }
  let reads = Some(operations.reads)
  let failed = Ref(None)
  let record_failure = issue => {
    failed.val = Some(issue)
    NativeClientRunJournalIssue::CustodyLost
  }
  let result = self.journal.transaction_with_reads(
    () => {
      self.select_project_source_original_locked(
        original,
        (previous, selected) => {
          if preserve_original && previous is Some(_) && !selected {
            return Err(record_failure(SourceChanged))
          }
          let reclaimed = match previous {
            Some(cid) =>
              self.reclaim_unreferenced_project_sources(
                cid,
                original.cid,
                reads,
              )
            None => Ok(())
          }
          reclaimed
          .bind(_ => {
            self.stage_project_source_original(original, body, selected)
          })
          .map_err(record_failure)
        },
        () => {
          self.session
          .create_project_source_signer(self.epoch.crypto)
          .map_err(record_failure)
        },
        operations,
      )
    },
    reads~,
  )
  result.map_err(issue => {
    if issue.requires_transaction_reconciliation() {
      Journal(issue)
    } else {
      failed.val.unwrap_or(Journal(issue))
    }
  })
}

///|
fn local_project_source_body(
  directory : String,
  wire : String,
  standard_account~ : String? = None,
  definitions~ : Map[String, String] = Map([]),
) -> Bytes {
  let document = Map([
    ("directory", Json::string(directory)),
    ("connections", Json::string(wire)),
    ("standard_account", Json::string(standard_account.unwrap_or("explicit"))),
  ])
  if !definitions.is_empty() {
    let sources = Map([])
    for connection_name, wire in definitions {
      sources[connection_name] = Json::string(wire)
    }
    document["definitions"] = Json::object(sources)
  }
  @utf8.encode(Json::object(document).stringify())
}

///|
fn local_project_source_body_quote(
  directory : String,
  wire : String,
  definition_count : Int64,
  definition_units : Int64,
) -> Int64? {
  let string_units = directory.length().to_int64() + wire.length().to_int64()
  let count = definition_count
  let definitions_shape = if count == 0L { 0L } else { 20L + 6L * count }
  let units = operator_metadata_units(
    5L + 3L * count,
    8L + 6L * count,
    2L + count,
    6L * (string_units + definition_units) +
    local_project_source_document_shape.length().to_int64() +
    local_project_standard_account_max_bytes +
    definitions_shape,
  )
  @execution.preparation_representation_cost(units)
}

///|
/// Only explicit installation supplies a new original. A request reads the
/// selected copy under its own existing adoption Read.
pub fn NativeLocalJournalCapture::adopt_project_sources_in_original_read(
  self : Self,
  directory : String,
  connections : @host.ClientProjectConnections,
  principal : String,
  standard_account~ : String? = None,
  read_definition~ : (String) -> String? = _ => None,
  decode_page~ : (String) -> @list.RestPageTransform? = _ => None,
  preserve_original~ : Bool = false,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let wire = connections.original_wire()
  guard directory.has_prefix("/") &&
    !directory.contains("\u{0000}") &&
    wire.length().to_int64() <= local_project_source_connections_max_bytes &&
    directory.length().to_int64() <= local_project_source_directory_max_bytes else {
    return Err(InvalidInput)
  }
  guard self.opening is JournalAcquired(host) &&
    self.check_current_in_original_read() is Ok(_) else {
    return Err(CustodyLost)
  }
  let fund = (retained, execution) => {
    self.fund_saved_result_read_metadata(retained, execution)
  }
  let definitions : Map[String, String] = Map([])
  let mut definition_units = 0L
  for
    (index, connection_name) in native_local_project_http_connection_indices(
      connections,
    ) {
    let registered = connections
      .at(index)
      .bind(entry => project_registered_http_source(entry.1))
    let selected_path = if registered is Some(_) {
      Ok(None)
    } else {
      connections.funded_http_definition_path(
        index,
        directory,
        units => {
          guard @execution.preparation_representation_cost(units) is Some(bytes) &&
            fund(bytes, bytes) else {
            return Err(ConfigurationLimit)
          }
          Ok(())
        },
        issue => ProjectSourceConnection(issue),
      )
    }
    let path = match selected_path {
      Ok(path) => path
      Err(issue) => return Err(issue)
    }
    let definition = match path {
      Some(path) => {
        guard read_definition(path) is Some(exact) &&
          @scalar.utf8_length_within(
            exact, local_project_rest_definition_max_bytes,
          )
          is Some(_) else {
          return Err(
            ProjectSourceConnection({
              path: "connections." + connection_name + ".definition",
              reason: Invalid,
            }),
          )
        }
        definitions[connection_name] = exact
        definition_units += connection_name.length().to_int64() +
          exact.length().to_int64()
        Some(exact)
      }
      None => None
    }
    let configuration = match
      prepare_native_local_project_http_configuration(
        connections,
        index,
        directory,
        fund,
        definition~,
        transform=decode_page(connection_name),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue.adoption_issue())
    }
    let site = match configuration.site_for_adoption(host, fund) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match
      configuration.admit(
        {
          principal,
          site: site.original,
          managed_root: host.session.managed_root_path(),
        },
        site.connector_id,
        fund,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue.adoption_issue())
    }
  }
  let count = definitions.length().to_int64()
  guard local_project_source_body_quote(
      directory, wire, count, definition_units,
    )
    is Some(quote) &&
    fund(quote, quote) else {
    return Err(ConfigurationLimit)
  }
  let body = local_project_source_body(
    directory,
    wire,
    standard_account~,
    definitions~,
  )
  let written = Ref(false)
  self.with_current_adoption_material_in_original_read(
    (host, material, operations) => {
      guard standard_account is None ||
        standard_account == Some(material.account.configuration_cid()) else {
        return Err(CustodyLost)
      }
      host.adopt_project_source_document(body, operations, preserve_original~)
    },
    installation_written=Some(written),
  )
}

///|
pub fn NativeLocalJournalCapture::project_source_selection_in_original_read(
  self : Self,
) -> Result[NativeLocalProjectSourceSelection?, NativeLocalAdoptionIssue] {
  self.project_source_selection_for_origin_in_original_read(None)
}

///|
fn NativeLocalJournalCapture::project_source_selection_for_origin_in_original_read(
  self : Self,
  expected : String?,
) -> Result[NativeLocalProjectSourceSelection?, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    host
    .project_source_original(operations.reads)
    .bind(selected => {
      match expected {
        None => Ok(selected)
        Some(cid) => host.select_project_origin(cid, selected, operations.reads)
      }
    })
    .bind(selected => {
      guard selected is Some(original) else { return Ok(None) }
      let fund = (retained, execution) => {
        self.fund_saved_result_read_metadata(retained, execution)
      }
      local_project_source_original_wire(host, original.document, bytes => {
        fund(2L * bytes, 3L * bytes)
      }).bind(wire => {
        local_project_source_selection(wire, original, fund).map(selection => {
          Some(selection)
        })
      })
    })
  })
}

///|
fn local_project_source_selection(
  wire : String,
  original : NativeLocalProjectSourceOriginal,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeLocalProjectSourceSelection, NativeLocalAdoptionIssue] {
  let cursor = native_local_operator_settings_cursor(
    Some(fund),
    wire,
    max_input_bytes=local_project_source_document_max_bytes.to_int(),
  ) catch {
    NativeLocalOperatorSettingsIssue("LocalCommandPreparationLayoutUnavailable") =>
      return Err(ConfigurationLimit)
    _ => return Err(CustodyLost)
  }
  guard @decode.closed_object(cursor, [
      "directory", "connections", "standard_account", "definitions",
    ])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "directory") is Some(directory) &&
    directory.has_prefix("/") &&
    !directory.contains("\u{0000}") &&
    @decode.required(fields, "connections").bind(@decode.text)
    is Ok(connections) else {
    return Err(CustodyLost)
  }
  guard @decode.nonempty_text_field(fields, "standard_account") is Some(account) else {
    return Err(CustodyLost)
  }
  let standard_account = if account == "explicit" {
    None
  } else {
    guard account.has_prefix("sha256:") &&
      epoch_hex_bytes(account[7:].to_owned()) is Some(_) else {
      return Err(CustodyLost)
    }
    Some(account)
  }
  let definitions : Map[String, String] = Map([])
  if @decode.lookup(fields, "definitions") is Some(saved) {
    guard @decode.object_length(saved) is Some(count) && count > 0 else {
      return Err(CustodyLost)
    }
    for index in 0..<count {
      guard @decode.field_at(saved, index) is Some((connection_name, value)) &&
        @decode.text(value) is Ok(exact) &&
        @scalar.utf8_length_within(
          exact, local_project_rest_definition_max_bytes,
        )
        is Some(_) else {
        return Err(CustodyLost)
      }
      definitions[connection_name] = exact
    }
  }
  // The retained JSON text can contain structural whitespace after decoding
  // the envelope. The connections reader validates that exact original.
  guard @host.client_project_connections_admission_construction_inventory(
      connections,
    ).bind(@execution.preparation_representation_cost)
    is Some(construction) &&
    fund(construction, construction) else {
    return Err(ConfigurationLimit)
  }
  @host.admit_client_project_connections(connections)
  .map_err(_ => NativeLocalAdoptionIssue::CustodyLost)
  .map(connections => {
    directory,
    connections,
    selection_cid: original.document.cid,
    adoption_cid: original.adoption_cid,
    standard_account,
    signer: original.signer,
    definitions,
  })
}
