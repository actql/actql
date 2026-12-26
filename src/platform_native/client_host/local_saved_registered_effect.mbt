///|
pub(all) struct NativeRegisteredEffectRecoveryMember {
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
pub(all) struct NativeRegisteredEffectRecoveryRow {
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
pub(all) struct NativeRegisteredEffectRecoveryRead {
  selected_effect : NativeRegisteredEffectRecoveryMember
  recovery : @mock_review.EffectConnectorRecovery
  rows : FixedArray[NativeRegisteredEffectRecoveryRow]
  after_value_wire : (Int32) -> String?
  after_value : (Int32) -> @canonical.CanonicalValue?
  preview_wire : String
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
pub(all) struct NativeRegisteredEffectRowCheck[Cause] {
  extent : @local.ClientInstalledEffectOperationExtent
  checks_target : Bool
  prepare : (Int32, NativeRegisteredEffectHttpRow) -> Result[
    NativeRegisteredEffectRead[Bool, Cause],
    NativeLocalInitialHostAttestationIssue,
  ]
}

///|
pub(all) struct NativeRegisteredEffectApplication[Cause] {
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
    NativeRegisteredEffectProjection[Cause],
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
fn[Cause] NativeLocalEffectResumeOriginal::borrow_saved_registered_effect(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  journal : NativeLocalJournalCapture,
  transport : NativeRegisteredCreateTransport[Cause]?,
  legacy : ((NativeRegisteredEffectRecoveryRead) -> Result[
    NativeRegisteredEffectApplication[Cause],
    NativeLocalInitialHostAttestationIssue,
  ])?,
) -> Result[
  (NativeRegisteredEffectApplication[Cause], Int32),
  NativeLocalSavedEffectAnswerIssue,
] {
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
    return Err(SavedEffectAnswerAdoption(issue))
  }
  journal.prepare_registered_effect_application(
    {
      materials: original.materials,
      preview: original.preview,
      preview_original: original.preview_original,
      preview_wire: original.preview_wire,
      wire_limits: original.wire_limits,
      row_keys: original.row_keys,
      connector_recovery: original.connector_recovery,
    },
    () => !self.retired,
    transport,
    legacy,
  )
}

///|
priv struct NativeRegisteredEffectEvidence {
  materials : @host.ClientEffectRunMaterials
  preview : @publication.EffectPreviewIdentity
  preview_original : @canonical.CanonicalValue
  preview_wire : String
  wire_limits : @checkpoint.WireLimits
  row_keys : Array[Array[@effect.EffectDispatchKey]]
  connector_recovery : Array[@mock_review.EffectConnectorRecovery]
}

///|
/// The request projection borrows the checked computation and Preview.
/// The calling Work owns live dispatch authority and all mutations.
fn[Cause] NativeLocalJournalCapture::prepare_registered_effect_application(
  journal : Self,
  evidence : NativeRegisteredEffectEvidence,
  current : () -> Bool,
  transport : NativeRegisteredCreateTransport[Cause]?,
  legacy : ((NativeRegisteredEffectRecoveryRead) -> Result[
    NativeRegisteredEffectApplication[Cause],
    NativeLocalInitialHostAttestationIssue,
  ])?,
) -> Result[
  (NativeRegisteredEffectApplication[Cause], Int32),
  NativeLocalSavedEffectAnswerIssue,
] {
  let { preview, preview_original: value, preview_wire, wire_limits, .. } = evidence
  guard evidence.connector_recovery is [recovery] &&
    evidence.row_keys is [keys] &&
    @publication.effect_preview_member_count(preview) == 1 &&
    @publication.effect_preview_row_count(preview, 0) is Some(count) &&
    @publication.effect_preview_member_effect_id(preview, 0) is Some(effect_id) &&
    @publication.effect_preview_member_kind(preview, 0) is Some(kind) &&
    @publication.effect_preview_member_source_binding_cid(preview, 0)
    is Some(binding_cid) &&
    @publication.effect_preview_member_capability_evidence_cid(preview, 0)
    is Some(capability_cid) &&
    @publication.effect_preview_member_resolved_contract(preview, 0)
    is Some(contract) &&
    @canonical.object_field(value, "invocation_cid")
    is Some(@canonical.String(invocation_cid)) &&
    @canonical.object_field(value, "effects") is Some(@canonical.Array(effects)) &&
    @canonical.array_at(effects, 0) is Some(member_value) &&
    @canonical.object_field(member_value, "target")
    is Some(@canonical.String(target)) else {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let (mapping, mapping_cid) = match contract {
    Mapping(reference, cid) if kind != "command" => (reference, cid)
    Command(reference, cid) if kind == "command" => (reference, cid)
    _ => return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  if count > @host.CLIENT_EFFECT_DISPATCH_RUN_ROWS {
    return Err(
      SavedEffectAnswerResume(HostAttestationJournal(CapacityExceeded)),
    )
  }
  let raw = @resources.managed_reference_array_placement(count.to_int64())
  if journal.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        record_headers: count.to_int64() + 8L,
        reference_slots: count.to_int64() * 4L + 31L,
        scalar_words: count.to_int64(),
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
    guard @publication.effect_preview_ordered_row_identity(preview, 0, ordinal)
      is Some(row) &&
      @publication.effect_preview_row_index(preview, 0, row)
      is Some(source_index) &&
      keys.get(source_index) is Some(key) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    let dispatch_key_cid = @effect.effect_dispatch_key_cid(key)
    guard @publication.effect_preview_row_key(preview, 0, source_index) ==
      Some(dispatch_key_cid) else {
      return Err(SavedEffectAnswerAdoption(CustodyLost))
    }
    let guard_version_cid = @publication.effect_preview_row_guard_version_cid(
      preview, 0, source_index,
    )
    if kind == "upsert" &&
      guard_version_cid is None &&
      !@publication.effect_preview_row_states_absent_to_present(
        preview, 0, source_index,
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
      native_effect_ordered_row_original(preview, value, 0, ordinal)
      is Some(change) &&
      @canonical.object_field(change, "after") is Some(after) else {
      return None
    }
    @canonical.object_field(after, "value")
  }
  let input : NativeRegisteredEffectRecoveryRead = {
    selected_effect,
    recovery,
    rows,
    preview_wire,
    wire_limits,
    after_value,
    after_value_wire: ordinal => {
      guard after_value(ordinal) is Some(value) else { return None }
      Some(
        @canonical.stringify_value(
          value,
          wire_limits.max_wire_bytes,
          wire_limits.max_nodes,
          wire_limits.max_depth,
        ),
      ) catch {
        _ => None
      }
    },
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
    journal.select_saved_create_in_original_read(
      selected_effect, evidence, recovery,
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
        journal.select_registered_mutation_in_original_read(
          evidence.materials.prepared,
          kind,
          target,
          mapping,
          mapping_cid,
        ) {
        Ok(value) => value
        Err(issue) =>
          return Err(SavedEffectAnswerResume(HostAttestationOriginal(issue)))
      }
      match (mutation, transport, legacy) {
        (Some(original), _, _) if recovery.kind != original.codec.recovery.kind =>
          Err(HostAttestationOriginal(CustodyLost))
        (Some(original), Some(physical), _) =>
          original.prepare_saved_mutation(journal, input, physical)
        (None, _, Some(borrow)) => borrow(input)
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
  .map_err(_ => HostAttestationJournal(CapacityExceeded))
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
  rows : Array[NativeRegisteredEffectHttpRow],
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
  ordinal : Int32,
  rows : Array[NativeRegisteredEffectHttpRow],
  check : NativeRegisteredEffectRead[Bool, Cause],
  physical : NativeRegisteredEffectApplication[Cause],
  occurrence : NativeRegisteredEffectCheckOccurrence,
  untouched~ : Bool,
  first_check~ : Bool,
) -> Result[
  RegisteredEffectTerminalObservation?,
  NativeLocalSavedEffectAnswerIssue,
] noraise {
  if !@local.installed_effect_operation_extent_physical(check.extent) {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let row = rows[ordinal]
  let refuse = (retire_unsent : Bool) => {
    self.finish_registered_preflight_refusal(
      continuation, operation, rows, retire_unsent,
    )
  }
  // Check current commit and target-read authority before provider I/O,
  // including when the original Set already owns receipts or an unknown row.
  if continuation.configured_effect_account is Some(_) {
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
      Ok(false) => return refuse(untouched && first_check)
      Err(issue) => return Err(SavedEffectAnswerResume(issue))
    }
  }
  if continuation.renew_registered_resume_if_due(operation) is Err(issue) {
    return Err(SavedEffectAnswerResume(issue))
  }
  let transfer = match
    self.reserve_registered_effect_transfer(ledger, check.extent) {
    Ok(value) => value
    Err(AttemptLimit | TransferLimit | RetentionLimit | ExecutionLimit) =>
      return refuse(untouched)
    Err(issue) => return Err(SavedEffectAnswerApplication(Resource(issue)))
  }
  let checked = continuation.check_saved_registered_http_target(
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
  match checked.bind(value => returned.map(_ => value)) {
    Ok(true) => Ok(None)
    Ok(false) => refuse(untouched)
    Err(issue) => Err(SavedEffectAnswerResume(issue))
  }
}

///|
/// Partition the exact retained rows under the new claim before any provider
/// checks. A newly acquired generation can classify its predecessor's
/// dispatch without a saved response as Unknown, never as an unsent row.
fn NativeLocalEffectResumeOriginal::registered_effect_progress(
  self : Self,
  controlled : NativeLocalStoreOperation,
  rows : Array[NativeRegisteredEffectHttpRow],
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
      let capture = controlled.receiver.capture
      let count = rows.length().to_int64()
      match
        capture.prepare_model_entry_construction(
          None,
          additional_controls=Some({
            // Retain the Common member progress beside the saved row
            // partition and its original dispatch handles.
            record_headers: 6L + 3L * count,
            reference_slots: 8L + 12L * count,
            scalar_words: 1L + 2L * count,
            owned_utf16_units: 0L,
            owned_wire_bytes: 0L,
          }),
          retain_output=true,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(HostAttestationOriginal(issue))
      }
      if checkpoint.effect_ledger.is_empty() &&
        checkpoint.unknown_effects.is_empty() {
        return Ok(None)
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
            .any(row => row.dispatch_key_cid == entry.dispatch_key_cid)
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
          let head = checkpoint.effect_ledger
            .rev_iter()
            .find_first(entry => entry.dispatch_key_cid == row.dispatch_key_cid)
          guard head is Some(head) else {
            progress.push(RegisteredUnsent)
            continue
          }
          guard head.canonical_request_cid == row.request_cid else {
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
          guard dispatch.dispatching.dispatch_key_cid == row.dispatch_key_cid &&
            dispatch.dispatching.canonical_request_cid == row.request_cid else {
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
                Ok(Some(response)) if response.protocol
                  is @host.HttpOriginal(_, _) &&
                  response.body.length() <= row.response_bytes =>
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
  states : Array[@effect.EffectItemProgress],
) -> Result[@effect.EffectMemberProgress, NativeLocalSavedEffectAnswerIssue] {
  let refused = SavedEffectAnswerResume(HostAttestationUnavailable)
  guard @publication.effect_preview_member_effect_id(preview, 0)
    is Some(effect_id) else {
    return Err(refused)
  }
  let policy : @effect.EffectItemFailurePolicy = match
    @publication.effect_preview_member_failure_policy(preview, 0) {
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
fn registered_http_member_frontier(
  member_progress : @effect.EffectMemberProgress,
) -> Result[@effect.EffectSetFrontier, NativeLocalSavedEffectAnswerIssue] {
  let count = member_progress.rows.length()
  // One admitted member, one scan of its rows and one ready position.
  @effect.effect_set_frontier([member_progress], 1, count, count + 2).map_err(_ => {
    SavedEffectAnswerResume(
      HostAttestationJournal(Checkpoint(NeedsOriginalContinuation)),
    )
  })
}

///|
/// The Common frontier identified the first unsent row. The validated history
/// makes the remainder an unsent suffix. Check it before entry of any write.
async fn[Cause] NativeLocalSavedEffectFileWork::check_registered_unsent(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  ledger : @resources.Ledger,
  run_id : String,
  first : Int32,
  rows : Array[NativeRegisteredEffectHttpRow],
  physical : NativeRegisteredEffectApplication[Cause],
  untouched~ : Bool,
) -> Result[
  RegisteredEffectTerminalObservation?,
  NativeLocalSavedEffectAnswerIssue,
] noraise {
  for index, check in physical.member_checks {
    match
      self.check_registered_effect(
        continuation,
        policy,
        operation,
        ledger,
        run_id,
        first,
        rows,
        check,
        physical,
        MemberCheck(index),
        untouched~,
        first_check=first == 0 && index == 0,
      ) {
      Ok(None) => ()
      result => return result
    }
  }
  for ordinal in first..<rows.length() {
    let row = rows[ordinal]
    for index, slot in physical.row_checks {
      let check = match (slot.prepare)(ordinal, row) {
        Ok(value) => value
        Err(issue) => return Err(SavedEffectAnswerResume(issue))
      }
      match
        self.check_registered_effect(
          continuation,
          policy,
          operation,
          ledger,
          run_id,
          ordinal,
          rows,
          check,
          physical,
          RowCheck(index, checks_target=slot.checks_target),
          untouched~,
          first_check=ordinal == 0 &&
            index == 0 &&
            physical.member_checks.is_empty(),
        ) {
        Ok(None) => ()
        result => return result
      }
    }
  }
  Ok(None)
}

///|
async fn[Cause] NativeLocalSavedEffectFileWork::drive_registered_rows(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  original : NativeLocalSavedEffectApprovalOriginal,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  physical : NativeRegisteredEffectApplication[Cause],
  row_count : Int32,
) -> Result[
  RegisteredEffectTerminalObservation?,
  NativeLocalSavedEffectAnswerIssue,
] noraise {
  guard @publication.run_definition_run_id(original.materials.run_definition)
    is Ok(run_id) &&
    self.ledger is Some(ledger) else {
    return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
  }
  let rows = Array(capacity=row_count)
  for ordinal in 0..<row_count {
    match (physical.request)(ordinal) {
      Ok(row) => {
        guard original.ordered_row_key(0, ordinal) is Some(key) &&
          @effect.effect_dispatch_key_cid(key) == row.dispatch_key_cid else {
          return Err(
            SavedEffectAnswerResume(HostAttestationJournal(ChangedIntent)),
          )
        }
        rows.push(row)
      }
      Err(issue) => return Err(SavedEffectAnswerResume(issue))
    }
  }
  let progress = match
    continuation.registered_effect_progress(operation, rows) {
    Ok(value) => value
    Err(issue) => return Err(SavedEffectAnswerResume(issue))
  }
  let saved_row = ordinal => {
    progress.map(rows => rows[ordinal]).unwrap_or(RegisteredUnsent)
  }
  let member_progress = match
    registered_http_member_original_progress(
      original.preview,
      Array::makei(row_count, ordinal => {
        match saved_row(ordinal) {
          RegisteredUnsent => ItemUnattempted
          RegisteredUnknown => ItemUnknown
          RegisteredResponse(_) => ItemSending
          RegisteredReceipt(_, state) => state
        }
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let effect_id = member_progress.effect_id
  let mut frontier = match registered_http_member_frontier(member_progress) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut checked_targets = false
  let untouched = member_progress.rows.all(state => state is ItemUnattempted)
  for ordinal, row in rows {
    let saved = saved_row(ordinal)
    let exchange = if saved is RegisteredUnsent {
      if frontier.outcome is (SetFailed | SetNeedsReconciliation) {
        break
      }
      guard frontier.ready is [(0, next)] && next == ordinal else {
        return Err(
          SavedEffectAnswerResume(
            HostAttestationJournal(Checkpoint(NeedsOriginalContinuation)),
          ),
        )
      }
      if !checked_targets {
        match
          continuation.preflight_registered_effect_ledger(
            operation, original, rows, ordinal, effect_id,
          ) {
          Ok(_) => ()
          Err(HostAttestationJournal(CapacityExceeded)) =>
            return self.finish_registered_preflight_refusal(
              continuation, operation, rows, untouched,
            )
          Err(issue) => return Err(SavedEffectAnswerResume(issue))
        }
        match
          self.check_registered_unsent(
            continuation,
            policy,
            operation,
            ledger,
            run_id,
            ordinal,
            rows,
            physical,
            untouched~,
          ) {
          Ok(None) => checked_targets = true
          result => return result
        }
      }
      if continuation.renew_registered_resume_if_due(operation) is Err(issue) {
        return Err(SavedEffectAnswerResume(issue))
      }
      let transfer = match
        self.reserve_registered_effect_transfer(ledger, physical.extent) {
        Ok(transfer) => transfer
        Err(AttemptLimit | TransferLimit | RetentionLimit | ExecutionLimit) =>
          return self.finish_registered_preflight_refusal(
            continuation,
            operation,
            rows,
            untouched && ordinal == 0,
          )
        Err(issue) => return Err(SavedEffectAnswerApplication(Resource(issue)))
      }
      Some((dispatch : @effect.EffectLedgerEntry) => {
        transfer.observe(
          (physical.exchange)(
            ordinal,
            dispatch.dispatch_key_cid,
            dispatch.canonical_request_cid,
          ),
          physical.unsent,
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
      0,
      ordinal,
      row,
      saved,
      exchange,
      physical.unsent,
      async fn(dispatch, response) noraise {
        if self.return_registered_effect_transfer(
            ledger,
            physical.return_transport,
          )
          is Err(issue) {
          return Err(issue)
        }
        match (physical.project)(ordinal, response) {
          Ok(RegisteredTerminal(outcome)) => Ok(outcome)
          Ok(RegisteredConfirmation(confirmation)) => {
            let transfer = match
              self.reserve_registered_effect_transfer(
                ledger,
                confirmation.extent,
              ) {
              Ok(transfer) => transfer
              Err(_) => return Err(HostAttestationJournal(CapacityExceeded))
            }
            let outcome = continuation.confirm_saved_registered_http_row(
              policy,
              operation,
              run_id,
              0,
              ordinal,
              dispatch,
              row,
              response,
              confirmation,
              transfer.observe(confirmation.exchange, physical.unsent),
              physical.unsent,
            )
            let returned = self.return_registered_effect_transfer(
              ledger,
              physical.return_transport,
            )
            outcome.bind(value => returned.map(_ => value))
          }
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
    match terminal.bind(value => returned.map(_ => value)) {
      Ok(receipt) => {
        let state : @effect.EffectItemProgress = match receipt {
          Some(receipt) => {
            self.receipts.push(receipt)
            match registered_effect_terminal_progress(receipt.head) {
              Some(value) => value
              None =>
                return Err(SavedEffectAnswerResume(HostAttestationUnavailable))
            }
          }
          None => ItemUnknown
        }
        // The stored heads already contributed to the initial frontier.
        if member_progress.rows[ordinal] != state {
          member_progress.rows[ordinal] = state
          frontier = match registered_http_member_frontier(member_progress) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        }
      }
      Err(issue) => return Err(SavedEffectAnswerResume(issue))
    }
  }
  match frontier.outcome {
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
      .retain_registered_effect_unknown(operation, effect_id, rows)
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
/// Finish after the frontier reaches an unknown outcome without another ready
/// row. The live checkpoint keeps the exact possible dispatch and any typed
/// receipts for the other rows.
fn NativeLocalEffectResumeOriginal::retain_registered_effect_unknown(
  self : Self,
  controlled : NativeLocalStoreOperation,
  effect_id : String,
  rows : Array[NativeRegisteredEffectHttpRow],
) -> Result[NativeClientSavedRunState, NativeLocalInitialHostAttestationIssue] {
  self.retain_registered_effect_terminal(controlled, (checkpoint, _, now) => {
    guard registered_effect_has_unknown_row(
      checkpoint,
      rows.iter().map(row => (row.dispatch_key_cid, row.request_cid)),
    ) else {
      return Err(CustodyLost)
    }
    registered_effect_unknown_successor(checkpoint, now, effect_id)
  })
}

///|
fn registered_effect_has_unknown_row(
  checkpoint : NativeClientCheckpointRecord,
  rows : Iter[(String, String)],
) -> Bool {
  rows.any(row => {
    let (dispatch_key_cid, request_cid) = row
    checkpoint.effect_ledger
    .rev_iter()
    .find_first(entry => entry.dispatch_key_cid == dispatch_key_cid)
    is Some(head) &&
    head.canonical_request_cid == request_cid &&
    head.state is @effect.Unknown
  })
}

///|
fn registered_effect_unknown_successor(
  checkpoint : NativeClientCheckpointRecord,
  now : Int64,
  effect_id : String,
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
    [effect_id],
  ).map_err(_ => Checkpoint(InvalidMaterial))
}
