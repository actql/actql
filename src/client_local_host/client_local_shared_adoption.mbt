///|
pub(all) enum ClientLocalSharedAdoptionIssue {
  InvalidSharedAdoptionDeclaration
  ForeignSharedAdoptionRuntime
  ChangedSharedAdoptionFile
  SharedAdoptionOriginalAlreadySelected
  SharedAdoptionJournalOriginal(
    @publication_host.ClientLocalJournalAdoptionIssue
  )
  SharedAdoptionPublicationNotReturned
  ForeignSharedAdoptionPublication
  ForeignSharedAdoptionWrite
  SharedAdoptionWriteAlreadyStaged
  InvalidSharedAdoptionEpoch
}

///|
/// The checked declaration and the exact outputs of the existing SDK
/// issuers. The Host still owns first file creation and every physical ACK.
struct ClientLocalSharedAdoptionPrepared {
  account : @authorization.AdmittedAccountConfiguration
  account_original : Bytes
  physical : @publication_host.ClientLocalInitializationPhysical
  managed : @publication_host.ClientLocalOriginalManagedRoot
  selected_files : Array[@publication_host.ClientLocalSharedSettingsFile]
  sdk_files : Array[(String, Bytes)]
  roles : ClientLocalSharedSettingsRoles
  sdk_read : @publication.LocalSDKResultReadSelection
  mut files_selected : Bool
}

///|
fn shared_adoption_runtime_member_matches(
  members : Array[@publication_host.ClientNativeLocalRuntimeMember],
  role : String,
  wire : String?,
) -> Bool {
  match (members.iter().find_first(entry => entry.role == role), wire) {
    (None, None) => true
    (Some(entry), Some(wire)) => {
      let bytes = @utf8.encode(wire)
      entry.bytes == bytes.length().to_int64() &&
      entry.sha256 == @sha.hex(bytes)
    }
    _ => false
  }
}

