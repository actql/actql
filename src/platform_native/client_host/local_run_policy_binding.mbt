///|
// Retained selected originals plus the existing physical Host, not a public
// profile CID or an allow callback. This binding issues no Policy or grant.
struct NativeLocalRunPolicyBinding {
  host : NativeLocalHostConnection
  crypto : @crypto.Library
  principal : String
  connection : String
  scope : String
  files : Array[NativeLocalSelectedFile]
  read_file : NativeLocalSelectedFile
  run_file : NativeLocalSelectedFile
  retention_file : NativeLocalSelectedFile
  store_file : NativeLocalSelectedFile
  origin : NativeLocalRunPolicyOrigin
  profile : @host.ClientLocalRunPolicyProfile
  selected_result_policy_cid : String?
  read_selection_cid : String
  sdk_read : @publication.LocalSDKResultReadSelection?
  sdk_store : @local.ClientLocalRunInstallationData?
  https_write : NativeLocalConfiguredHttpsWrite?
  local_source_answer : NativeLocalSourceHostAnswer?
  preparation_claim : NativeLocalPreparationClaim?
  debug_resume : NativeLocalDebugResume?
}

///|
pub fn NativeLocalRunPolicyBinding::subjects(self : Self) -> (String, String) {
  (self.principal, self.connection)
}

///|
pub fn NativeLocalRunPolicyBinding::configured_https_write(
  self : Self,
) -> (String, NativeLocalConfiguredHttpsWrite)? {
  self.https_write.map(write => (self.scope, write))
}

///|
/// The portable installation and an operator configuration have different
/// selected inputs. The portable driver consumes only its installed policy.
pub fn NativeLocalRunPolicyBinding::is_sdk_product(self : Self) -> Bool {
  self.sdk_read is Some(_)
}

///|
pub fn NativeLocalRunPolicyBinding::run_installation_name(
  self : Self,
) -> String {
  self.run_file.name
}

///|
/// The Store DATA from this binding's exact adopted SDK originals.
pub fn NativeLocalRunPolicyBinding::sdk_publication_store(
  self : Self,
) -> @local.ClientLocalRunInstallationData? {
  self.sdk_store
}

///|
// The binding keeps the selected Run file even without the portable Store.
fn NativeLocalRunPolicyBinding::submission_namespace(self : Self) -> String? {
  if self.sdk_publication_store() is Some(installation) {
    return Some(installation.namespace_id)
  }
  try {
    Some(
      read_policy_text(
        local_run_policy_run_fields(self.run_file.body),
        "namespace_id",
        128,
      ),
    )
  } catch {
    LocalReadPolicyStop(_) => None
  }
}

///|
priv enum NativeLocalRunPolicyOrigin {
  Selected
  Upgraded(Bytes, String)
}

///|
/// An accepted policy may carry the same Run and Submission for a first-start
/// retry. Only the existing physical-start claim can grant execution.
pub(all) struct NativeLocalAcceptedRunPolicy {
  original : @host.ClientLocalRunPolicyOriginal
  unstarted : (
    @publication.PublicationContract,
    NativeClientSubmittedIntentRecord,
  )?
}

///|
/// Pending requires a first acceptance. Accepted retains the original policy.
pub(all) enum NativeLocalRunPolicyPreparation {
  Accepted(NativeLocalAcceptedRunPolicy)
  Pending(@publication.PublicationContract, String)
}

