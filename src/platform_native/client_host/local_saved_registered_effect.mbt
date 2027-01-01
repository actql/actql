///|
priv struct NativeRegisteredEffectRecoveryMember {
  member_index : Int32
  member_cid : String
  invocation_cid : String
  effect_id : String
  kind : String
  binding_cid : String
  capability_cid : String
  target : String
  mapping : String
  mapping_cid : String
}

///|
priv struct NativeRegisteredEffectRecoveryRow {
  source_index : Int32
  dispatch_key_cid : String
  guard_version_cid : String?
}

///|
priv struct NativeRegisteredEffectSavedCreateMaterial {
  registration : String
  profile : NativeRegisteredEffectProfileSelection
  codec : @installed_effect.InstalledHttpEffectCreate
  site : NativeRegisteredCreateSite
  recovery : @decode.Cursor
  runtime_bundle_cid : String
}

///|
/// Lend the admitted member and its rows in original dispatch order.
/// The caller reserves the recovery extent before projecting row values.
priv struct NativeRegisteredEffectRecoveryRead {
  selected_effect : NativeRegisteredEffectRecoveryMember
  recovery : @host.EffectConnectorRecovery
  rows : FixedArray[NativeRegisteredEffectRecoveryRow]
  after_value : (Int32) -> @canonical.CanonicalValue?
  wire_limits : @checkpoint.WireLimits
  checked_preview : () -> @publication.EffectPreviewIdentity?
  bind_profile : (NativeLocalAdoptedHttpsEffectDocuments) -> Result[
    NativeRegisteredEffectProfileSelection,
    NativeLocalAdoptionIssue,
  ]
  current : () -> Bool
  reserve : (@local.ClientInstalledEffectOperationExtent, Int32) -> Bool
}

///|
priv struct NativeRegisteredEffectRowCheck[Cause] {
  extent : @local.ClientInstalledEffectOperationExtent
  checks_target : Bool
  prepare : (Int32, NativeRegisteredEffectHttpRow) -> Result[
    NativeRegisteredEffectRead[Bool, Cause],
    NativeLocalInitialHostAttestationIssue,
  ]
}

///|
priv struct NativeRegisteredEffectApplication[Cause] {
  extent : @local.ClientInstalledEffectOperationExtent
  confirmation_extent : @local.ClientInstalledEffectOperationExtent?
  member_checks : FixedArray[NativeRegisteredEffectRead[Bool, Cause]]
  row_checks : FixedArray[NativeRegisteredEffectRowCheck[Cause]]
  request : (Int32) -> Result[
    NativeRegisteredEffectHttpRow,
    NativeLocalInitialHostAttestationIssue,
  ]
  exchange : (Int32, String, String) -> @credential_resource.NativeLocalCredentialExchange[
    Cause,
  ]
  unsent : Cause
  project : async (Int32, NativeRegisteredEffectSavedResponse) -> Result[
    NativeRegisteredEffectObservation[NativeRegisteredEffectProjection[Cause]],
    NativeLocalInitialHostAttestationIssue,
  ] noraise
  return_transport : async () -> Bool noraise
}

///|
fn[Cause] NativeRegisteredEffectApplication::application_capacity(
  self : NativeRegisteredEffectApplication[Cause],
) -> @execution.ExecutionCapacity? {
  let write = @local.installed_effect_operation_extent_capacity(self.extent)
  let application = match self.confirmation_extent {
    None => Some(write)
    Some(read) =>
      saved_effect_file_next_phase_capacity(
        write,
        @local.installed_effect_operation_extent_capacity(read),
      )
  }
  let mut capacity = application
  for index = self.row_checks.length() - 1; index >= 0; index = index - 1 {
    guard capacity is Some(next) else { return None }
    capacity = saved_effect_file_next_phase_capacity(
      @local.installed_effect_operation_extent_capacity(
        self.row_checks[index].extent,
      ),
      next,
    )
  }
  for index = self.member_checks.length() - 1; index >= 0; index = index - 1 {
    guard capacity is Some(next) else { return None }
    capacity = saved_effect_file_next_phase_capacity(
      @local.installed_effect_operation_extent_capacity(
        self.member_checks[index].extent,
      ),
      next,
    )
  }
  capacity
}

///|
/// An offset addresses the serial work list only. Dispatch keys, permissions,
/// recovery and ledger entries always use the original member and row ordinal.
priv struct NativeRegisteredMemberApplication[Cause] {
  offset : Int32
  count : Int32
  physical : NativeRegisteredMemberPhysical[Cause]
}

///|
priv enum NativeRegisteredMemberPhysical[Cause] {
  RegisteredHttp(NativeRegisteredEffectApplication[Cause])
  RegisteredStore(
    NativeLocalProjectFileStoreInstallation,
    @execution.ExecutionCapacity,
  )
}

///|
fn[Cause] NativeRegisteredMemberPhysical::application_capacity(
  self : NativeRegisteredMemberPhysical[Cause],
) -> @execution.ExecutionCapacity? {
  match self {
    RegisteredHttp(physical) => physical.application_capacity()
    RegisteredStore(_, capacity) => Some(capacity)
  }
}

///|
/// Ledger coordinates have the same source and order for every connector.
priv enum NativeRegisteredEffectRow {
  RegisteredHttpRow(NativeRegisteredEffectHttpRow)
  RegisteredStoreRow(
    @host.ClientRegisteredEffectLedgerRow,
    NativeLocalProjectFileStoreRequest,
  )
}

///|
fn NativeRegisteredEffectRow::ledger_item(
  self : Self,
) -> @host.ClientRegisteredEffectLedgerRow {
  match self {
    RegisteredHttpRow(row) => row.ledger_item()
    RegisteredStoreRow(item, _) => item
  }
}

///|
fn NativeRegisteredEffectRow::response_bytes(self : Self) -> Int32 {
  match self {
    RegisteredHttpRow(row) => row.response_bytes
    RegisteredStoreRow(_, _) =>
      native_client_effect_storage_profile.receipt.max_wire_bytes
  }
}

///|
fn NativeRegisteredEffectRow::matches_saved_response(
  self : Self,
  response : @host.ClientEffectJournalResponse,
) -> Bool {
  match (self, response.protocol) {
    (RegisteredHttpRow(row), @host.HttpOriginal(_, _)) =>
      response.body.length() <= row.response_bytes
    (RegisteredStoreRow(_, request), @host.StoreOriginal(receipt)) =>
      response.body.is_empty() &&
      response.metadata.length() <= self.response_bytes() &&
      receipt.operation.canonical_request_cid == request.canonical_request_cid
    _ => false
  }
}