///|
/// Use this only in the selected first-adoption flow with the actual
/// packaged Runtime, selected source directory and held state descriptor.
/// This prepares four DATA files and issues no current permission.
pub fn prepare_client_local_shared_adoption(
  configuration_name : String,
  selected_files : Array[@publication_host.ClientLocalSharedSettingsFile],
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  physical : @publication_host.ClientLocalInitializationPhysical,
  managed : @publication_host.ClientLocalOriginalManagedRoot,
  runtime : @publication_host.ClientNativeLocalRuntime,
  installed : ClientInstalledSequenceContracts?,
) -> Result[ClientLocalSharedAdoptionPrepared, ClientLocalSharedAdoptionIssue] {
  if selected_files.length() != 8 ||
    selected_files.any(file => {
      file.source_root != physical.source_root ||
      file.body.length() > 65536 ||
      file.original.size != file.body.length().to_int64() ||
      file.original.content_cid != "sha256:" + @sha.hex(file.body)
    }) ||
    !account.retains_original_bytes(account_original) ||
    physical.state_name !=
    @publication_host.client_local_journal_state_directory() {
    return Err(InvalidSharedAdoptionDeclaration)
  }
  let body = name => {
    selected_files
    .iter()
    .find_first(file => file.original.name == name)
    .map(file => file.body)
  }
  guard body(configuration_name) is Some(configuration) &&
    local_shared_operator_data(configuration_name, configuration)
    is Some(operator) &&
    operator.principal == "local-cli" &&
    operator.connection == "local" else {
    return Err(InvalidSharedAdoptionDeclaration)
  }
  let expected_names = [
    configuration_name,
    "environment.json",
    operator.run,
    operator.read,
    "run-policy-profile.json",
    "retention.json",
    "store.json",
    "runtime.json",
  ]
  guard expected_names.all(name => {
      selected_files.filter(file => file.original.name == name).length() == 1
    }) &&
    selected_files.all(file => expected_names.contains(file.original.name)) &&
    ![
      "compute.json", "result-policy.json", "retention-policy.json", "sdk-read.json",
    ].any(name => body(name) is Some(_)) &&
    body(operator.run).bind(shared_settings_run_cursor) is Some(run_cursor) &&
    admit_client_local_run_installation_data(run_cursor) is Ok(run) &&
    run.source_free is Some(values) &&
    values.fragment_body is Some(fragment) else {
    return Err(InvalidSharedAdoptionDeclaration)
  }
  let runtime_wire = @publication_host.client_native_local_runtime_original(
    runtime,
  )
  let members = @publication_host.client_native_local_runtime_members(runtime)
  guard body("runtime.json") == Some(@utf8.encode(runtime_wire)) &&
    body("environment.json") is Some(environment) else {
    return Err(ForeignSharedAdoptionRuntime)
  }
  let environment_wire = @utf8.decode(environment) catch {
    _ => return Err(ForeignSharedAdoptionRuntime)
  }
  for
    (role, wire) in [
      ("environment", Some(environment_wire)),
      ("registry", Some(values._observed_registry_body)),
      ("values", Some(values.values_body)),
      ("fragment", Some(fragment)),
      ("ordered", values.ordered_body),
      ("result-policy", Some(values.result_policy_wire)),
    ] {
    if !shared_adoption_runtime_member_matches(members, role, wire) {
      return Err(ForeignSharedAdoptionRuntime)
    }
  }
  guard admit_client_local_shared_settings_roles(
      operator, account, account_original, physical, managed, body, run,
    )
    is Some(roles) &&
    @publication_host.client_local_product_compute_original(
      values._observed_registry_body,
      values.values_body,
      fragment,
      values.ordered_body,
    )
    is Ok(compute) &&
    @publication.issue_local_sdk_result_read_selection(
      @publication_host.client_local_run_policy_profile_cid(roles.sdk_profile),
      roles.result_policy_cid,
      principal=operator.principal,
      connection=operator.connection,
    )
    is Ok(sdk_read) else {
    return Err(InvalidSharedAdoptionDeclaration)
  }
  // The originally admitted package token may be substituted only when all
  // four wires match this exact adopted Compute original.
  let compute_body = @utf8.encode(compute)
  let contracts = match installed {
    Some(original) if client_local_sequence_original_matches(
        original,
        values._observed_registry_body,
        values.values_body,
        fragment,
        values.ordered_body,
      ) => original
    _ => values.installed_contracts
  }
  Ok({
    account,
    account_original,
    physical,
    managed,
    selected_files: selected_files.copy(),
    sdk_files: [
      ("compute.json", compute_body),
      ("result-policy.json", @utf8.encode(values.result_policy_wire)),
      ("retention-policy.json", @utf8.encode(run.retention_policy_wire)),
      (
        "sdk-read.json",
        @utf8.encode(
          @publication.local_sdk_result_read_selection_wire(sdk_read),
        ),
      ),
    ],
    roles: {
      ..roles,
      run: {
        ..run,
        source_free: Some({ ..values, installed_contracts: contracts, }),
      },
    },
    sdk_read,
    files_selected: false,
  })
}

///|
/// The only files this prepared input adds to the selected source directory.
pub fn client_local_shared_adoption_fresh_files(
  prepared : ClientLocalSharedAdoptionPrepared,
) -> Array[(String, Bytes)] {
  prepared.sdk_files.copy()
}

///|
struct ClientLocalSharedAdoptionSealed {
  originals : @publication_host.ClientLocalSharedFirstSettingsOriginal
  settings : ClientLocalSharedSettingsData
  initialization : Bytes
  state : (UInt64, UInt64)
  mut first_file_selected : Bool
}