///|
// A captured operation uses the same original Read for the selected file and
// current fence. The standalone Host keeps its own selected-file check.
fn local_run_policy_selected(
  host : NativeLocalHostConnection,
  name : String,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[NativeLocalSelectedFile, NativeClientRunJournalIssue] {
  let selected = match capture {
    None => host.selected_configuration(name)
    Some(original) => {
      guard original.opening is JournalAcquired(current) &&
        physical_equal(current, host) else {
        return Err(CustodyLost)
      }
      original.selected_configuration_in_original_read(name)
    }
  }
  guard selected is Ok(body) &&
    host.session.settings.files.iter().find_first(file => file.name == name)
    is Some(file) &&
    file.body == body else {
    return Err(CustodyLost)
  }
  Ok(file)
}

///|
// The existing bounded full-parse/metadata projection preserves the selected
// Run original. No filename search, new parser or replacement policy is used.
fn local_run_policy_run_fields(
  run : Bytes,
) -> @decode.ObjectView raise LocalReadPolicyStop {
  let cursor = @host.client_local_run_policy_metadata_cursor(run).unwrap_or_else(() => {
      raise LocalReadPolicyStop(InvalidOriginal)
    },
  )
  let root = read_policy_decoded(
    @decode.closed_object(cursor, ["native", "version"]),
  )
  if read_policy_text(root, "version", 32) != "actql-config/0.1" {
    raise LocalReadPolicyStop(InvalidOriginal)
  }
  let native = read_policy_decoded(
    @decode.closed_object(read_policy_field(root, "native"), ["run"]),
  )
  read_policy_decoded(
    @decode.closed_object(
      read_policy_field(native, "run"),
      @host.client_local_run_installation_fields(),
    ),
  )
}

///|
fn local_run_policy_source_free_original(
  fields : @decode.ObjectView,
) -> @publication.CapturedEffectDependencyBody raise LocalReadPolicyStop {
  let values = read_policy_decoded(
    @decode.closed_object(read_policy_field(fields, "source_free"), [
      "result_policy_cid", "result_policy_wire",
    ]),
  )
  let policy_wire = read_policy_text(values, "result_policy_wire", 8192)
  let policy_cid = read_policy_text(values, "result_policy_cid", 71)
  @host.admit_source_free_result_policy_body(
    policy_cid, policy_wire, 8192, 512, 8,
  ).unwrap_or_else(() => raise LocalReadPolicyStop(InvalidOriginal))
}

///|
// Extract only actual selected originals. The old absolute retention body is
// admitted as an original dependency, never interpreted as a rolling lifetime.
fn local_run_policy_common_originals(
  account : Bytes,
  run : Bytes,
  retention : Bytes,
  store : Bytes,
) -> Result[
  (@host.ClientLocalProductCommonOriginals, String),
  NativeClientRunJournalIssue,
] {
  try {
    let fields = local_run_policy_run_fields(run)
    let policy = local_run_policy_source_free_original(fields)
    let originals : @host.ClientLocalProductCommonOriginals = {
      account,
      retention_dependencies: retention,
      retention_policy: @utf8.encode(
        read_policy_text(fields, "retention_policy_wire", 8192),
      ),
      store,
      result_policy: @utf8.encode(
        @publication.captured_effect_dependency_body_json(policy),
      ),
    }
    Ok((originals, @publication.captured_effect_dependency_body_cid(policy)))
  } catch {
    LocalReadPolicyStop(_) => Err(CustodyLost)
  }
}

///|
/// A distinct profile must be explicitly present in the adopted selection.
/// Legacy installations without it remain absolute; no discovery or repair is
/// performed. All five configuration originals retain their file generations.
pub fn NativeLocalHostConnection::bind_run_policy_profile(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  profile_file : String,
  read_file : String,
  run_file : String,
  retention_file : String,
  store_file : String,
) -> Result[NativeLocalRunPolicyBinding, NativeClientRunJournalIssue] {
  self.bind_run_policy_profile_with_capture(
    crypto,
    principal,
    connection,
    profile_file,
    read_file,
    run_file,
    retention_file,
    store_file,
    ReadRunPolicy,
  )
}

///|
fn NativeLocalHostConnection::bind_run_policy_profile_with_capture(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  profile_file : String,
  read_file : String,
  run_file : String,
  retention_file : String,
  store_file : String,
  access : NativeRunPolicyAccess,
  capture~ : NativeLocalJournalCapture? = None,
  reads~ : NativeClientJournalReadAccess? = None,
  sdk_roles~ : @host.ClientLocalProductSDKSettings? = None,
  https_authority~ : NativeLocalPolicyAuthority? = None,
) -> Result[NativeLocalRunPolicyBinding, NativeClientRunJournalIssue] {
  if sdk_roles is Some(roles) &&
    (
      capture is None ||
      reads is None ||
      self.session.canonical_journal is None ||
      profile_file != roles.profile ||
      read_file != roles.sdk_read ||
      run_file != roles.compute ||
      retention_file != roles.retention ||
      store_file != roles.store
    ) {
    return Err(CustodyLost)
  }
  if capture is Some(original) &&
    !(original.opening is JournalAcquired(host) && physical_equal(host, self)) {
    return Err(CustodyLost)
  }
  let names = [profile_file, read_file, run_file, retention_file, store_file]
  if sdk_roles is Some(roles) {
    names.push(roles.retention_policy)
    names.push(roles.result_policy)
  }
  // All these names select immutable files from one entered command Read.
  if capture is Some(original) &&
    original.read_operation.may_reuse() &&
    original.check_current_in_original_read() is Err(_) {
    return Err(CustodyLost)
  }
  let files : Array[NativeLocalSelectedFile] = []
  for name in names {
    if files.any(file => file.name == name) {
      return Err(CustodyLost)
    }
    let selected : Result[NativeLocalSelectedFile, NativeClientRunJournalIssue] = match
      capture {
      Some(original) => {
        if !original.read_operation.may_reuse() &&
          original.selected_configuration_in_original_read(name) is Err(_) {
          return Err(CustodyLost)
        }
        match
          self.session.settings.files
          .iter()
          .find_first(file => file.name == name) {
          Some(file) => Ok(file)
          None => Err(CustodyLost)
        }
      }
      None => local_run_policy_selected(self, name)
    }
    match selected {
      Ok(file) => files.push(file)
      Err(issue) => return Err(issue)
    }
  }
  let (originals, result_policy_cid) = if sdk_roles is Some(_) {
    // The portable install already keeps the two policy bodies separately.
    // They participate in the same current check as the original SDK read.
    let originals : @host.ClientLocalProductCommonOriginals = {
      account: self.session.source_body,
      retention_dependencies: files[3].body,
      retention_policy: files[5].body,
      store: files[4].body,
      result_policy: files[6].body,
    }
    (originals, files[6].content_cid)
  } else {
    match
      local_run_policy_common_originals(
        self.session.source_body,
        files[2].body,
        files[3].body,
        files[4].body,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  let text = @utf8.decode(files[0].body) catch { _ => return Err(Encoding) }
  let https_originals = https_authority.bind(_ => self.configured_https_policy)
  let profile = if https_originals is Some(selected) {
    selected.saved_policy().0
  } else {
    match @host.admit_client_local_run_policy_profile(text, originals) {
      Ok(value) => value
      Err(_) => return Err(CustodyLost)
    }
  }
  let (principal, connection, sdk_read) = if https_originals is Some(selected) {
    let (read, _, _) = @host.client_local_node_values_installed_read_originals(
      selected,
    )
    let (principal, connection, _) = @host.client_local_node_values_installed_control(
      selected,
    )
    (principal, connection, Some(read))
  } else if sdk_roles is Some(_) {
    let sdk_read = files[1]
    guard run_metadata_construction(self.database, reads) is Some(prepare) &&
      @scalar.admit_utf8_length(text, SAVED_SDK_READ_BYTES) is Ok(profile_bytes) &&
      saved_sdk_read_construction_working(sdk_read.body.length(), profile_bytes)
      is Some((execution, raw)) else {
      return Err(CapacityExceeded)
    }
    match prepare(0L, execution, raw) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let wire = @utf8.decode(sdk_read.body) catch { _ => return Err(Encoding) }
    let profile_cid = @host.client_local_run_policy_profile_cid(profile)
    let (selected_principal, selected_connection, read) = if self.session.saved_account
      is Some(account) {
      guard self.session.canonical_journal is Some(installation) &&
        @publication.local_sdk_requested_named_result_read_candidate_connection(
          sdk_read.body,
        )
        is Some(candidate) &&
        @host.admit_client_local_product_retained_standard_sdk_control(
          installation,
          self.session.configuration,
          wire,
          profile_cid,
          result_policy_cid,
          candidate,
          account.principal,
          account.body,
        )
        is Ok(control) else {
        return Err(AuthorizationDenied)
      }
      control
    } else {
      guard self.session.canonical_journal is Some(installation) &&
        @host.admit_client_local_product_installed_sdk_read(
          installation, wire, profile_cid, result_policy_cid,
        )
        is Ok(read) else {
        return Err(CustodyLost)
      }
      (principal, connection, read)
    }
    if @publication.local_sdk_result_read_selection_cid(read) !=
      sdk_read.content_cid {
      return Err(CustodyLost)
    }
    (selected_principal, selected_connection, Some(read))
  } else {
    (principal, connection, None)
  }
  let selected_scope = match (capture, https_authority) {
    (Some(original), Some(authority)) =>
      if authority.belongs_to_original_read(original) {
        Ok(authority.scope)
      } else {
        Err(NativeLocalAdoptionIssue::CustodyLost)
      }
    (Some(original), None) =>
      original.authority_scope_cid_in_original_read(principal, connection)
    (None, _) => self.authority_scope_cid(principal, connection, crypto)
  }
  let scope = match selected_scope {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let sdk_store = if sdk_roles is Some(_) {
    native_timing_count(31)
    guard sdk_read is Some(read) else { return Err(CustodyLost) }
    match
      @local.admit_client_local_standard_saved_store(
        self.session.source_path,
        principal,
        originals.store,
        originals.retention_policy,
        read,
      ) {
      Ok(store) => Some(store)
      Err(_) => return Err(CustodyLost)
    }
  } else {
    None
  }
  // The read original's identity is retained independently of Run submit.
  // Its disclosure selectors and expiry still require the read Policy Owner.
  let binding : NativeLocalRunPolicyBinding = {
    host: self,
    crypto,
    principal,
    connection,
    scope,
    files,
    read_file: files[1],
    run_file: files[2],
    retention_file: files[3],
    store_file: files[4],
    origin: Selected,
    profile,
    selected_result_policy_cid: Some(result_policy_cid),
    read_selection_cid: files[1].content_cid,
    sdk_read,
    sdk_store,
    https_write: None,
    local_source_answer: None,
    preparation_claim: None,
    debug_resume: None,
  }
  let current = match (capture, https_authority) {
    (Some(_), Some(_)) => true
    (Some(original), None) if access is LookupOriginalCancellation =>
      binding.current_run_policy_authority(original, None, access)
    (Some(original), None) =>
      binding.current_run_policy_authority(original, None, ReadRunPolicy) ||
      (
        access is PrepareRunPolicy &&
        binding.current_run_policy_authority(original, None, PrepareRunPolicy)
      )
    (None, _) => binding.current_for(self.journal, None, false)
  }
  if !current {
    return Err(AuthorizationDenied)
  }
  Ok(binding)
}

///|
fn NativeLocalRunPolicyBinding::current_for(
  self : NativeLocalRunPolicyBinding,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity?,
  new_submission : Bool,
) -> Bool {
  if !physical_equal(self.host.journal, journal) ||
    !(self.host.authority_scope_cid(
      self.principal,
      self.connection,
      self.crypto,
    )
    is Ok(current) &&
    current == self.scope) ||
    (
      request is Some(original) &&
      @host.client_request_authority_scope_cid(original) != self.scope
    ) {
    return false
  }
  for file in self.files {
    if !(self.host.selected_configuration(file.name) is Ok(body) &&
      body == file.body) {
      return false
    }
  }
  if self.origin is Upgraded(packet, _) {
    guard self.host.database.read(
        "client_local_installation_originals", local_policy_upgrade_key,
      )
      is Ok(row) &&
      row.revision == 0L &&
      row.body == packet else {
      return false
    }
    if self.host.with_installation_custody(() => Ok(())) is Err(_) {
      return false
    }
  }
  let operations = if new_submission {
    ["submit", "publish", "read"]
  } else {
    ["read"]
  }
  for operation in operations {
    if !(self.host.authorize({
        principal: self.principal,
        connection: self.connection,
        resource: "run",
        operation,
      })
      is Ok(@authorization.Allow(_))) {
      return false
    }
  }
  true
}

///|
const SAVED_SDK_READ_BYTES : Int32 = 8192

///|
fn saved_sdk_read_construction_working(
  input_bytes : Int32,
  profile_bytes : Int32,
) -> (Int64, Int64)? {
  guard input_bytes > 0 &&
    input_bytes <= SAVED_SDK_READ_BYTES &&
    profile_bytes > 0 &&
    profile_bytes <= SAVED_SDK_READ_BYTES &&
    native_metadata_string_writer_working(
      SAVED_SDK_READ_BYTES,
      SAVED_SDK_READ_BYTES.to_int64(),
      32,
      4,
    )
    is Some((_, writer, raw)) &&
    @encode.hash_writer_construction_inventory(0, 0) is Some(hash) else {
    return None
  }
  // The codec can write both the requested original and the legacy Worker
  // comparison before it returns. Both writer peaks are covered. UTF-8
  // decoding owns the UTF-16 backing and its result. The two CID computations
  // own encoded bytes and fixed SHA scratch. Input and profile text are borrowed.
  // The fixed controls cover the views, decoder errors, typed selection,
  // prefixed CID strings, and the alternate's result/issue carriers.
  guard @execution.preparation_representation_cost({
      record_headers: 2L * hash.record_headers + 24L,
      reference_slots: 2L * hash.reference_slots + 24L,
      scalar_words: 2L * hash.scalar_words + 24L,
      owned_utf16_units: 2L * hash.owned_utf16_units +
      2L * input_bytes.to_int64() +
      142L,
      owned_wire_bytes: 2L * hash.owned_wire_bytes +
      profile_bytes.to_int64() +
      input_bytes.to_int64(),
    })
    is Some(other) &&
    @execution.checked_preparation_add_product(other, writer, 2L)
    is Some(execution) else {
    return None
  }
  // The full writer's buffer also bounds each decoded String/array, UTF-8
  // byte backing and fixed SHA allocation on this selected Native runtime.
  Some((execution, raw))
}

///|
// A saved policy may name the exact SDK role of the same adoption. The current
// stdout sink and grant always come from the separate Native read selection.
fn NativeLocalRunPolicyBinding::recognizes_adopted_sdk_read(
  self : NativeLocalRunPolicyBinding,
  capture : NativeLocalJournalCapture,
  cid : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[Bool, NativeClientRunJournalIssue] {
  guard self.origin is Selected &&
    capture.read_operation.is_entered() &&
    self.selected_result_policy_cid is Some(policy_cid) &&
    local_run_policy_selected(self.host, "sdk-read.json", capture=Some(capture))
    is Ok(file) &&
    file.content_cid == cid &&
    file.body.length() > 0 &&
    file.body.length() <= SAVED_SDK_READ_BYTES else {
    return Ok(false)
  }
  guard run_metadata_construction(self.host.database, reads) is Some(prepare) &&
    @scalar.admit_utf8_length(
      @host.client_local_run_policy_profile_wire(self.profile),
      SAVED_SDK_READ_BYTES,
    )
    is Ok(profile_bytes) &&
    saved_sdk_read_construction_working(file.body.length(), profile_bytes)
    is Some((execution, raw)) else {
    return Err(CapacityExceeded)
  }
  prepare(0L, execution, raw).map(_ => {
    matches_saved_sdk_read(
      file.body,
      cid,
      @host.client_local_run_policy_profile_cid(self.profile),
      policy_cid,
      self.principal,
      self.connection,
    )
  })
}

///|
fn matches_saved_sdk_read(
  body : Bytes,
  cid : String,
  profile_cid : String,
  policy_cid : String,
  principal : String,
  connection : String,
) -> Bool {
  if body.length() > SAVED_SDK_READ_BYTES {
    return false
  }
  let wire = @utf8.decode(body) catch { _ => return false }
  @publication.admit_local_sdk_result_read_selection(
    wire,
    profile_cid,
    policy_cid,
    principal~,
    connection~,
  )
  is Ok(original) &&
  @publication.local_sdk_result_read_selection_uses_installed_result_authority(
    original,
  ) &&
  @publication.local_sdk_result_read_selection_cid(original) == cid
}

///|
fn NativeLocalRunPolicyBinding::admit_saved_run_policy(
  self : NativeLocalRunPolicyBinding,
  record : NativeClientRunRecord,
  reference : NativeClientSubmissionReference,
  stdout_restore : NativeLocalJournalCapture?,
  reads : NativeClientJournalReadAccess?,
) -> Result[@host.ClientLocalRunPolicyOriginal, NativeClientRunJournalIssue] {
  let journal = self.host.journal
  let key = @host.client_request_scope_cid(record.request)
  guard (journal.operation_active || journal.transaction_active) &&
    @host.select_client_journal_run_row(journal.admitted_record, key)
    is Some(row) &&
    physical_equal(row.record, record) &&
    record.local_run_policy_originals is Some(wire) &&
    record.observation_original is Some(observed) else {
    return Err(CustodyLost)
  }
  if journal.borrow_admitted_run_decode(reads) is Err(issue) {
    return Err(issue)
  }
  let mut construction_issue : NativeClientRunJournalIssue? = None
  let alternate : ((String) -> Bool)? = stdout_restore.map(capture => {
    cid => {
      match self.recognizes_adopted_sdk_read(capture, cid, reads) {
        Ok(matches) => matches
        Err(issue) => {
          construction_issue = Some(issue)
          false
        }
      }
    }
  })
  let evidence = match
    @host.inspect_client_saved_run_policy_evidence(
      reference.original,
      { key: row.key, body: row.body, revision: row.revision, },
      record.request,
      record.definition,
      wire,
      () => Ok(observed.observation),
      NativeClientRunJournalIssue::CustodyLost,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = @host.admit_client_saved_run_original_policy(
    evidence,
    self.profile,
    self.host.adoption_cid(),
    self.read_selection_cid,
    admit_alternate_read_selection=alternate,
  )
  match construction_issue {
    Some(issue) => Err(issue)
    None => original.map_err(_ => CustodyLost)
  }
}

///|
// Read-only archive validation inside the existing read-evidence custody walk.
// It does not begin a nested transaction, sample time or reopen a payload.
fn NativeLocalRunPolicyBinding::restore_read_original(
  self : NativeLocalRunPolicyBinding,
  record : NativeClientRunRecord,
  reads~ : NativeClientJournalReadAccess? = None,
  capture~ : NativeLocalJournalCapture? = None,
  stdout~ : Bool = false,
) -> Result[
  (NativeClientSubmissionReference, @host.ClientLocalRunPolicyOriginal),
  NativeClientRunJournalIssue,
] {
  let current = () => {
    match capture {
      None => self.current_for(self.host.journal, Some(record.request), false)
      Some(original) =>
        self.current_in_original_read(original, Some(record.request), false)
    }
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  guard record.local_run_policy_originals is Some(wire) else {
    return Err(CustodyLost)
  }
  let references = match
    @host.client_saved_run_policy_read_references(@utf8.encode(wire)) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let reference = native_submission_reference_record(
    references.submission_reference,
  )
  match
    self.host.journal.verify_submission_locked(
      self.host.epoch,
      reference,
      self.scope,
      current(),
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard self.host.journal.retained_submission(reference, reads~)
    is Ok(Some(submission)) &&
    submission.run_admission is Some(admission) &&
    @host.client_request_identity_relation(admission.request, record.request) ==
    @host.SameRequest &&
    admission.run_definition_cid ==
    @publication.publication_contract_identity(record.definition) else {
    return Err(CustodyLost)
  }
  let original = match
    self.admit_saved_run_policy(
      record,
      reference,
      if stdout {
        capture
      } else {
        None
      },
      reads,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  Ok((reference, original))
}

///|
/// Look up the original operation before considering any new Policy issuance.
/// An accepted request reuses its saved Policy/issuance time even when the
/// supplied candidate observation time is invalid or later. Unknown/missing
/// custody never becomes Pending. The CLI supplies its actual clock only for
/// a genuinely new first acceptance candidate; the transaction still decides
/// the winning Run and prevents concurrent candidates from replacing it.
pub fn NativeLocalRunPolicyBinding::prepare_submission_policy(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  observed_at : String,
  now : Double,
) -> Result[NativeLocalRunPolicyPreparation, NativeClientRunJournalIssue] {
  self.prepare_submission_policy_with_operations(
    reference,
    preparation,
    request,
    observed_at,
    now,
    () => self.current_for(self.host.journal, Some(request), false),
    () => self.current_for(self.host.journal, Some(request), true),
    () => self.current_for(self.host.journal, Some(request), true),
    operations=standalone_journal_access(self.host.database),
  )
}

///|
// Pure checked identity for pending lifetime selection, not Run admission.
fn native_local_run_policy_preparation_identity(
  preparation : NativeClientSubmittedPreparation,
) -> Result[@host.ClientProgramIdentity, NativeClientRunJournalIssue] {
  // Pending lifetime selection binds checked identity only. Execution shape,
  // original managed Plan and current authority are checked at acceptance.
  Ok(
    match preparation.preparation {
      Computation(prepared) => @host.prepared_client_identity(prepared)
      EffectComputation(prepared) =>
        @host.prepared_client_effect_identity(prepared)
    },
  )
}

///|
// Preserve legacy Values acceptance. A Source caller must instead retain the
// genuine live preparation-owned Run, its SAME Request and original compiler
// artifact. These pure projections grant no Host/Read/physical start authority.
fn native_local_run_policy_compilation_original(
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  managed : @local.ClientInstalledManagedRun?,
  definition : @publication.PublicationContract,
) -> Bool {
  if @strategy.graph_source_free_inputs_complete(
      @host.prepared_client_graph(prepared),
    ) {
    return true
  }
  guard managed is Some(run) else { return false }
  if @local.terminal_serialization_run_matches(
      run, request, prepared, compiled, definition,
    ) {
    return true
  }
  guard @local.installed_managed_preparation_admission_original(
      run, prepared, request,
    )
    is Some(_) &&
    @local.installed_managed_capture_publication_geometry_original(
      run, prepared, request,
    )
    is Some(_) &&
    @local.installed_managed_run_compilation_original(run, prepared)
    is Some(compilation) else {
    return false
  }
  @host.client_compiled_run_matches_pure_compilation(
    compiled, prepared, compilation,
  )
}

///|
fn NativeLocalRunPolicyBinding::prepare_submission_policy_with_operations(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  observed_at : String,
  now : Double,
  current_read : () -> Bool,
  current_preparation : () -> Bool,
  current_submission : () -> Bool,
  operations~ : NativeClientJournalOperationAccess,
  replay_unstarted~ : Bool = false,
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
) -> Result[NativeLocalRunPolicyPreparation, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let before_run : () -> Result[Unit, NativeClientRunJournalIssue] = () => {
    if current_read() {
      Ok(())
    } else {
      Err(AuthorizationDenied)
    }
  }
  let current_intent = () => current_read() || current_preparation()
  let recovery_offered = match
    self.host.journal.lookup_submitted_intent_with_operations(
      self.host.epoch,
      reference,
      self.scope,
      current_intent(),
      now,
      operations~,
      before_run=Some(before_run),
    ) {
    Ok(Submitted(original)) => original.unstarted_run_replay
    Ok(UnresolvedSubmissionHistory) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  let identity = match
    native_local_run_policy_preparation_identity(preparation) {
    Ok(identity) => identity
    Err(issue) => return Err(issue)
  }
  if identity.program_definition_cid !=
    @host.client_request_program_cid(request) ||
    identity.parameter_values_cid !=
    @host.client_request_parameters_cid(request) {
    return Err(ChangedIntent)
  }
  self.host.journal.transaction_with_reads(
    () => {
      if !current_intent() {
        return Err(AuthorizationDenied)
      }
      let original = match
        self.host.journal.retained_submission(
          reference,
          reads~,
          before_run=Some(before_run),
        ) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if @host.client_submitted_intent_cid(original.intent) !=
        preparation.intent_cid {
        return Err(ChangedIntent)
      }
      if original.run_admission is Some(admission) {
        if @host.client_request_identity_relation(admission.request, request) !=
          @host.SameRequest {
          return Err(ChangedIntent)
        }
        let run = match self.host.journal.retained(request, reads~) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        guard admission.run_definition_cid ==
          @publication.publication_contract_identity(run.definition) else {
          return Err(CustodyLost)
        }
        let saved = match
          self.admit_saved_run_policy(run, reference, None, reads) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if !current_read() {
          return Err(AuthorizationDenied)
        }
        if target_recovery is Some(target) {
          guard target.selected.kind == @checkpoint.ReadAccess &&
            target.selected.matches_resume(run, original) &&
            current_submission() else {
            return Err(ForeignRun)
          }
        }
        let unstarted = if self.debug_resume is Some(debug) {
          guard replay_unstarted &&
            target_recovery is None &&
            debug.matches_run(original, run) &&
            current_submission() else {
            return Err(ForeignRun)
          }
          Some((run.definition, original))
        } else if replay_unstarted &&
          recovery_offered &&
          supports_unstarted_computation_replay(preparation) &&
          original.can_replay_unstarted_run(run) &&
          current_submission() {
          Some((run.definition, original))
        } else {
          None
        }
        return Ok(Accepted({ original: saved, unstarted, }))
      }
      if target_recovery is Some(_) || self.debug_resume is Some(_) {
        return Err(CustodyLost)
      }
      // A pre-existing Run with missing admission is lost custody, not a new
      // first acceptance and not permission to issue another lifetime.
      match self.host.journal.retained(request, reads~) {
        Ok(None) => ()
        Ok(Some(_)) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let current_pending = if original.preparation_checkpoint is Some(_) {
        current_submission
      } else {
        current_preparation
      }
      if !current_pending() {
        return Err(AuthorizationDenied)
      }
      let issued_at = match
        (self.preparation_claim, original.preparation_checkpoint) {
        (None, None) => observed_at
        (Some(claim), Some(selected)) if claim.lease.record == selected &&
          claim.lease.current(@env.now().reinterpret_as_int64()) &&
          selected.request == request &&
          !original.cancelled_before_admission =>
          selected.artifact.checkpoint.created_at
        _ => return Err(Checkpoint(NeedsOriginalContinuation))
      }
      let policy = match
        @host.issue_client_local_run_retention_policy(self.profile, issued_at) {
        Ok(value) => value
        Err(_) => return Err(CustodyLost)
      }
      if !current_pending() {
        return Err(AuthorizationDenied)
      }
      if self.preparation_claim is Some(claim) &&
        (
          @publication.publication_contract_identity(policy) !=
          claim.original.material.retention_cid ||
          @publication.result_retention_interval_state(policy, observed_at) !=
          Ok("available")
        ) {
        return Err(Checkpoint(NeedsOriginalContinuation))
      }
      Ok(Pending(policy, issued_at))
    },
    reads~,
  )
}

///|
/// Accept exact checked computation and already-issued original in the existing
/// transaction. This does not issue a lifetime, start work or grant Result read.
pub fn NativeLocalRunPolicyBinding::accept_submitted_run(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  original : @host.ClientLocalRunPolicyOriginal,
  now : Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  self.accept_submitted_run_with_operations(
    reference,
    preparation,
    request,
    compiled,
    definition,
    original,
    now,
    () => self.current_for(self.host.journal, Some(request), true),
    operations=standalone_journal_access(self.host.database),
  )
}

///|
fn NativeLocalRunPolicyBinding::accept_submitted_run_with_operations(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  original : @host.ClientLocalRunPolicyOriginal,
  now : Double,
  current : () -> Bool,
  operations~ : NativeClientJournalOperationAccess,
  managed~ : @local.ClientInstalledManagedRun? = None,
  infer_materials~ : @host.ClientLocalNodeInferFirstWriteMaterials? = None,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
  captured_task_materials~ : @host.ClientLocalNodeCapturedTaskFirstWriteMaterials? = None,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let current_authority = () => {
    guard current() else { return false }
    if self.preparation_claim is Some(claim) &&
      (
        !claim.lease.current(@env.now().reinterpret_as_int64()) ||
        !claim.original.current(self, true)
      ) {
      return false
    }
    match source_delegation {
      None => true
      Some(original) =>
        match self.https_write {
          Some(write) =>
            write.authority
            .configured_https_write_account()
            .map(account => original.current_account(account))
            .unwrap_or(false)
          None => original.current_account(self.host.session.configuration)
        }
    }
  }
  match
    self.host.journal.authorize_submitted_run(
      self.host.epoch,
      reference,
      request,
      self.scope,
      current_authority(),
      now,
      operations~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard preparation.preparation is Computation(prepared) else {
    return Err(UnsupportedPreparation)
  }
  if !native_local_run_policy_compilation_original(
      prepared, request, compiled, managed, definition,
    ) {
    return Err(UnsupportedPreparation)
  }
  match
    self.host.journal.validate_prepared_run_binding(
      request, prepared, compiled, definition,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let ref_record = reference.original
  if @host.admit_client_local_run_policy_original(
      @host.client_local_run_policy_original_body(original),
      self.profile,
      ref_record,
      request,
      definition,
      self.host.adoption_cid(),
      self.read_selection_cid,
    )
    is Err(_) {
    return Err(CustodyLost)
  }
  let observation = match
    capture_native_run_observation_originals(compiled, definition) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let plan = match
    capture_native_run_plan_original(
      prepared,
      compiled,
      definition,
      before_construction=run_metadata_construction(
        self.host.journal.database,
        Some(operations.reads),
      ),
      try_explanation=operations.reads.try_metadata_construction,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (publication_policy, task_materials) = match
    (infer_materials, captured_task_materials) {
    (None, None) => (None, None)
    (Some(original), None) if original.journal_inputs(
        request, compiled, definition,
      )
      is Some((policy, cid, rows)) => (Some(policy), Some((cid, rows)))
    (None, Some(original)) if original.journal_inputs(
        request, compiled, definition,
      )
      is Some((policy, cid, rows)) => (Some(policy), Some((cid, rows)))
    _ => return Err(CustodyLost)
  }
  self.host.journal.accept_original_submitted_run(
    self.host.epoch,
    reference,
    preparation.intent_cid,
    request,
    definition,
    self.scope,
    current_authority(),
    request_observed_at=Some(now),
    local_run_policy_original=Some(original),
    preparation_admission=self.preparation_claim.map(claim => (claim, compiled)),
    publication_policy_originals=publication_policy,
    task_materials~,
    run_observation_originals=Some(observation),
    run_plan_original=Some(plan),
    current_fence=Some(current_authority),
    project_source_current=Some(cid => {
      self.host.project_origin_is_current(cid, operations.reads)
    }),
    source_delegation~,
    operations~,
  )
}

///|
/// Bind the CLI's first candidate through the actual adopted profile. The
/// checked preparation, current fences and original accept CAS remain with
/// accept_submitted_run; neither metadata nor this call authorizes dispatch.
pub fn NativeLocalRunPolicyBinding::accept_issued_submitted_run_policy(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  issued_at : String,
  now : Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let original = match
    self.issued_policy_original(
      reference, request, definition, retention, issued_at,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.accept_submitted_run(
    reference, preparation, request, compiled, definition, original, now,
  )
}

///|
fn NativeLocalRunPolicyBinding::issued_policy_original(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  issued_at : String,
  project_source_selection~ : String? = None,
) -> Result[@host.ClientLocalRunPolicyOriginal, NativeClientRunJournalIssue] {
  let ref_record = reference.original
  match
    @host.bind_client_local_run_policy_original(
      self.profile,
      ref_record,
      request,
      definition,
      retention,
      issued_at,
      self.host.adoption_cid(),
      self.read_selection_cid,
      project_source_selection~,
    ) {
    Ok(value) => Ok(value)
    Err(_) => Err(CustodyLost)
  }
}

///|
/// Read only the original accepted packet. No clock, Policy issuer, compile,
/// Store open, grant, Source or dispatch is reachable from this operation.
pub fn NativeLocalRunPolicyBinding::lookup_submitted_run_policy(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
) -> Result[@host.ClientLocalRunPolicyOriginal, NativeClientRunJournalIssue] {
  self.lookup_submitted_run_policy_with_operations(
    reference,
    request,
    now,
    () => self.current_for(self.host.journal, Some(request), false),
    operations=standalone_journal_access(self.host.database),
  )
}

///|
fn NativeLocalRunPolicyBinding::lookup_submitted_run_policy_with_operations(
  self : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  current : () -> Bool,
  operations~ : NativeClientJournalOperationAccess,
  stdout_restore~ : NativeLocalJournalCapture? = None,
  require_published_result~ : Bool = false,
  retained_result_reference~ : Bool = false,
) -> Result[@host.ClientLocalRunPolicyOriginal, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let submission = if retained_result_reference {
    // The saved Result operation resolved the reference from the Run
    // index in this Read. Looking up a caller's submission epoch here would
    // advance its clock during an unrelated metadata operation.
    guard current() else { return Err(AuthorizationDenied) }
    match self.host.journal.retained_submission(reference, reads~) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  } else {
    match
      self.host.journal.lookup_submitted_intent_with_operations(
        self.host.epoch,
        reference,
        self.scope,
        current(),
        now,
        operations~,
      ) {
      Ok(Submitted(value)) => value
      Ok(UnresolvedSubmissionHistory) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  }
  guard submission.run_admission is Some(admission) &&
    @host.client_request_identity_relation(admission.request, request) ==
    @host.SameRequest else {
    return Err(CustodyLost)
  }
  let observe : () -> Result[
    @host.ClientLocalRunPolicyOriginal,
    NativeClientRunJournalIssue,
  ] = () => {
    if !current() {
      return Err(AuthorizationDenied)
    }
    let record = match self.host.journal.retained(request, reads~) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    guard @publication.publication_contract_identity(record.definition) ==
      admission.run_definition_cid else {
      return Err(CustodyLost)
    }
    let original = match
      self.admit_saved_run_policy(record, reference, stdout_restore, reads) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !current() {
      return Err(AuthorizationDenied)
    }
    // Every captured Result delivery requires the terminal in the same
    // Submission snapshot, regardless of the destination.
    if require_published_result {
      match
        restore_native_saved_run_state(submission, record, operations.reads) {
        Ok((Some(saved), _)) if saved.has_published_manifest() => ()
        Ok(_) => return Err(PublicationObservation(RecoveryRequired))
        Err(issue) => return Err(issue)
      }
    }
    Ok(original)
  }
  if self.host.journal.operation_active &&
    operations.reads.before_metadata_construction is Some(_) {
    // This closed command already owns the current Read and selected originals.
    // Restoring immutable Policy metadata neither mutates SQL nor opens a new
    // authorization frame. Standalone callers keep their original transaction.
    match self.host.journal.check_transaction_context(reads~) {
      Ok(_) => ()
      Err(issue) => {
        self.host.journal.invalidate_operation_record()
        return Err(issue)
      }
    }
    let result = observe()
    if result is Err(_) {
      self.host.journal.invalidate_operation_record()
    }
    result
  } else {
    self.host.journal.transaction_with_reads(observe, reads~)
  }
}

///|
/// Mode correspondence only, under current read authority. A Boolean here is
/// never a read grant; both delivery paths still use the original read Owner.
pub fn NativeLocalRunPolicyBinding::original_run_requires_finite_policy(
  self : NativeLocalRunPolicyBinding,
  request : @host.ClientRequestIdentity,
) -> Result[Bool, NativeClientRunJournalIssue] {
  if !self.current_for(self.host.journal, Some(request), false) {
    return Err(AuthorizationDenied)
  }
  let run = match self.host.journal.retained(request) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  let finite = match run.local_run_policy_originals {
    Some(_) => true
    None => {
      if self.origin is Selected {
        return Err(CustodyLost)
      }
      match self.host.require_original_legacy_policy(request) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      false
    }
  }
  if !self.current_for(self.host.journal, Some(request), false) {
    return Err(AuthorizationDenied)
  }
  Ok(finite)
}

///|
/// Select the finite roles declared by this exact read original. The caller's
/// actual configured Run must agree; no other role/profile is searched for.
pub fn NativeLocalHostConnection::bind_run_policy_profile_for_read(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  profile_file : String,
  read_file : String,
  run_file : String,
) -> Result[NativeLocalRunPolicyBinding, NativeClientRunJournalIssue] {
  let file = match local_run_policy_selected(self, read_file) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let wire = @utf8.decode(file.body) catch { _ => return Err(CustodyLost) }
  let selection = match admit_native_local_read_purpose(wire) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard selection.expiry is AcceptedRunProfile(roles) &&
    roles.run_file == run_file else {
    return Err(ChangedIntent)
  }
  let selected_profile = match local_run_policy_selected(self, profile_file) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if roles.profile_cid != selected_profile.content_cid ||
    selection.principal != principal ||
    selection.connection != connection {
    return Err(ChangedIntent)
  }
  self.bind_run_policy_profile(
    crypto,
    principal,
    connection,
    profile_file,
    read_file,
    roles.run_file,
    roles.retention_file,
    roles.store_file,
  )
}