///|
priv struct NativeRegisteredEffectSet[Cause] {
  members : Array[NativeRegisteredMemberApplication[Cause]]
  rows : Array[NativeRegisteredEffectRow]
}

///|
fn[Cause] NativeRegisteredEffectSet::application_capacity(
  self : NativeRegisteredEffectSet[Cause],
) -> @execution.ExecutionCapacity? {
  // The target preflight can enter a later member before an earlier
  // member writes. All member backings overlap the largest serial workspace.
  let mut retained = 0L
  let mut scratch = 0L
  for selected in self.members {
    guard selected.physical.application_capacity() is Some(capacity) else {
      return None
    }
    let bytes = @execution.execution_capacity_retained_bytes(capacity)
    guard @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(total) else {
      return None
    }
    retained = total
    scratch = Int64::max(
      scratch,
      @execution.execution_capacity_execution_bytes(capacity) - bytes,
    )
  }
  guard @execution.checked_preparation_add_product(retained, scratch, 1L)
    is Some(peak) &&
    @execution.execution_capacity(retained, peak) is Some(total) else {
    return None
  }
  saved_effect_file_application_capacity(self.rows.length(), total, 0L)
}

///|
fn registered_effect_set_row_count(
  preview : @publication.EffectPreviewIdentity,
  recoveries : Array[@host.EffectConnectorRecovery],
  row_keys : Array[Array[@effect.EffectDispatchKey]],
) -> Result[Int32, NativeClientRunJournalIssue] {
  let size = @publication.effect_preview_member_count(preview)
  guard size > 0 && size == recoveries.length() && size == row_keys.length() else {
    return Err(ChangedIntent)
  }
  let mut total = 0
  for index, keys in row_keys {
    guard @publication.effect_preview_row_count(preview, index) ==
      Some(keys.length()) else {
      return Err(ChangedIntent)
    }
    // Each row needs at least one original entry. On recovery, the actual
    // retained history determines the remaining suffix before any new send.
    if !@host.client_effect_history_work_fits(
        keys.length().to_int64() + total.to_int64(),
      ) {
      return Err(CapacityExceeded)
    }
    total += keys.length()
  }
  Ok(total)
}

///|
fn[Cause] NativeLocalEffectResumeOriginal::borrow_saved_registered_effect(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  journal : NativeLocalJournalCapture,
  transport : NativeRegisteredCreateTransport[Cause]?,
  file_store : NativeLocalHttpSourceCleanup?,
) -> Result[NativeRegisteredEffectSet[Cause], NativeLocalSavedEffectAnswerIssue] {
  if journal.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        // The borrowed evidence record and its current-owner closure.
        record_headers: 2L,
        reference_slots: 8L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
      retain_output=true,
    )
    is Err(issue) {
    return Err(saved_effect_application_funding_issue(issue))
  }
  journal.prepare_registered_effect_application(
    original.application_evidence(),
    () => !self.retired,
    transport,
    file_store=file_store.map(cleanup => (self.principal, cleanup)),
  )
}

///|
// Count the application records, the checked member partition, its positions
// and one sorted set of ready coordinates before either delivery path starts.
// Saved responses have their own Read inventory below.
fn registered_effect_application_controls(
  members : Int64,
  rows : Int64,
) -> @execution.PreparationRepresentationUnits? {
  @execution.preparation_layout_units(
    [
      Records(1L, headers=5L, references=6L, words=0L),
      Records(members, headers=1L, references=2L, words=2L),
      // Connector request and its checked discriminated row.
      Records(rows, headers=2L, references=14L, words=1L),
      // Cursor, frontier, and the empty response list.
      Records(1L, headers=2L, references=3L, words=6L),
      // Original member, position and ready (index, ordinal) pair.
      Records(members, headers=3L, references=3L, words=8L),
      // Admission uses member views, positions and the response list.
      // At preflight the ID projection replaces the views and the ready
      // coordinates occupy the fourth array.
      ReferenceArrays(1L, arrays=4L, items=0L),
      ReferenceArrays(members, arrays=0L, items=3L),
      ScalarArrays(members, arrays=1L, items=0L),
      ScalarArrays(rows, arrays=0L, items=1L),
    ],
    [OwnedWire(@resources.managed_reference_array_placement(rows), copies=1L)],
  )
}