///|
/// Bind the real backed files to the same prepared original bytes. The
/// resulting existing 0.1 preimages may be used to prepare the Journal file.
pub fn seal_client_local_shared_adoption(
  prepared : ClientLocalSharedAdoptionPrepared,
  observed_files : Array[@publication_host.ClientLocalSharedSettingsFile],
) -> Result[ClientLocalSharedAdoptionSealed, ClientLocalSharedAdoptionIssue] {
  if prepared.files_selected {
    return Err(SharedAdoptionOriginalAlreadySelected)
  }
  if observed_files.length() != 12 {
    return Err(ChangedSharedAdoptionFile)
  }
  for observed in observed_files {
    let name = observed.original.name
    let matches = match
      prepared.selected_files
      .iter()
      .find_first(file => file.original.name == name) {
      Some(expected) =>
        expected.source_root == observed.source_root &&
        expected.original.device == observed.original.device &&
        expected.original.inode == observed.original.inode &&
        expected.original.size == observed.original.size &&
        expected.original.content_cid == observed.original.content_cid &&
        expected.body == observed.body
      None =>
        prepared.sdk_files.any(file => file.0 == name && file.1 == observed.body)
    }
    if !matches {
      return Err(ChangedSharedAdoptionFile)
    }
  }
  match
    @publication_host.seal_client_local_shared_settings_original(
      prepared.account,
      prepared.account_original,
      prepared.physical,
      prepared.managed,
      observed_files,
    ) {
    Err(issue) => Err(SharedAdoptionJournalOriginal(issue))
    Ok(originals) => {
      let (original, initialization) = @publication_host.client_local_shared_first_settings_originals(
        originals,
      )
      prepared.files_selected = true
      Ok({
        originals,
        settings: shared_settings_data(
          prepared.roles,
          prepared.sdk_read,
          original,
        ),
        initialization,
        state: prepared.physical.root,
        first_file_selected: false,
      })
    }
  }
}

///|
pub fn client_local_shared_adoption_originals(
  admitted : ClientLocalSharedAdoptionSealed,
) -> (ClientLocalSharedSettingsData, Bytes) {
  (admitted.settings, admitted.initialization)
}

///|
struct ClientLocalSharedAdoptionFirstFile {
  admitted : ClientLocalSharedAdoptionSealed
  adoption : @publication_host.ClientJournalPhysicalExactRow
  journal : (UInt64, UInt64)
  mut staged_rows : Array[@publication_host.ClientJournalPhysicalMutation]?
}

///|
/// Select exactly the original empty AQLB file. A retained marker, ambiguous
/// attempt or replaced descriptor cannot produce the initial Write input.
pub fn select_client_local_shared_adoption_first_file(
  admitted : ClientLocalSharedAdoptionSealed,
  state : (UInt64, UInt64),
  custody : @publication_host.ClientLocalSharedSettingsCustody,
  observation : @publication_host.ClientLocalJournalBootstrapObservation,
) -> Result[ClientLocalSharedAdoptionFirstFile, ClientLocalSharedAdoptionIssue] {
  if admitted.first_file_selected {
    return Err(SharedAdoptionOriginalAlreadySelected)
  }
  guard custody.initialization == admitted.initialization &&
    observation is @publication_host.FirstFile(journal) else {
    return Err(ForeignSharedAdoptionWrite)
  }
  match
    @publication_host.select_client_local_journal_adoption(
      admitted.settings.installation,
      state,
      custody.configuration_generation,
      custody.journal_generation,
      custody.configuration,
      custody.journal,
      observation,
    ) {
    Ok(@publication_host.InitializeOriginal(adoption)) => {
      admitted.first_file_selected = true
      Ok({ admitted, adoption, journal, staged_rows: None, })
    }
    Ok(_) => Err(ForeignSharedAdoptionWrite)
    Err(issue) => Err(SharedAdoptionJournalOriginal(issue))
  }
}

