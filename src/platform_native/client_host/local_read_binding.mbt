///|
pub(all) enum NativeLocalReadBindingIssue {
  Selection(NativeLocalReadPolicyIssue)
  Adoption(NativeLocalAdoptionIssue)
  Journal(NativeClientRunJournalIssue)
  AuthorizationDenied
  Disabled
  SelectionMismatch
  InvalidObservationTime
  PolicyExpired
  PolicyNotSelected
  MaterialUnavailable
  FileOutputUnavailable
  FileOutput(@filesystem.NativeFilesystemIssue)
  OriginalRead(NativeLocalReadBindingIssue?, NativeLocalAdoptionIssue)
  SubmittedResult(NativeClientSubmittedResultIssue)
}

///|
// Admission for the new installer role retains exactly the proved Run and
// namespace. The request and its sole admitted Result name remain in the
// original binding. Archive mode can reconstruct bytes, never authorize.
priv enum NativeLocalReadAccountPurpose {
  NamedResultRead
  ConfiguredHttpsResultDescription(NativeLocalPolicyAuthority)
  ConfiguredHttpsResultDelivery(NativeLocalPolicyAuthority)
  InstalledOriginalResultRead(String, String)
  ArchivedOriginalResultRead
}

///|
// Constructed only from an original selected file in the real adopted Host.
// Parsing a selection or possessing this binding grants no payload bytes.
struct NativeLocalReadPolicyBinding {
  host : NativeLocalHostConnection
  capture : NativeLocalJournalCapture?
  crypto : @crypto.Library
  file : NativeLocalSelectedFile
  selection : NativeLocalReadSelection
  account_purpose : NativeLocalReadAccountPurpose
  principal : String
  connection : String
  scope : String
  expires_at : String
  selection_cid : String
  mut material_receiver : @result_access.NativeResultMaterialReceiver?
  mut material_original : NativeLocalReadMaterialOriginal?
  table_stdout : (
    NativeLocalReadPolicyBinding,
    @publication.LocalSDKResultReadSelection,
  )?
  mut file_destination : NativeLocalReadFileDestination?
  mut file_original : NativeLocalReadFileOriginal?
  upgrade_packet : Bytes?
  run_policy_original : (
    NativeClientSubmissionReference,
    @host.ClientRequestIdentity,
    @host.ClientLocalRunPolicyOriginal,
  )?
  // One resolved committed Result root in this existing binding. This is only
  // immutable correspondence, never a cached current Allow or read grant.
  mut result_policy_original : (
    @host.ClientRequestIdentity,
    @result_access.NativeResultReadFacts,
    String,
  )?
}

///|
pub fn NativeLocalHostConnection::bind_result_read_policy(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  file_name : String,
  principal : String,
  connection : String,
) -> Result[NativeLocalReadPolicyBinding, NativeLocalReadBindingIssue] {
  let scope = match self.authority_scope_cid(principal, connection, crypto) {
    Ok(value) => value
    Err(issue) => return Err(Adoption(issue))
  }
  guard self.session.settings.files
    .iter()
    .find_first(file => file.name == file_name)
    is Some(file) else {
    return Err(SelectionMismatch)
  }
  let text = @utf8.decode(file.body) catch {
    _ => return Err(Selection(InvalidOriginal))
  }
  let selection = match admit_native_local_read_selection(text) {
    Ok(value) => value
    Err(issue) => return Err(Selection(issue))
  }
  if selection.principal != principal || selection.connection != connection {
    return Err(SelectionMismatch)
  }
  if selection.sink != Stdout {
    return Err(MaterialUnavailable)
  }
  guard selection.expiry is Absolute(expires_at) else {
    return Err(SelectionMismatch)
  }
  Ok({
    host: self,
    capture: None,
    crypto,
    file,
    selection,
    account_purpose: NamedResultRead,
    principal,
    connection,
    scope,
    expires_at,
    selection_cid: file.content_cid,
    material_receiver: None,
    material_original: None,
    table_stdout: None,
    file_destination: None,
    file_original: None,
    upgrade_packet: None,
    run_policy_original: None,
    result_policy_original: None,
  })
}

