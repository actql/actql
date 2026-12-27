///|
/// Physical facts reported by the existing installation owner after checking
/// the selected state directory and its actual Journal file. FirstFile is
/// the original empty file of the admitted bootstrap, with the initialization
/// marker confirmed absent. RetainedMarker is the actual bounded marker body.
pub(all) enum ClientLocalJournalBootstrapObservation {
  FirstFile((UInt64, UInt64))
  RetainedMarker(Bytes)
  ExplicitRetryOfEmptyCatalog(Bytes)
  CommitUnknown
}

///|
pub(all) enum ClientLocalJournalAdoptionSelection {
  InitializeOriginal(ClientLocalJournalFirstAdoption)
  ObserveRetainedOriginal(ClientJournalPhysicalExactRow)
}

///|
/// A first file selected from the same initialization and settings original.
struct ClientLocalJournalFirstAdoption {
  settings : ClientLocalJournalSettingsOriginal
  row : ClientJournalPhysicalExactRow
}

///|
pub fn ClientLocalJournalFirstAdoption::exact_row(
  self : ClientLocalJournalFirstAdoption,
) -> ClientJournalPhysicalExactRow {
  self.row
}

///|
pub(all) enum ClientLocalJournalAdoptionIssue {
  ForeignState
  ChangedOriginal
  CommitUnknown
}

///|
/// The singleton that authenticates the existing installation and DB identity.
/// The Host selects and pays its exact body in the original borrowed scope.
pub fn client_local_journal_adoption_point() -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_LOCAL_JOURNAL_ADOPTION_NAMESPACE,
      key: CLIENT_LOCAL_JOURNAL_ADOPTION_KEY,
    },
    max_body_bytes: 8192L,
  }
}

///|
/// The existing exact initialization preimage and its selected state directory.
/// The physical owner compares the directory and holds its original lease.
struct ClientLocalJournalInstallationOriginal {
  initialization : Bytes
  store_id : ClientLocalStoreId
  settings_original : Bytes
  account_configuration_cid : String
  account : @authorization.AdmittedAccountConfiguration
  installation_root : (UInt64, UInt64)
  state_identity : (UInt64, UInt64)
  configuration_bytes : Int64
}

///|
/// Bind the already chosen canonical installation before its Journal opens.
/// The selected physical profile chooses the path. A directory name alone
/// never establishes this original initialization.
pub fn select_client_local_journal_installation(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  settings_original : Bytes,
  physical : ClientLocalInitializationPhysical,
  initialization_original : Bytes,
  settings_manifest~ : ClientLocalSettingsManifest? = None,
  selected_state_name~ : String = client_local_journal_state_directory(),
) -> Result[
  ClientLocalJournalInstallationOriginal,
  ClientLocalJournalAdoptionIssue,
] {
  prepare_client_local_journal_installation(
    account,
    account_original,
    settings_original,
    physical,
    retained_initialization=Some(initialization_original),
    settings_manifest~,
    selected_state_name~,
  )
}

///|
/// Prepare the initialization bytes shared by a first open and a retained
/// open. The caller owns the exclusive creation and the observed file; these
/// bytes do not select a first Journal or authorize a bootstrap Write.
pub fn prepare_client_local_journal_installation(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  settings_original : Bytes,
  physical : ClientLocalInitializationPhysical,
  retained_initialization~ : Bytes? = None,
  settings_manifest~ : ClientLocalSettingsManifest? = None,
  selected_state_name~ : String = client_local_journal_state_directory(),
) -> Result[
  ClientLocalJournalInstallationOriginal,
  ClientLocalJournalAdoptionIssue,
] {
  if physical.state_name != selected_state_name {
    return Err(ForeignState)
  }
  guard client_local_initialization_body_for_installation(
      account,
      account_original,
      settings_original,
      physical,
      allow_prepared_wire=true,
      settings_manifest~,
    )
    is Ok(initialization) else {
    return Err(ChangedOriginal)
  }
  let initialization = match retained_initialization {
    None => initialization
    Some(original) if original == initialization => original
    Some(_) => return Err(ChangedOriginal)
  }
  Ok({
    initialization,
    store_id: client_local_store_id_from_nonce(physical.nonce),
    settings_original,
    account_configuration_cid: account.configuration_cid(),
    account,
    installation_root: physical.parent,
    state_identity: physical.root,
    configuration_bytes: account_original.length().to_int64(),
  })
}

///|
pub fn ClientLocalJournalInstallationOriginal::initialization_body(
  self : Self,
) -> Bytes {
  self.initialization
}

///|
pub fn client_local_journal_installation_store_id(
  value : ClientLocalJournalInstallationOriginal,
) -> ClientLocalStoreId {
  value.store_id
}

///|
pub fn client_local_journal_installation_state(
  value : ClientLocalJournalInstallationOriginal,
) -> (UInt64, UInt64) {
  value.state_identity
}