///|
/// The original Publication opener supplies its actual outcome and return.
/// These are separate from the Journal Write and its eventual outcome.
pub(all) enum ClientLocalSharedPublicationBootstrapObservation {
  PublicationCatalogCommittedAndReturned(
    @publication_host.ClientLocalPublicationStorePhysical,
    String
  )
  PublicationCatalogReconciledAndReturned(
    @publication_host.ClientLocalPublicationStorePhysical,
    String
  )
  PublicationCatalogNotReturned
}

///|
/// The Host lends the exact entered first AQLB Write, using its own original
/// physical BEGIN, query routing and insertion acknowledgements.
pub(all) struct ClientLocalSharedAdoptionWritePort[Write, E] {
  observe : (Write) -> Result[((UInt64, UInt64), (UInt64, UInt64)), E]
  insert : (Write, Array[@publication_host.ClientJournalPhysicalMutation]) -> Result[
    Unit,
    E,
  ]
}

///|
pub(all) enum ClientLocalSharedAdoptionStageIssue[E] {
  SharedAdoptionRefused(ClientLocalSharedAdoptionIssue)
  SharedAdoptionPhysical(E)
}

///|
/// Stage the original shared rows only once. The Publication result must
/// match the same original exclusive file after actual catalog return. The
/// Host exclusively owns the Journal COMMIT, rollback and scope return.
pub fn[Write, E] stage_client_local_shared_adoption_rows(
  first : ClientLocalSharedAdoptionFirstFile,
  publication_file : @publication_host.ClientLocalPublicationStorePhysical,
  publication : ClientLocalSharedPublicationBootstrapObservation,
  write : Write,
  port : ClientLocalSharedAdoptionWritePort[Write, E],
  authentication_key : Bytes,
) -> Result[Unit, ClientLocalSharedAdoptionStageIssue[E]] {
  if first.staged_rows is Some(_) {
    return Err(SharedAdoptionRefused(SharedAdoptionWriteAlreadyStaged))
  }
  let (physical, authority) = match publication {
    PublicationCatalogCommittedAndReturned(physical, authority)
    | PublicationCatalogReconciledAndReturned(physical, authority) =>
      (physical, authority)
    PublicationCatalogNotReturned =>
      return Err(SharedAdoptionRefused(SharedAdoptionPublicationNotReturned))
  }
  if physical != publication_file ||
    physical.database == first.journal ||
    select_client_local_shared_publication_store(
      first.admitted.settings,
      authority,
      physical,
    )
    is Err(_) {
    return Err(SharedAdoptionRefused(ForeignSharedAdoptionPublication))
  }
  match (port.observe)(write) {
    Ok((state, journal)) if state == first.admitted.state &&
      journal == first.journal => ()
    Ok(_) => return Err(SharedAdoptionRefused(ForeignSharedAdoptionWrite))
    Err(issue) => return Err(SharedAdoptionPhysical(issue))
  }
  let rows = match
    @publication_host.client_journal_genesis_initial_writes(authentication_key) {
    Ok(rows) => rows
    Err(_) => return Err(SharedAdoptionRefused(InvalidSharedAdoptionEpoch))
  }
  let adoption = first.adoption
  rows.push({
    target: { namespace_name: adoption.namespace_name, key: adoption.row.key, },
    expected_revision: None,
    body: adoption.row.body,
  })
  rows.append(
    @publication_host.client_local_shared_first_settings_writes(
      first.admitted.originals,
    ),
  )
  // Retain the planned bytes before the first physical insertion. A failed
  // or uncertain attempt may compare these later; it may never offer again.
  first.staged_rows = Some(rows)
  (port.insert)(write, rows.copy()).map_err(issue => {
    SharedAdoptionPhysical(issue)
  })
}

///|
/// Borrow the original staged bytes for an independent, read-only outcome
/// observation. This does not certify a Write or its return.
pub fn client_local_shared_adoption_initial_rows(
  first : ClientLocalSharedAdoptionFirstFile,
) -> Array[@publication_host.ClientJournalPhysicalMutation]? {
  first.staged_rows.map(rows => rows.copy())
}