///|
fn NativeLocalRunPolicyBinding::standard_stdout_original(
  self : NativeLocalRunPolicyBinding,
  reads : NativeClientJournalReadAccess?,
) -> Result[(String, String), NativeClientRunJournalIssue] {
  guard self.sdk_read is Some(_) &&
    run_metadata_construction(self.host.database, reads) is Some(prepare) &&
    @scalar.admit_utf8_length(
      @host.client_local_run_policy_profile_wire(self.profile),
      SAVED_SDK_READ_BYTES,
    )
    is Ok(profile_bytes) &&
    saved_sdk_read_construction_working(SAVED_SDK_READ_BYTES, profile_bytes)
    is Some((working, raw)) &&
    @execution.preparation_representation_cost({
      record_headers: 24L,
      reference_slots: 40L,
      scalar_words: 24L,
      owned_utf16_units: SAVED_SDK_READ_BYTES.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(working, retained, 1L)
    is Some(execution) else {
    return Err(CapacityExceeded)
  }
  match prepare(retained, execution, raw) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The fixed stdout document has the same bounded nesting and fewer
  // fields than the adopted read parser admits. The quote covers both
  // encoding and the retained decoded setting.
  guard @host.client_local_default_stdout_read_original(
      self.profile,
      self.run_file.name,
      sdk_read=self.sdk_read,
    )
    is Ok(wire) &&
    local_adoption_digest(self.crypto, @utf8.encode(wire)) is Ok(cid) else {
    return Err(CustodyLost)
  }
  Ok((wire, cid))
}

///|
/// An explicitly selected finite read mode requires its original accepted Run
/// packet. The current adoption/profile/read selection is still checked by the
/// Host; a caller-provided lifetime or copied packet cannot construct custody.
fn NativeLocalHostConnection::bind_result_read_policy_for_run_with_capture(
  self : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  capture~ : NativeLocalJournalCapture? = None,
  material~ : @result_access.NativeResultMaterialReceiver? = None,
  material_file~ : String? = None,
  file_configuration~ : String? = None,
  requested_result~ : (
    NativeClientOriginalRunSelection,
    NativeClientResultManifestSource?,
    String,
    String,
  )? = None,
  construction~ : ((Int64, Int64) -> Bool)? = None,
  requested_operations~ : NativeClientJournalOperationAccess,
  https_authority~ : NativeLocalPolicyAuthority? = None,
  https_download~ : Int64? = None,
  describe~ : Bool = false,
) -> Result[NativeLocalReadPolicyBinding, NativeLocalReadBindingIssue] {
  if !physical_equal(self, policy.host) {
    return Err(SelectionMismatch)
  }
  if material_file is Some(_) && file_configuration is Some(_) {
    return Err(SelectionMismatch)
  }
  let independent_file = match material_file {
    Some(_) => material_file
    None => file_configuration
  }
  let file = match independent_file {
    None => policy.read_file
    Some(name) => {
      if capture is None ||
        !(policy.origin is Selected) ||
        name == policy.read_file.name {
        return Err(SelectionMismatch)
      }
      guard self.session.settings.files
        .iter()
        .find_first(file => file.name == name)
        is Some(file) &&
        capture is Some(current) &&
        current.selected_configuration_in_original_read(name) is Ok(body) &&
        body == file.body else {
        return Err(SelectionMismatch)
      }
      file
    }
  }
  let (text, read_selection_cid) = if policy.sdk_read is Some(_) &&
    independent_file is None {
    if requested_result is None || capture is None || material is Some(_) {
      return Err(SelectionMismatch)
    }
    match policy.standard_stdout_original(Some(requested_operations.reads)) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  } else {
    let wire = match policy.origin {
      Selected =>
        @utf8.decode(file.body) catch {
          _ => return Err(Selection(InvalidOriginal))
        }
      Upgraded(_, wire) => wire
    }
    let cid = if independent_file is Some(_) {
      file.content_cid
    } else {
      policy.read_selection_cid
    }
    (wire, cid)
  }
  let purpose = match admit_native_local_read_purpose(text) {
    Ok(value) => value
    Err(issue) => return Err(Selection(issue))
  }
  if purpose.names is (RequestedNamedResult | RequestedOriginalResult) &&
    !(policy.origin is Selected) {
    return Err(SelectionMismatch)
  }
  let (selection, account_purpose) = match requested_result {
    None =>
      match purpose.names {
        FiniteResultNames(names) =>
          (purpose.finite_selection(names), NamedResultRead)
        RequestedNamedResult | RequestedOriginalResult =>
          return Err(SelectionMismatch)
      }
    Some((original, store, namespace_id, name)) => {
      guard capture is Some(current) &&
        construction is Some(prepare) &&
        requested_operations.construction is OriginalConstruction(_) &&
        original.reference.wire == reference.wire &&
        @host.client_request_identity_relation(original.request, request) ==
        @host.SameRequest else {
        return Err(SelectionMismatch)
      }
      let operations = requested_operations
      let mut primary : NativeClientRunJournalIssue? = None
      let selected = purpose.narrow_original(
        name,
        () => {
          match store {
            // This binding stays inside Native's saved Result Read. The
            // selected name is proved by that same original Store snapshot.
            None => true
            Some((store, inspect)) =>
              match
                self.lookup_original_result_names_json_with_operations(
                  policy.crypto,
                  policy.principal,
                  policy.connection,
                  original,
                  store,
                  namespace_id,
                  inspect,
                  operations~,
                  capture=Some(current),
                  requested_name=Some(name),
                ) {
                Ok(value) => value == Some(name)
                Err(issue) => {
                  primary = Some(issue)
                  false
                }
              }
          }
        },
        prepare,
      )
      match primary {
        Some(issue) => return Err(Journal(issue))
        None => ()
      }
      match selected {
        Ok(value) => {
          let account_purpose = if https_authority is Some(authority) {
            guard authority.purpose is ReadResultPolicy(authorized_name) &&
              authorized_name == name else {
              return Err(Journal(AuthorizationDenied))
            }
            if https_download is Some(_) {
              ConfiguredHttpsResultDelivery(authority)
            } else {
              ConfiguredHttpsResultDescription(authority)
            }
          } else if purpose.names is RequestedOriginalResult {
            // The same prepare callback pays for the retained variant and
            // its binding slot before either construction.
            guard @execution.preparation_representation_cost({
                record_headers: 1L,
                reference_slots: 3L,
                scalar_words: 1L,
                owned_utf16_units: 0L,
                owned_wire_bytes: 0L,
              })
              is Some(cost) &&
              prepare(cost, cost) else {
              return Err(Adoption(OriginalResourceScopePending))
            }
            InstalledOriginalResultRead(
              namespace_id,
              @publication.publication_contract_identity(original.definition),
            )
          } else {
            NamedResultRead
          }
          (value, account_purpose)
        }
        Err(issue) => return Err(issue)
      }
    }
  }
  let material_original = match (selection.sink, material) {
    (Stdout, None) => None
    (File, None) if file_configuration is Some(_) && capture is Some(_) => None
    (Material, None) if material_file is Some(_) && capture is Some(_) => None
    (Material, Some(receiver)) => {
      if !receiver.covers_read_limits(selection.max_bytes, selection.max_uses) {
        return Err(MaterialUnavailable)
      }
      let identity = receiver.identity()
      Some({
        receiver_cid: identity.receiver_cid,
        result_schema_cid: identity.result_schema_cid,
        ordering_evidence_cid: identity.ordering_evidence_cid,
      })
    }
    _ => return Err(MaterialUnavailable)
  }
  guard selection.expiry is AcceptedRunProfile(roles) &&
    roles.profile_cid ==
    @host.client_local_run_policy_profile_cid(policy.profile) &&
    roles.run_file == policy.run_file.name &&
    roles.retention_file == policy.retention_file.name &&
    roles.store_file == policy.store_file.name &&
    selection.principal == policy.principal &&
    selection.connection == policy.connection else {
    return Err(SelectionMismatch)
  }
  let original = match capture {
    None =>
      match policy.lookup_submitted_run_policy(reference, request, now) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
    Some(original) => {
      if !(policy.origin is Selected) ||
        (
          https_authority is None &&
          !policy.current_in_original_read(original, Some(request), false)
        ) {
        return Err(SelectionMismatch)
      }
      match
        original.lookup_run_policy_in_original_read_for_sink(
          policy,
          reference,
          request,
          now,
          Some(selection.sink),
          https_authority~,
          retained_result_reference=describe || https_authority is Some(_),
          describe~,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Adoption(issue))
      }
    }
  }
  let expires_at = @host.client_local_run_policy_original_read_expires_at(
    original,
  )
  if !read_policy_timestamp(expires_at) {
    return Err(Selection(InvalidOriginal))
  }
  let binding : NativeLocalReadPolicyBinding = {
    host: self,
    capture,
    crypto: policy.crypto,
    file,
    selection: match (account_purpose, https_download) {
      (ConfiguredHttpsResultDescription(_), _) =>
        { ..selection, purpose: "inspect", }
      (ConfiguredHttpsResultDelivery(_), Some(max_bytes)) =>
        {
          ..selection,
          purpose: "download",
          formats: ["csv", "json", "jsonl"],
          max_bytes: max_bytes.min(2147483646L),
          max_uses: 1,
        }
      _ => selection
    },
    account_purpose,
    principal: policy.principal,
    connection: policy.connection,
    scope: policy.scope,
    expires_at,
    selection_cid: read_selection_cid,
    material_receiver: material,
    material_original,
    table_stdout: None,
    file_destination: None,
    file_original: None,
    upgrade_packet: match policy.origin {
      Selected => None
      Upgraded(packet, _) => Some(packet)
    },
    run_policy_original: Some((reference, request, original)),
    result_policy_original: None,
  }
  binding.require_current().map(_ => binding)
}

///|
fn NativeLocalReadPolicyBinding::require_current(
  self : NativeLocalReadPolicyBinding,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  match self.capture {
    None => self.require_current_with_reads()
    Some(capture) =>
      read_binding_with_material_in_original_read(capture, (
        host,
        material,
        operations,
      ) => {
        if !physical_equal(host, self.host) {
          return Err(SelectionMismatch)
        }
        read_binding_in_journal_snapshot(host.journal, operations.reads, () => {
          self.require_current_in_snapshot(material, operations.reads)
        })
      })
  }
}

///|
fn NativeLocalReadPolicyBinding::require_current_with_reads(
  self : NativeLocalReadPolicyBinding,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  let observed_scope = match self.capture {
    None =>
      self.host.authority_scope_cid(
        self.principal,
        self.connection,
        self.crypto,
      )
    Some(capture) =>
      capture.authority_scope_cid_in_original_read(
        self.principal,
        self.connection,
      )
  }
  let scope = match observed_scope {
    Ok(value) => value
    Err(issue) => return Err(Adoption(issue))
  }
  if scope != self.scope {
    return Err(AuthorizationDenied)
  }
  let selected = match self.capture {
    None => self.host.selected_configuration(self.file.name)
    Some(capture) =>
      capture.selected_configuration_in_original_read(self.file.name)
  }
  self.require_current_with_facts(scope, selected, reads~)
}

///|
fn NativeLocalReadPolicyBinding::require_current_with_facts(
  self : NativeLocalReadPolicyBinding,
  scope : String,
  selected : Result[Bytes, NativeLocalAdoptionIssue],
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if scope != self.scope {
    return Err(AuthorizationDenied)
  }
  let current = match selected {
    Ok(value) => value
    Err(issue) => return Err(Adoption(issue))
  }
  if current != self.file.body {
    return Err(SelectionMismatch)
  }
  if self.upgrade_packet is Some(packet) {
    // The captured constructor accepts selected finite originals only. The
    // separate legacy/upgraded installation route retains its own custody.
    if self.capture is Some(_) {
      return Err(SelectionMismatch)
    }
    guard self.host.database.read(
        "client_local_installation_originals", local_policy_upgrade_key,
      )
      is Ok(row) &&
      row.revision == 0L &&
      row.body == packet else {
      return Err(Journal(CustodyLost))
    }
    if self.host.with_installation_custody(() => Ok(())) is Err(_) {
      return Err(Journal(CustodyLost))
    }
  }
  if self.run_policy_original is Some((reference, request, policy)) {
    let body = @host.client_local_run_policy_original_body(policy)
    guard self.host.journal.retained(request, reads~) is Ok(Some(run)) &&
      run.local_run_policy_originals is Some(wire) &&
      @utf8.encode(wire) == body &&
      self.host.journal.retained_submission(reference, reads~)
      is Ok(Some(submission)) &&
      submission.run_admission is Some(admission) &&
      @host.client_request_identity_relation(admission.request, request) ==
      @host.SameRequest &&
      admission.run_definition_cid ==
      @publication.publication_contract_identity(run.definition) else {
      return Err(Journal(CustodyLost))
    }
  }
  Ok(())
}

///|
fn NativeLocalReadPolicyBinding::require_request(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  match self.require_receiver(facts) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.require_request_selection(original, facts.request, facts.observed_at)
}

///|
fn NativeLocalReadPolicyBinding::require_receiver(
  self : NativeLocalReadPolicyBinding,
  facts : @result_access.NativeResultReadFacts,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if self.selection.sink == File {
    guard self.file_destination is Some(destination) &&
      self.file_original is Some(original) else {
      return Err(FileOutputUnavailable)
    }
    match destination.original_data() {
      Ok(actual) if actual == original => ()
      Ok(_) => return Err(FileOutputUnavailable)
      Err(issue) => return Err(FileOutput(issue))
    }
  }
  if self.selection.sink is (Material | SDKRows) {
    guard self.material_receiver is Some(receiver) &&
      self.material_original is Some(original) &&
      receiver.matches_facts(facts) &&
      receiver.identity().receiver_cid == original.receiver_cid &&
      receiver.identity().result_schema_cid == original.result_schema_cid &&
      receiver.identity().ordering_evidence_cid ==
      original.ordering_evidence_cid else {
      return Err(MaterialUnavailable)
    }
  }
  Ok(())
}

///|
// Shared current/Account/selection admission before material workspace and
// again with its actual receiver before any payload read or delivery.
fn NativeLocalReadPolicyBinding::require_request_selection(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if self.capture is Some(capture) {
    return read_binding_with_material_in_original_read(capture, (
      host,
      material,
      operations,
    ) => {
      if !physical_equal(host, self.host) {
        return Err(SelectionMismatch)
      }
      read_binding_in_journal_snapshot(host.journal, operations.reads, () => {
        self.require_request_in_snapshot(
          original,
          request,
          observed_at,
          material,
          operations.reads,
        )
      })
    })
  }
  if !(self.account_purpose is NamedResultRead) {
    return Err(AuthorizationDenied)
  }
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.require_request_constraints(original, request, observed_at) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    native_local_policy_authority_for(
      self.host,
      self.crypto,
      self.principal,
      self.connection,
      original,
      ReadResultPolicy(request.result_name),
      capture=self.capture,
    ) {
    Ok(_) => Ok(())
    Err(issue) => Err(Journal(issue))
  }
}

///|
// Exact selection and time constraints are pure in a selected captured frame.
// The legacy expiry route still invokes its original policy custody check.
fn NativeLocalReadPolicyBinding::require_request_constraints(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  request : @result_access.NativeResultAccessRequest,
  observed_at : String,
  describe~ : Bool = false,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  if self.run_policy_original is Some((_, bound, _)) &&
    @host.client_request_identity_relation(bound, original) != @host.SameRequest {
    return Err(SelectionMismatch)
  }
  match self.account_purpose {
    NamedResultRead
    | ConfiguredHttpsResultDescription(_)
    | ConfiguredHttpsResultDelivery(_) => ()
    InstalledOriginalResultRead(namespace_id, run_cid) =>
      if request.namespace_id != namespace_id ||
        request.run_definition_cid != run_cid {
        return Err(Journal(ForeignRun))
      }
    ArchivedOriginalResultRead => return Err(AuthorizationDenied)
  }
  if self.selection.expiry is Absolute(_) {
    match self.host.require_original_legacy_policy(original) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
  }
  if !self.selection.enabled {
    return Err(Disabled)
  }
  if request.principal_id != self.principal ||
    request.authority_scope_cid != self.scope ||
    @host.client_request_authority_scope_cid(original) != self.scope {
    return Err(AuthorizationDenied)
  }
  if !self.selection.result_names.contains(request.result_name) ||
    !self.selection.formats.contains(request.format) ||
    request.purpose != self.selection.purpose ||
    request.attempt_id.is_empty() {
    return Err(SelectionMismatch)
  }
  let observed = match @values.timestamp_epoch_milliseconds(observed_at) {
    Some(value) => value
    None => return Err(InvalidObservationTime)
  }
  guard @values.timestamp_epoch_milliseconds(self.expires_at) is Some(expiry) else {
    return Err(Selection(InvalidOriginal))
  }
  // Descriptions have their own committed metadata retention. This only
  // applies to a metadata operation; a payload grant keeps its deadline.
  if !describe &&
    !(self.account_purpose is ConfiguredHttpsResultDelivery(_)) &&
    observed >= expiry {
    return Err(PolicyExpired)
  }
  Ok(())
}

///|
/// Current Account read tuples, explicit stdout selection and expiry are
/// independent of submit and Source Policy classification. The committed
/// Artifact's actual Policy must also be explicitly selected and retained.
/// This pure resolution creates no grant, payload or control revision.
pub fn NativeLocalReadPolicyBinding::resolve_policy_original(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
) -> Result[
  @publication.CapturedEffectDependencyBody,
  NativeLocalReadBindingIssue,
] {
  self.resolve_policy_with_committed_result(original, store, facts, None)
}

///|
// A closed delivery caller already selected this typed observation from the
// same Store. It is reused only for this synchronous policy correspondence;
// Store custody, current permissions and every original reference still join.
fn NativeLocalReadPolicyBinding::resolve_policy_with_committed_result(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  facts : @result_access.NativeResultReadFacts,
  committed_result : @publication_store.NativeCommittedResult?,
) -> Result[
  @publication.CapturedEffectDependencyBody,
  NativeLocalReadBindingIssue,
] {
  self.result_policy_original = None
  if self.capture is Some(capture) {
    return self.resolve_policy_from_snapshot(
      capture,
      original,
      store,
      facts,
      committed_result~,
    )
  }
  match self.require_request(original, facts) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let body = match
    self.host.resolve_result_policy_original_with_operations(
      self.crypto,
      self.principal,
      self.connection,
      original,
      store,
      facts,
      committed_result~,
      operations=standalone_journal_access(self.host.database),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match self.retain_result_policy_original(original, facts, body) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match self.require_request(original, facts) {
    Ok(_) => Ok(body)
    Err(issue) => Err(issue)
  }
}

///|
// Called only after the existing trusted Store/first-packet resolver has
// matched the committed Result and selected its actual effective Policy root.
fn NativeLocalReadPolicyBinding::retain_result_policy_original(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
  body : @publication.CapturedEffectDependencyBody,
) -> Result[Unit, NativeLocalReadBindingIssue] {
  let cid = @publication.captured_effect_dependency_body_cid(body)
  match self.selection.policy {
    ExplicitPolicyCids(cids) =>
      if !cids.contains(cid) {
        return Err(PolicyNotSelected)
      }
    AcceptedRunPolicy => {
      guard self.run_policy_original is Some((_, bound, _)) &&
        @host.client_request_identity_relation(bound, original) ==
        @host.SameRequest else {
        return Err(SelectionMismatch)
      }
      self.result_policy_original = Some((original, facts, cid))
    }
  }
  Ok(())
}

///|
// Projection of an already-resolved root, with no callback or Store read.
// Literal selections preserve their original array and ceiling preimage.
fn NativeLocalReadPolicyBinding::selected_policy_cids(
  self : NativeLocalReadPolicyBinding,
  original : @host.ClientRequestIdentity,
  facts : @result_access.NativeResultReadFacts,
  actual_policy_cid : String,
) -> Result[Array[String], NativeLocalReadBindingIssue] {
  match self.selection.policy {
    ExplicitPolicyCids(cids) =>
      if cids.contains(actual_policy_cid) {
        Ok(cids)
      } else {
        Err(PolicyNotSelected)
      }
    AcceptedRunPolicy => {
      guard self.run_policy_original is Some((_, run_request, _)) &&
        @host.client_request_identity_relation(run_request, original) ==
        @host.SameRequest &&
        self.result_policy_original is Some((bound, resolved, cid)) &&
        @host.client_request_identity_relation(bound, original) ==
        @host.SameRequest &&
        cid == actual_policy_cid &&
        local_read_file_same_request(resolved.request, facts.request) &&
        resolved.public_index_entry_cid == facts.public_index_entry_cid &&
        resolved.result_manifest_cid == facts.result_manifest_cid &&
        resolved.result_artifact_cid == facts.result_artifact_cid &&
        resolved.result_definition_cid == facts.result_definition_cid &&
        resolved.material_generation_cid == facts.material_generation_cid else {
        return Err(PolicyNotSelected)
      }
      Ok([cid])
    }
  }
}