///|
/// The request projection borrows the checked computation and Preview.
/// The calling Work owns live dispatch authority and all mutations.
fn[Cause] NativeLocalJournalCapture::prepare_registered_effect_application(
  journal : Self,
  evidence : NativeEffectApplicationEvidence,
  current : () -> Bool,
  transport : NativeRegisteredCreateTransport[Cause]?,
  file_store~ : (String, NativeLocalHttpSourceCleanup)? = None,
) -> Result[NativeRegisteredEffectSet[Cause], NativeLocalSavedEffectAnswerIssue] {
  let total = match
    registered_effect_set_row_count(
      evidence.preview,
      evidence.connector_recovery,
      evidence.row_keys,
    ) {
    Ok(count) => count
    Err(issue) =>
      return Err(SavedEffectAnswerResume(HostAttestationJournal(issue)))
  }
  let size = evidence.connector_recovery.length()
  guard registered_effect_application_controls(
      size.to_int64(),
      total.to_int64(),
    )
    is Some(controls) else {
    return Err(SavedEffectAnswerAdoption(ConfigurationLimit))
  }
  if journal.prepare_model_entry_construction(
      None,
      additional_controls=Some(controls),
      retain_output=true,
    )
    is Err(issue) {
    return Err(saved_effect_application_funding_issue(issue))
  }
  let store_catalogs = if file_store is Some(_) {
    match (registered_store_operation.catalogs)(journal) {
      Ok(value) => value
      Err(issue) => return Err(saved_effect_application_funding_issue(issue))
    }
  } else {
    None
  }
  let members = Array(capacity=size)
  let documents = NativeRegisteredEffectDocumentLoan::open()
  let rows = Array(capacity=total)
  for member_index in 0..<size {
    let saved = evidence.connector_recovery[member_index]
    if select_registered_store_operation(saved) is Some(operation) {
      guard file_store is Some((principal, cleanup)) &&
        store_catalogs is Some(catalogs) else {
        return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
      }
      let (installation, capacity, selected_rows) = match
        (operation.reopen)(
          journal, catalogs, evidence, member_index, saved, principal, cleanup, current,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      members.push({
        offset: rows.length(),
        count: selected_rows.length(),
        physical: RegisteredStore(installation, capacity),
      })
      rows.append(selected_rows)
      continue
    }
    let (physical, count) = match
      journal.prepare_registered_effect_member(
        documents, evidence, member_index, current, transport,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @local.installed_effect_operation_extent_physical(physical.extent) else {
      return Err(SavedEffectAnswerAdoption(ConfigurationLimit))
    }
    members.push(NativeRegisteredMemberApplication::{
      offset: rows.length(),
      count,
      physical: RegisteredHttp(physical),
    })
    for ordinal in 0..<count {
      let row = match (physical.request)(ordinal) {
        Ok(value) => value
        Err(issue) => return Err(SavedEffectAnswerResume(issue))
      }
      guard retained_effect_ordered_row_key(
          evidence.preview,
          evidence.row_keys,
          member_index,
          ordinal,
        )
        is Some(key) &&
        @effect.effect_dispatch_key_cid(key) == row.dispatch_key_cid &&
        @publication.effect_preview_member_identity(
          evidence.preview,
          member_index,
        ) ==
        Some(row.original_membership_cid) else {
        return Err(
          SavedEffectAnswerResume(HostAttestationJournal(ChangedIntent)),
        )
      }
      rows.push(RegisteredHttpRow(row))
    }
  }
  Ok({ members, rows, })
}

///|
fn[Cause] NativeLocalJournalCapture::prepare_registered_effect_member(
  journal : Self,
  documents : NativeRegisteredEffectDocumentLoan,
  evidence : NativeEffectApplicationEvidence,
  member_index : Int32,
  current : () -> Bool,
  transport : NativeRegisteredCreateTransport[Cause]?,
) -> Result[
  (NativeRegisteredEffectApplication[Cause], Int32),
  NativeLocalSavedEffectAnswerIssue,
] {
  let { preview, preview_original: value, preview_wire, wire_limits, .. } = evidence
  guard evidence.connector_recovery.get(member_index) is Some(recovery) &&
    evidence.row_keys.get(member_index) is Some(keys) &&
    @publication.effect_preview_row_count(preview, member_index) is Some(count) &&
    @publication.effect_preview_member_identity(preview, member_index)
    is Some(member_cid) &&
    @publication.effect_preview_member_effect_id(preview, member_index)
    is Some(effect_id) &&
    @publication.effect_preview_member_kind(preview, member_index) is Some(kind) &&
    @publication.effect_preview_member_source_binding_cid(preview, member_index)
    is Some(binding_cid) &&
    @publication.effect_preview_member_capability_evidence_cid(
      preview, member_index,
    )
    is Some(capability_cid) &&
    @publication.effect_preview_member_resolved_contract(preview, member_index)
    is Some(contract) &&
    @canonical.object_field(value, "invocation_cid")
    is Some(@canonical.String(invocation_cid)) &&
    @canonical.object_field(value, "effects") is Some(@canonical.Array(effects)) &&
    @canonical.array_at(effects, member_index) is Some(member_value) &&
    @canonical.object_field(member_value, "target")
    is Some(@canonical.String(target)) else {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let (mapping, mapping_cid) = match contract {
    Mapping(reference, cid) if kind != "command" => (reference, cid)
    Command(reference, cid) if kind == "command" => (reference, cid)
    _ => return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let raw = @resources.managed_reference_array_placement(count.to_int64())
  if journal.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        record_headers: count.to_int64() + 8L,
        reference_slots: count.to_int64() * 4L + 32L,
        scalar_words: 1L + count.to_int64(),
        owned_utf16_units: 0L,
        owned_wire_bytes: raw,
      }),
      retain_output=true,
    )
    is Err(issue) {
    return Err(SavedEffectAnswerAdoption(issue))
  }
  let rows : Array[NativeRegisteredEffectRecoveryRow] = Array(capacity=count)
  for ordinal in 0..<count {
    guard @publication.effect_preview_ordered_row_identity(
        preview, member_index, ordinal,
      )
      is Some(row) &&
      @publication.effect_preview_row_index(preview, member_index, row)
      is Some(source_index) &&
      keys.get(source_index) is Some(key) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    let dispatch_key_cid = @effect.effect_dispatch_key_cid(key)
    guard @publication.effect_preview_row_key(
        preview, member_index, source_index,
      ) ==
      Some(dispatch_key_cid) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    let guard_version_cid = @publication.effect_preview_row_guard_version_cid(
      preview, member_index, source_index,
    )
    if kind == "upsert" &&
      guard_version_cid is None &&
      !@publication.effect_preview_row_states_absent_to_present(
        preview, member_index, source_index,
      ) {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    rows.push({ source_index, dispatch_key_cid, guard_version_cid, })
  }
  let guarded = kind == "upsert" ||
    rows.iter().any(row => row.guard_version_cid is Some(_))
  let mut reserved = false
  let reserve = (extent, max_preview_bytes) => {
    reserved = journal.with_original_journal_queries((_, queries) => {
        let capacity = @local.installed_effect_operation_extent_capacity(extent)
        let limit = wire_limits.max_wire_bytes
        guard queries.operation_access().reads.http_effect_original_funding()
          is Some(fund) &&
          @scalar.utf8_length_within(
            preview_wire,
            Int32::min(limit, max_preview_bytes),
          )
          is Some(preview) &&
          @scalar.utf8_length_within(recovery.wire, limit) is Some(saved) &&
          @execution.checked_preparation_add_product(
            @execution.execution_capacity_execution_bytes(capacity),
            preview.to_int64() + saved.to_int64(),
            3L,
          )
          is Some(execution) else {
          return Ok(false)
        }
        Ok(
          fund(
            @execution.execution_capacity_retained_bytes(capacity),
            execution,
          ),
        )
      })
      is Ok(true)
    reserved
  }
  let selected_effect : NativeRegisteredEffectRecoveryMember = {
    member_index,
    member_cid,
    invocation_cid,
    effect_id,
    kind,
    binding_cid,
    capability_cid,
    target,
    mapping,
    mapping_cid,
  }
  let rows = FixedArray::from_array(rows)
  let after_value = ordinal => {
    guard reserved &&
      current() &&
      native_effect_ordered_row_original(preview, value, member_index, ordinal)
      is Some(change) else {
      return None
    }
    native_effect_row_after_value(change)
  }
  let input : NativeRegisteredEffectRecoveryRead = {
    selected_effect,
    recovery,
    rows,
    wire_limits,
    after_value,
    checked_preview: () => {
      if reserved && current() {
        Some(preview)
      } else {
        None
      }
    },
    bind_profile: profile => {
      guard reserved && current() else { return Err(CustodyLost) }
      Ok({
        documents: profile,
        saved_member: selected_effect,
        saved_mutation_row: None,
        member_read_matches: None,
      })
    },
    current,
    reserve,
  }
  let material = match
    journal.select_registered_saved_row_in_original_read(
      documents, selected_effect, evidence, recovery,
    ) {
    Ok(material) => material
    Err(issue) =>
      return Err(SavedEffectAnswerResume(HostAttestationOriginal(issue)))
  }
  let application = match material {
    Some(saved) =>
      match transport {
        Some(physical) => input.prepare_saved_create(saved, physical)
        None => Err(HostAttestationUnavailable)
      }
    None => {
      let mutation = match
        journal.select_registered_http_effect_in_original_read(
          documents,
          evidence.materials.prepared,
          kind,
          target,
          mapping,
          mapping_cid,
        ) {
        Ok(Some(MutationWriteOriginal(value))) => Some(value)
        Ok(None | Some(RowWriteOriginal(_))) => None
        Err(issue) =>
          return Err(SavedEffectAnswerResume(HostAttestationOriginal(issue)))
      }
      match (mutation, transport) {
        (Some(original), _) if recovery.kind != original.codec.recovery.kind =>
          Err(HostAttestationOriginal(CustodyLost))
        (Some(original), Some(physical)) =>
          original.prepare_saved_mutation(journal, input, physical)
        _ => Err(HostAttestationUnavailable)
      }
    }
  }
  application
  .bind(physical => {
    let mut targets = 0
    for check in physical.row_checks {
      if check.checks_target {
        targets += 1
      }
    }
    if targets > 1 || (guarded && targets == 0) {
      Err(HostAttestationUnavailable)
    } else {
      Ok((physical, count))
    }
  })
  .map_err(issue => SavedEffectAnswerResume(issue))
}

///|
priv struct NativeRegisteredEffectTransfer {
  ledger : @resources.Ledger
  reservation : @resources.Reservation
  transfer : Int64
}

///|
fn NativeLocalSavedEffectFileWork::reserve_registered_effect_transfer(
  self : Self,
  ledger : @resources.Ledger,
  extent : @local.ClientInstalledEffectOperationExtent,
) -> Result[NativeRegisteredEffectTransfer, @resources.LedgerIssue] {
  let transfer = @local.installed_effect_operation_extent_transfer(extent)
  @resources.reserve_attempt(ledger, transfer, 0L, 0L).map(reservation => {
    self.reservation = Some(reservation)
    { ledger, reservation, transfer, }
  })
}

///|
fn[Cause] NativeRegisteredEffectTransfer::observe(
  self : Self,
  send : @credential_resource.NativeLocalCredentialExchange[Cause],
  accounting_failure : Cause,
) -> @credential_resource.NativeLocalCredentialExchange[Cause] {
  async fn(request, current) noraise {
    let observed = send(request, current)
    let charged = match observed {
      Ok(response) =>
        @resources.charge_transfer(
          self.ledger,
          self.reservation,
          request.body.length().to_int64() + response.body.length().to_int64(),
        )
      // Without a reply, the physical attempt may have used its whole window.
      Err(@effect.PossiblySent(_)) =>
        @resources.mark_transfer_uncertain(
          self.ledger,
          self.reservation,
          self.transfer,
        )
      Err(@effect.DefinitelyNotSent(_)) => Ok(())
    }
    match charged {
      Ok(_) => observed
      Err(_) => Err(@effect.PossiblySent(accounting_failure))
    }
  }
}

///|
async fn NativeLocalSavedEffectFileWork::return_registered_effect_transfer(
  self : Self,
  ledger : @resources.Ledger,
  return_transport : async () -> Bool noraise,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] noraise {
  guard self.reservation is Some(reservation) else { return Ok(()) }
  if !return_transport() {
    return Err(HostAttestationOriginal(OriginalResourceScopePending))
  }
  @resources.settle_reservation(ledger, reservation)
  .map(_ => self.reservation = None)
  .map_err(_ => HostAttestationOriginal(OriginalResourceScopePending))
}

///|
priv enum RegisteredEffectTerminalObservation {
  RegisteredTerminalState(NativeClientSavedRunState)
  RegisteredUnsentRefusal(NativeClientSavedRunState)
}

///|
fn RegisteredEffectTerminalObservation::state(
  self : Self,
) -> NativeClientSavedRunState {
  match self {
    RegisteredTerminalState(state) | RegisteredUnsentRefusal(state) => state
  }
}

///|
fn NativeLocalSavedEffectFileWork::finish_registered_preflight_refusal(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  operation : NativeLocalStoreOperation,
  rows : Array[NativeRegisteredEffectRow],
  retire_unsent : Bool,
) -> Result[
  RegisteredEffectTerminalObservation?,
  NativeLocalSavedEffectAnswerIssue,
] {
  continuation
  .retain_registered_target_refusal(operation, rows, self.receipts)
  .map(state => {
    Some(
      if retire_unsent {
        RegisteredUnsentRefusal(state)
      } else {
        RegisteredTerminalState(state)
      },
    )
  })
  .map_err(issue => SavedEffectAnswerResume(issue))
}

///|
async fn[Cause] NativeLocalSavedEffectFileWork::check_registered_effect(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  ledger : @resources.Ledger,
  run_id : String,
  member_index : Int32,
  ordinal : Int32,
  row : NativeRegisteredEffectHttpRow,
  check : NativeRegisteredEffectRead[Bool, Cause],
  physical : NativeRegisteredEffectApplication[Cause],
  occurrence : NativeRegisteredEffectCheckOccurrence,
) -> Result[Bool, NativeLocalSavedEffectAnswerIssue] noraise {
  if !@local.installed_effect_operation_extent_physical(check.extent) {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  // Check current commit and target-read authority before provider I/O,
  // including when the original Set already owns receipts or an unknown row.
  if continuation.answer_origin is ConfiguredHttpsCheckpointAnswer(_, _, _) {
    match
      continuation.with_approved_effect_read(
        () => {
          continuation.configured_effect_target_current(
            {
              principal: continuation.principal,
              connection: row.connection,
              resource: row.resource,
              operation: "effect",
            },
            read_resource=Some(check.resource),
          )
        },
        controlled=operation,
      ) {
      Ok(true) => ()
      // A previous preflight read is not a write attempt. The saved
      // progress covers every member before this dispatch pass begins.
      Ok(false) => return Ok(false)
      Err(issue) => return Err(SavedEffectAnswerResume(issue))
    }
  }
  if continuation.renew_registered_resume_if_due(operation) is Err(issue) {
    return Err(SavedEffectAnswerResume(issue))
  }
  let transfer = match
    self.reserve_registered_effect_transfer(ledger, check.extent) {
    Ok(value) => value
    Err(issue) => return Err(SavedEffectAnswerApplication(Resource(issue)))
  }
  let checked = continuation.check_saved_registered_http_target(
    member_index,
    policy,
    operation,
    run_id,
    ordinal,
    row,
    check,
    transfer.observe(check.exchange, physical.unsent),
    physical.unsent,
    occurrence,
  )
  let returned = self.return_registered_effect_transfer(
    ledger,
    physical.return_transport,
  )
  complete_registered_preflight_read(checked, returned).map_err(issue => {
    SavedEffectAnswerResume(issue)
  })
}

///|
/// The observation can release the preflight gate only after its own transfer
/// owner has acknowledged return. Keep the exact failure from the read.
fn[Issue] complete_registered_preflight_read(
  read : Result[Bool, Issue],
  returned : Result[Unit, Issue],
) -> Result[Bool, Issue] {
  returned.bind(_ => read)
}

///|
/// Partition the exact retained rows under the new claim before any provider
/// checks. A newly acquired generation can classify its predecessor's
/// dispatch without a saved response as Unknown, never as an unsent row.
fn NativeLocalEffectResumeOriginal::registered_effect_progress(
  self : Self,
  controlled : NativeLocalStoreOperation,
  rows : Array[NativeRegisteredEffectRow],
) -> Result[
  Array[NativeSavedRegisteredEffectRow]?,
  NativeLocalInitialHostAttestationIssue,
] {
  guard self.record.checkpoint is Some(checkpoint) else {
    return Err(HostAttestationUnavailable)
  }
  self.with_approved_effect_read(
    () => {
      match self.fence() {
        Ok(Current) => ()
        Ok(Stale) =>
          return Err(HostAttestationJournal(Checkpoint(StaleRevision)))
        Ok(SettlementOnly) =>
          return Err(HostAttestationJournal(AuthorizationDenied))
        Err(issue) => return Err(issue)
      }
      if checkpoint.effect_ledger.is_empty() &&
        checkpoint.unknown_effects.is_empty() {
        // A fresh claim returns no restored row array. Its Work already
        // covers the frontier built after returning this Read.
        return Ok(None)
      }
      let capture = controlled.receiver.capture
      let count = rows.length().to_int64()
      // Only a previously dispatched row can retain a pending response.
      let responses = Int64::min(
        count,
        checkpoint.effect_ledger.length().to_int64(),
      )
      guard @execution.preparation_layout_units(
          [
            Records(1L, headers=6L, references=8L, words=1L),
            Records(count, headers=3L, references=12L, words=2L),
            Records(responses, headers=1L, references=0L, words=2L),
            ReferenceArrays(responses, arrays=0L, items=1L),
          ],
          [],
        )
        is Some(controls) else {
        return Err(HostAttestationJournal(CapacityExceeded))
      }
      match
        capture.prepare_model_entry_construction(
          None,
          additional_controls=Some(controls),
          retain_output=true,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(HostAttestationOriginal(issue))
      }
      capture
      .with_original_journal_queries((host, queries) => {
        guard physical_equal(host, self.host) &&
          checkpoint.unknown_effects.is_empty() &&
          checkpoint.effect_ledger
          .iter()
          .all(entry => {
            rows
            .iter()
            .any(row => {
              let item = row.ledger_item()
              item.same_item(entry) &&
              item.canonical_request_cid == entry.canonical_request_cid
            })
          }) else {
          return Err(Journal(Checkpoint(NeedsOriginalContinuation)))
        }
        let operations = queries.operation_access()
        let reads = Some(operations.reads)
        let recovered = match (checkpoint.resume_intent, self.action) {
          (Some(prior), Some(Claimed(claim))) if prior.state
            is @checkpoint.ResumeClaimed &&
            claim.claim.generation == prior.generation + 1L =>
            Some((claim, () => @env.now().reinterpret_as_int64()))
          _ => None
        }
        let progress = Array(capacity=rows.length())
        for row in rows {
          let item = row.ledger_item()
          let head = checkpoint.effect_ledger
            .rev_iter()
            .find_first(entry => item.same_item(entry))
          guard head is Some(head) else {
            progress.push(RegisteredUnsent)
            continue
          }
          guard head.canonical_request_cid == item.canonical_request_cid else {
            return Err(Journal(ChangedIntent))
          }
          let dispatch = match
            host.journal.effect_row_observation_from_retained(
              self.record,
              head.logical_item_locator_cid,
            ) {
            Ok(Some(dispatch)) => dispatch
            Ok(None) => return Err(Journal(CustodyLost))
            Err(issue) => return Err(Journal(issue))
          }
          guard item.same_item(dispatch.dispatching) &&
            dispatch.dispatching.canonical_request_cid ==
            item.canonical_request_cid else {
            return Err(Journal(ChangedIntent))
          }
          match head.state {
            @effect.Applied =>
              progress.push(RegisteredReceipt(dispatch, ItemApplied))
            @effect.Accepted =>
              progress.push(RegisteredReceipt(dispatch, ItemAccepted))
            @effect.Failed =>
              progress.push(RegisteredReceipt(dispatch, ItemFailed))
            @effect.Unknown => progress.push(RegisteredUnknown)
            @effect.Dispatching =>
              match
                read_client_effect_response_record(
                  host.database,
                  self.request,
                  dispatch.dispatching.cid,
                  reads~,
                ) {
                Ok(Some(response)) if row.matches_saved_response(response) =>
                  progress.push(RegisteredResponse(dispatch))
                Ok(None) if recovered is Some(_) =>
                  match
                    host.journal.record_effect_row_unknown_with_operations(
                      dispatch,
                      operations,
                      recovered?,
                    ) {
                    Ok(_) => progress.push(RegisteredUnknown)
                    Err(issue) => return Err(Journal(issue))
                  }
                Ok(_) =>
                  return Err(Journal(Checkpoint(NeedsOriginalContinuation)))
                Err(issue) => return Err(Journal(issue))
              }
            _ => return Err(Journal(Checkpoint(NeedsOriginalContinuation)))
          }
        }
        Ok(Some(progress))
      })
      .map_err(issue => HostAttestationOriginal(issue))
    },
    controlled~,
  )
}

///|
fn registered_http_member_original_progress(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  states : Array[@effect.EffectItemProgress],
) -> Result[@effect.EffectMemberProgress, NativeLocalSavedEffectAnswerIssue] {
  let refused = SavedEffectAnswerResume(HostAttestationUnavailable)
  guard @publication.effect_preview_member_effect_id(preview, member_index)
    is Some(effect_id) else {
    return Err(refused)
  }
  let policy : @effect.EffectItemFailurePolicy = match
    @publication.effect_preview_member_failure_policy(preview, member_index) {
    Some("halt") => HaltMember
    Some("continue") => ContinueMember
    _ => return Err(refused)
  }
  Ok({ effect_id, policy, rows: states, })
}

///|
fn registered_effect_terminal_progress(
  terminal : @effect.EffectLedgerEntry,
) -> @effect.EffectItemProgress? {
  match terminal.state {
    @effect.Applied => Some(ItemApplied)
    @effect.Accepted => Some(ItemAccepted)
    @effect.Failed => Some(ItemFailed)
    _ => None
  }
}

///|
fn[Cause] NativeRegisteredEffectSet::progress(
  self : NativeRegisteredEffectSet[Cause],
  preview : @publication.EffectPreviewIdentity,
  state : (Int32) -> @effect.EffectItemProgress,
) -> Result[@effect.EffectSetProgress, NativeLocalSavedEffectAnswerIssue] {
  let result = Array(capacity=self.members.length())
  for index, selected in self.members {
    match
      registered_http_member_original_progress(
        preview,
        index,
        Array::makei(selected.count, ordinal => state(selected.offset + ordinal)),
      ) {
      Ok(value) => result.push(value)
      Err(issue) => return Err(issue)
    }
  }
  registered_http_set_progress(result)
}

///|
fn registered_progress_issue(
  _ : @effect.EffectSetProgressIssue,
) -> NativeLocalSavedEffectAnswerIssue {
  SavedEffectAnswerResume(
    HostAttestationJournal(Checkpoint(NeedsOriginalContinuation)),
  )
}

///|
fn registered_http_set_progress(
  progress : Array[@effect.EffectMemberProgress],
) -> Result[@effect.EffectSetProgress, NativeLocalSavedEffectAnswerIssue] {
  let work = @host.client_standard_effect_computation_limits().effects.max_work
  @effect.prepare_effect_set_progress(progress, progress.length(), work, work).map_err(
    registered_progress_issue,
  )
}

///|
priv enum EffectApplicationProgress[Stop] {
  EffectApplicationAdvanced
  EffectApplicationStopped(Stop)
  EffectApplicationInvalid(@effect.EffectSetProgressIssue)
}

///|
/// Step the preflighted coordinates in canonical order. Only the returned
/// row's confirmed progress can expose the next ordinal in that member.
async fn[Stop] drive_effect_application_ready_rows(
  progress : @effect.EffectSetProgress,
  ready : Array[(Int32, Int32)],
  attempt : async (Int32, Int32) -> Result[@effect.EffectItemProgress, Stop] noraise,
) -> EffectApplicationProgress[Stop] noraise {
  for (member_index, first) in ready {
    let mut ordinal = first
    while progress.ready_at(member_index, ordinal) {
      match attempt(member_index, ordinal) {
        Ok(state) =>
          if progress.settle(member_index, ordinal, state) is Err(issue) {
            return EffectApplicationInvalid(issue)
          }
        Err(issue) => return EffectApplicationStopped(issue)
      }
      ordinal += 1
    }
  }
  EffectApplicationAdvanced
}

///|
// Already terminal rows were counted during admission. Reopening their
// receipts can verify that outcome but may never advance a second row.
fn settle_registered_row(
  progress : @effect.EffectSetProgress,
  member_index : Int32,
  ordinal : Int32,
  saved : NativeSavedRegisteredEffectRow,
  state : @effect.EffectItemProgress,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] {
  match saved {
    RegisteredReceipt(_, original) if state == original => Ok(())
    RegisteredUnknown if state is ItemUnknown => Ok(())
    RegisteredResponse(_) | RegisteredUnsent =>
      progress
      .settle(member_index, ordinal, state)
      .map_err(registered_progress_issue)
    _ => Err(SavedEffectAnswerResume(HostAttestationJournal(ChangedIntent)))
  }
}

///|
priv enum NativeRegisteredPreflightFrontier {
  RegisteredPreflightReady(Array[(Int32, Int32)])
  RegisteredPreflightRefused
  RegisteredPreflightCapacityRefused(NativeLocalSavedEffectAnswerIssue)
}

///|
/// Keep the original ready coordinates behind one preflight barrier. Earlier
/// members can lend their checks, but cannot dispatch while a later check is
/// still undecided.
async fn[Cause] NativeRegisteredEffectSet::preflight_ready(
  self : Self[Cause],
  frontier : @effect.EffectSetFrontier,
  check : async (Int32, Int32, NativeRegisteredMemberApplication[Cause]) -> Result[
    Bool,
    NativeLocalSavedEffectAnswerIssue,
  ] noraise,
) -> Result[
  NativeRegisteredPreflightFrontier,
  NativeLocalSavedEffectAnswerIssue,
] noraise {
  for (member_idx, first) in frontier.ready {
    guard self.members.get(member_idx) is Some(selected) else {
      return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
    }
    match check(member_idx, first, selected) {
      Ok(true) => ()
      Ok(false) => return Ok(RegisteredPreflightRefused)
      Err(issue) if issue.application_capacity_refusal() =>
        return Ok(RegisteredPreflightCapacityRefused(issue))
      Err(issue) => return Err(issue)
    }
  }
  Ok(RegisteredPreflightReady(frontier.ready))
}

///|
/// Revalidate the original member and row checks for the entire ready suffix.
/// The observer lends only the authority and transport from the exact owner.
async fn[Cause] NativeRegisteredMemberApplication::preflight_http(
  self : Self[Cause],
  rows : Array[NativeRegisteredEffectRow],
  first : Int32,
  check : async (
    Int32,
    NativeRegisteredEffectHttpRow,
    NativeRegisteredEffectRead[Bool, Cause],
    NativeRegisteredEffectCheckOccurrence,
  ) -> Result[Bool, NativeLocalSavedEffectAnswerIssue] noraise,
) -> Result[Bool, NativeLocalSavedEffectAnswerIssue] noraise {
  let unavailable = SavedEffectAnswerResume(HostAttestationUnavailable)
  guard self.physical is RegisteredHttp(physical) &&
    rows.get(self.offset + first) is Some(RegisteredHttpRow(first_row)) else {
    return Err(unavailable)
  }
  for index, member_check in physical.member_checks {
    match check(first, first_row, member_check, MemberCheck(index)) {
      Ok(true) => ()
      result => return result
    }
  }
  for ordinal in first..<self.count {
    guard rows.get(self.offset + ordinal) is Some(RegisteredHttpRow(row)) else {
      return Err(unavailable)
    }
    for index, slot in physical.row_checks {
      let read = match (slot.prepare)(ordinal, row) {
        Ok(value) => value
        Err(issue) => return Err(SavedEffectAnswerResume(issue))
      }
      match
        check(
          ordinal,
          row,
          read,
          RowCheck(index, checks_target=slot.checks_target),
        ) {
        Ok(true) => ()
        result => return result
      }
    }
  }
  Ok(true)
}

///|
async fn[Cause] NativeLocalSavedEffectFileWork::check_registered_unsent(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  ledger : @resources.Ledger,
  run_id : String,
  member_index : Int32,
  first : Int32,
  rows : Array[NativeRegisteredEffectRow],
  selected : NativeRegisteredMemberApplication[Cause],
) -> Result[Bool, NativeLocalSavedEffectAnswerIssue] noraise {
  let physical = match selected.physical {
    RegisteredHttp(physical) => physical
    RegisteredStore(installation, _) =>
      return continuation
        .with_approved_effect_read(
          () => {
            Ok(
              installation.current_in_original_read(operation.receiver.capture),
            )
          },
          controlled=operation,
        )
        .map_err(issue => SavedEffectAnswerResume(issue))
  }
  selected.preflight_http(rows, first, async fn(
    ordinal,
    row,
    check,
    occurrence,
  ) noraise {
    self.check_registered_effect(
      continuation, policy, operation, ledger, run_id, member_index, ordinal, row,
      check, physical, occurrence,
    )
  })
}

///|
async fn[Cause] NativeLocalSavedEffectFileWork::drive_registered_rows(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  original : NativeLocalSavedEffectApprovalOriginal,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  registered : NativeRegisteredEffectSet[Cause],
  store : @publication_store.Store,
  file_store : NativeLocalHttpSourceCleanup?,
) -> Result[
  RegisteredEffectTerminalObservation?,
  NativeLocalSavedEffectAnswerIssue,
] noraise {
  guard @publication.run_definition_run_id(original.materials.run_definition)
    is Ok(run_id) &&
    self.ledger is Some(ledger) else {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let rows = registered.rows
  let prior = match continuation.registered_effect_progress(operation, rows) {
    Ok(value) => value
    Err(issue) => return Err(SavedEffectAnswerResume(issue))
  }
  let saved_row = index => {
    prior.map(values => values[index]).unwrap_or(RegisteredUnsent)
  }
  let mut untouched = true
  let progress = match
    registered.progress(original.preview, index => {
      let saved = saved_row(index)
      if !(saved is RegisteredUnsent) {
        untouched = false
      }
      match saved {
        RegisteredUnsent => ItemUnattempted
        RegisteredUnknown => ItemUnknown
        RegisteredResponse(_) => ItemSending
        RegisteredReceipt(_, state) => state
      }
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let attempt = async fn(member_index, ordinal, saved) noraise {
    let selected = registered.members[member_index]
    let row = rows[selected.offset + ordinal]
    let terminal = match (selected.physical, row) {
      (RegisteredHttp(physical), RegisteredHttpRow(request)) =>
        self.drive_registered_http_attempt(
          continuation, original, policy, operation, ledger, run_id, member_index,
          ordinal, request, saved, physical,
        )
      (RegisteredStore(installation, _), RegisteredStoreRow(_, request)) =>
        match file_store {
          Some(owner) =>
            self.drive_registered_store_attempt(
              continuation,
              original,
              operation,
              store,
              ledger,
              installation,
              member_index,
              ordinal,
              row.ledger_item().dispatch_key_cid,
              request,
              saved,
              owner,
            )
          None => Err(SavedEffectAnswerResume(HostAttestationUnavailable))
        }
      _ => Err(SavedEffectAnswerResume(HostAttestationUnavailable))
    }
    terminal.bind(receipt => {
      match receipt {
        Some(receipt) => {
          guard registered_effect_terminal_progress(receipt.head) is Some(state) else {
            return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
          }
          self.receipts.push(receipt)
          Ok(state)
        }
        None => Ok(ItemUnknown)
      }
    })
  }
  // Recover original responses and receipts in their original inventory
  // order before admitting another dispatch from any member.
  if !untouched {
    for member_index, selected in registered.members {
      for ordinal in 0..<selected.count {
        let saved = saved_row(selected.offset + ordinal)
        if saved is RegisteredUnsent {
          continue
        }
        let restored = attempt(member_index, ordinal, saved).bind(state => {
          settle_registered_row(progress, member_index, ordinal, saved, state)
        })
        if restored is Err(issue) {
          return Err(issue)
        }
      }
    }
  }
  let frontier = progress.frontier()
  if !frontier.ready.is_empty() {
    match
      continuation.preflight_registered_effect_ledger(
        operation,
        original,
        rows,
        progress.effect_ids(),
      ) {
      Ok(_) => ()
      Err(HostAttestationJournal(CapacityExceeded)) if !untouched =>
        return self.finish_registered_preflight_refusal(
          continuation, operation, rows, false,
        )
      Err(issue) => return Err(SavedEffectAnswerResume(issue))
    }
    let ready = match
      registered.preflight_ready(frontier, async fn(
        member_index,
        first,
        selected,
      ) noraise {
        self.check_registered_unsent(
          continuation, policy, operation, ledger, run_id, member_index, first, rows,
          selected,
        )
      }) {
      Ok(RegisteredPreflightReady(ready)) => ready
      Ok(RegisteredPreflightRefused) =>
        return self.finish_registered_preflight_refusal(
          continuation, operation, rows, untouched,
        )
      Ok(RegisteredPreflightCapacityRefused(issue)) | Err(issue) =>
        return Err(issue)
    }
    let mut advanced = !untouched
    match
      drive_effect_application_ready_rows(progress, ready, async fn(
        member_index,
        ordinal,
      ) noraise {
        if continuation.renew_registered_resume_if_due(operation) is Err(issue) {
          return Err(SavedEffectAnswerResume(issue))
        }
        attempt(member_index, ordinal, RegisteredUnsent).map(state => {
          advanced = true
          state
        })
      }) {
      EffectApplicationAdvanced => ()
      EffectApplicationInvalid(issue) =>
        return Err(registered_progress_issue(issue))
      EffectApplicationStopped(issue) if advanced &&
        issue is SavedEffectAnswerApplication(Resource(_)) &&
        issue.application_capacity_refusal() =>
        return self.finish_registered_preflight_refusal(
          continuation, operation, rows, false,
        )
      EffectApplicationStopped(
        SavedEffectAnswerResume(
          HostAttestationJournal(Checkpoint(CurrentEffectWriteDenied)),
        ),
      ) =>
        return self.finish_registered_preflight_refusal(
          continuation,
          operation,
          rows,
          !advanced,
        )
      EffectApplicationStopped(issue) => return Err(issue)
    }
  }
  match progress.outcome() {
    SetFailed =>
      continuation
      .retain_registered_effect_failure(
        operation,
        original,
        rows,
        self.receipts,
      )
      .map(state => Some(RegisteredTerminalState(state)))
      .map_err(issue => SavedEffectAnswerResume(issue))
    SetSucceeded => Ok(None)
    SetNeedsReconciliation =>
      continuation
      .retain_registered_effect_unknown(operation, original, rows)
      .map(state => Some(RegisteredTerminalState(state)))
      .map_err(issue => SavedEffectAnswerResume(issue))
    SetRunning =>
      Err(
        SavedEffectAnswerResume(
          HostAttestationJournal(Checkpoint(NeedsOriginalContinuation)),
        ),
      )
  }
}

///|
async fn[Cause] NativeLocalSavedEffectFileWork::drive_registered_http_attempt(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  original : NativeLocalSavedEffectApprovalOriginal,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  ledger : @resources.Ledger,
  run_id : String,
  member_index : Int32,
  ordinal : Int32,
  row : NativeRegisteredEffectHttpRow,
  saved : NativeSavedRegisteredEffectRow,
  physical : NativeRegisteredEffectApplication[Cause],
) -> Result[NativeFileEffectRowTerminal?, NativeLocalSavedEffectAnswerIssue] noraise {
  let exchange = if saved is RegisteredUnsent {
    let transfer = match
      self.reserve_registered_effect_transfer(ledger, physical.extent) {
      Ok(transfer) => transfer
      Err(issue) => return Err(SavedEffectAnswerApplication(Resource(issue)))
    }
    Some((dispatch : @effect.EffectLedgerEntry) => {
      transfer.observe(
        observe_registered_effect_exchange(
          (physical.exchange)(
            ordinal,
            dispatch.dispatch_key_cid,
            dispatch.canonical_request_cid,
          ),
        ),
        RegisteredExchangeResource,
      )
    })
  } else {
    None
  }
  let terminal = continuation.drive_saved_registered_http_row(
    original,
    policy,
    operation,
    run_id,
    member_index,
    ordinal,
    row,
    saved,
    exchange,
    () => {
      self.return_registered_effect_transfer(ledger, physical.return_transport)
    },
    async fn(dispatch, response) noraise {
      if self.return_registered_effect_transfer(
          ledger,
          physical.return_transport,
        )
        is Err(issue) {
        return Err(issue)
      }
      match
        observe_registered_effect_projection(
          (physical.project)(ordinal, response),
        ) {
        Ok(Some(RegisteredTerminal(outcome))) => Ok(Some(outcome))
        Ok(Some(RegisteredConfirmation(confirmation))) => {
          let transfer = match
            self.reserve_registered_effect_transfer(ledger, confirmation.extent) {
            Ok(transfer) => transfer
            Err(_) => return Err(HostAttestationJournal(CapacityExceeded))
          }
          let outcome = continuation.confirm_saved_registered_http_row(
            policy,
            operation,
            run_id,
            member_index,
            ordinal,
            dispatch,
            row,
            response,
            confirmation,
            transfer.observe(
              observe_registered_effect_exchange(confirmation.exchange),
              RegisteredExchangeResource,
            ),
          )
          let returned = self.return_registered_effect_transfer(
            ledger,
            physical.return_transport,
          )
          outcome.bind(value => returned.map(_ => value))
        }
        Ok(None) => Ok(None)
        Err(issue) => Err(issue)
      }
    },
  ) catch {
    _ => Err(HostAttestationUnavailable)
  }
  let returned = self.return_registered_effect_transfer(
    ledger,
    physical.return_transport,
  )
  if terminal
    is Err(HostAttestationJournal(Checkpoint(CurrentEffectWriteDenied))) &&
    returned is Err(issue) {
    return Err(SavedEffectAnswerResume(issue))
  }
  terminal
  .bind(value => returned.map(_ => value))
  .map_err(issue => SavedEffectAnswerResume(issue))
}

///|
/// Finish after the frontier reaches an unknown outcome without another ready
/// row. The live checkpoint keeps the exact possible dispatch and any typed
/// receipts for the other rows.
fn NativeLocalEffectResumeOriginal::retain_registered_effect_unknown(
  self : Self,
  controlled : NativeLocalStoreOperation,
  original : NativeLocalSavedEffectApprovalOriginal,
  rows : Array[NativeRegisteredEffectRow],
) -> Result[NativeClientSavedRunState, NativeLocalInitialHostAttestationIssue] {
  self.retain_registered_effect_terminal(controlled, (checkpoint, _, now) => {
    registered_effect_unknown_successor(checkpoint, now, original.preview, rows)
  })
}

///|
fn registered_effect_has_unknown_row(
  checkpoint : NativeClientCheckpointRecord,
  rows : Iter[@host.ClientRegisteredEffectLedgerRow],
) -> Bool {
  rows.any(row => {
    checkpoint.effect_ledger
    .rev_iter()
    .find_first(entry => row.same_item(entry))
    is Some(head) &&
    head.canonical_request_cid == row.canonical_request_cid &&
    head.state is @effect.Unknown
  })
}

///|
fn registered_effect_unknown_successor(
  checkpoint : NativeClientCheckpointRecord,
  now : Int64,
  preview : @publication.EffectPreviewIdentity,
  rows : Array[NativeRegisteredEffectRow],
) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue] {
  let unknown = []
  let mut offset = 0
  for index in 0..<@publication.effect_preview_member_count(preview) {
    guard @publication.effect_preview_row_count(preview, index) is Some(count) &&
      @publication.effect_preview_member_effect_id(preview, index)
      is Some(effect_id) &&
      count <= rows.length() - offset else {
      return Err(CustodyLost)
    }
    if registered_effect_has_unknown_row(
        checkpoint,
        rows[offset:offset + count].iter().map(row => row.ledger_item()),
      ) {
      unknown.push(effect_id)
    }
    offset += count
  }
  guard offset == rows.length() && !unknown.is_empty() else {
    return Err(CustodyLost)
  }
  complete_registered_effect_unknown(checkpoint, now, unknown)
}

///|
fn complete_registered_effect_unknown(
  checkpoint : NativeClientCheckpointRecord,
  now : Int64,
  unknown : Array[String],
) -> Result[NativeClientCheckpointRecord, NativeClientRunJournalIssue] {
  guard checkpoint.resume_intent is Some(intent) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(CustodyLost)
  }
  @host.complete_unpublished_effect_checkpoint(
    {
      ..checkpoint,
      resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
    },
    at,
    unknown,
  ).map_err(_ => Checkpoint(InvalidMaterial))
}