///|
fn client_local_journal_markers_match(
  initialization : Bytes,
  configuration_generation : (UInt64, UInt64, Int64),
  database : (UInt64, UInt64),
  configuration_original : Bytes,
  journal_original : Bytes,
) -> Bool {
  client_local_configuration_custody_body(
    initialization, configuration_generation,
  )
  is Ok(configuration) &&
  configuration == configuration_original &&
  client_local_journal_custody_body(initialization, configuration, database)
  is Ok(journal) &&
  journal == journal_original
}

///|
/// Select the exact adoption row for the original state directory and DB.
/// The physical Host retains every create, write, COMMIT and return.
pub fn select_client_local_journal_adoption(
  installation : ClientLocalJournalInstallationOriginal,
  state_identity : (UInt64, UInt64),
  configuration_generation : (UInt64, UInt64, Int64),
  database_generation : (UInt64, UInt64, Int64),
  configuration_original : Bytes,
  journal_original : Bytes,
  observation : ClientLocalJournalBootstrapObservation,
  first_settings~ : ClientLocalJournalSettingsOriginal? = None,
) -> Result[
  ClientLocalJournalAdoptionSelection,
  ClientLocalJournalAdoptionIssue,
] {
  if state_identity != installation.state_identity {
    return Err(ForeignState)
  }
  if observation is CommitUnknown {
    return Err(CommitUnknown)
  }
  if configuration_generation.2 != installation.configuration_bytes ||
    database_generation.2 < 0L {
    return Err(ChangedOriginal)
  }
  guard client_local_journal_markers_match(
    installation.initialization,
    configuration_generation,
    (database_generation.0, database_generation.1),
    configuration_original,
    journal_original,
  ) else {
    return Err(ChangedOriginal)
  }
  let target = client_local_journal_adoption_point()
  let row : ClientJournalPhysicalExactRow = {
    namespace_name: target.key.namespace_name,
    row: { key: target.key.key, revision: 0L, body: journal_original, },
  }
  match observation {
    FirstFile(generation) if generation ==
      (database_generation.0, database_generation.1) &&
      database_generation.2 == 0L => {
      guard first_settings is Some(settings) &&
        settings.manifest.body == installation.settings_original else {
        return Err(ChangedOriginal)
      }
      Ok(InitializeOriginal({ settings, row, }))
    }
    RetainedMarker(body) if body == journal_original =>
      Ok(ObserveRetainedOriginal(row))
    ExplicitRetryOfEmptyCatalog(body) if body == journal_original => {
      guard first_settings is Some(settings) &&
        settings.manifest.body == installation.settings_original else {
        return Err(ChangedOriginal)
      }
      Ok(InitializeOriginal({ settings, row, }))
    }
    _ => Err(ChangedOriginal)
  }
}

///|
/// Verify the already stored singleton after a physical ACK or an independent
/// authorized Read. Missing or replaced evidence cannot select initialization.
pub fn confirm_client_local_journal_adoption(
  selection : ClientLocalJournalAdoptionSelection,
  row : ClientJournalPhysicalRow?,
) -> Bool {
  let expected = match selection {
    InitializeOriginal(first) => first.row.row
    ObserveRetainedOriginal(exact) => exact.row
  }
  row is Some(actual) &&
  actual.key == expected.key &&
  actual.revision == expected.revision &&
  actual.body == expected.body
}

///|
/// Select the existing singleton in the combined Store. The original physical
/// marker and its identity remain with the installation owner.
pub fn select_client_local_combined_store_adoption(
  installation : ClientLocalJournalInstallationOriginal,
  state_identity : (UInt64, UInt64),
  configuration_generation : (UInt64, UInt64, Int64),
  database_generation : (UInt64, UInt64, Int64),
  configuration_original : Bytes,
  journal_original : Bytes,
  observation : ClientLocalJournalBootstrapObservation,
  first_settings~ : ClientLocalJournalSettingsOriginal? = None,
) -> Result[
  (ClientLocalJournalAdoptionSelection, String),
  ClientLocalJournalAdoptionIssue,
] {
  select_client_local_journal_adoption(
    installation,
    state_identity,
    configuration_generation,
    database_generation,
    configuration_original,
    journal_original,
    observation,
    first_settings~,
  ).bind(original => {
    let expected = match original {
      InitializeOriginal(first) => first.row
      ObserveRetainedOriginal(exact) => exact
    }
    let custody_cid = "sha256:" + @sha.hex(expected.row.body)
    client_local_original_record_body([
      ("custody_cid", custody_cid),
      ("device", database_generation.0.to_string()),
      ("inode", database_generation.1.to_string()),
      ("store_id", installation.store_id.value),
      ("version", CLIENT_LOCAL_JOURNAL_CUSTODY_VERSION),
    ])
    .map_err(_ => ClientLocalJournalAdoptionIssue::ChangedOriginal)
    .map(body => {
      let row = { ..expected, row: { ..expected.row, body, }, }
      let selection = match original {
        InitializeOriginal(first) => InitializeOriginal({ ..first, row, })
        ObserveRetainedOriginal(_) => ObserveRetainedOriginal(row)
      }
      (selection, custody_cid)
    })
  })
}
