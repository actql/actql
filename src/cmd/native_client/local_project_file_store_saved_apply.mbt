///|
priv struct LocalProjectFileSavedStoreApproval {
  original : @local_host.NativeLocalSavedEffectApprovalOriginal
  members : Array[LocalProjectFileSavedStoreMember]
  source : LocalProjectFileSavedContentSource
  rows : Int
}

///|
fn LocalCommandPreparationOriginal::fund_saved_file_store_constructor(
  self : Self,
  work : LocalNativeSavedEffectFileWork,
  phase : @execution.ExecutionCapacity?,
  raw : Int64?,
  row_phase? : Ref[@execution.ExecutionCapacity]? = None,
) -> Bool {
  guard !self.closing &&
    !self.closed &&
    self.primary is None &&
    self.business is Some(business) &&
    business.active &&
    business.saved_effect_files is Some(current) &&
    physical_equal(current, work) &&
    work.entry is Some(entry) &&
    phase is Some(phase) &&
    raw is Some(raw) &&
    saved_effect_file_next_phase_capacity(
      row_phase.map(value => value.val).unwrap_or(work.capacity),
      phase,
    )
    is Some(requested) &&
    native_mock_effect_capacity_envelope(work.capacity, requested)
    is Some(capacity) else {
    return false
  }
  work.capacity = capacity
  match
    entry.prepare_constructor_in_entered_scope(
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
      raw,
      entered_ledger=work.ledger,
    ) {
    Ok(_) => {
      if row_phase is Some(current) {
        current.val = requested
      }
      true
    }
    Err(issue) => {
      self.retain_primary(CommandSavedFileEntry(issue))
      false
    }
  }
}

///|
// Restore the approved request vector using the original Read before claiming
// any work. Only the exact checked Command and current installation can enter.
fn LocalCommandPreparationOriginal::prepare_saved_file_store_approval(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  original : @local_host.NativeLocalSavedEffectApprovalOriginal,
  installation : LocalRunInstallation,
  stores : Array[LocalProjectFileStoreInstallation],
) -> LocalProjectFileSavedStoreApproval raise ClientStop {
  guard self.file_inputs is Some(files) &&
    local_project_file_environment_owner_current(self, files) &&
    stores.length() == files.files.length() &&
    stores.iter().all(store => files.owns_file(store.file)) &&
    self.business is Some(business) &&
    business.saved_effect_files is Some(work) &&
    work.ledger is None &&
    work.file_store_row is None &&
    original.run_materials().request is Some(request) else {
    stop("LocalOriginalEffectInstallationUnavailable")
  }
  let preview = original.effect_preview()
  let count = @publication.effect_preview_member_count(preview)
  let max_work = @run_host.client_standard_effect_computation_limits().effects.max_work
  let limits = original.publication_limits()
  self.with_business_request(capture, () => {
    let current = () => {
      !self.closing &&
      !self.closed &&
      self.primary is None &&
      business.active &&
      business.saved_effect_files is Some(selected) &&
      physical_equal(selected, work)
    }
    let fund = (phase, raw) => {
      self.fund_saved_file_store_constructor(work, phase, raw)
    }
    guard count > 0 &&
      count <= max_work &&
      @execution.preparation_array_representation(1L, count.to_int64(), false)
      is Some(array) &&
      @execution.preparation_representation_cost({
        ..array,
        record_headers: array.record_headers + 1L,
        reference_slots: array.reference_slots + 3L,
        scalar_words: array.scalar_words + 1L,
      })
      is Some(bytes) &&
      fund(
        @execution.execution_capacity(bytes, bytes),
        @local_host.native_saved_effect_constructor_placement(
          0L,
          count.to_int64(),
        ),
      ) else {
      stop("LocalOriginalFileStoreReviewUnavailable")
    }
    let members : Array[LocalProjectFileSavedStoreMember] = Array(
      capacity=count,
    )
    let mut rows = 0
    for member_index in 0..<count {
      guard current() &&
        @publication.effect_preview_member_source_binding_cid(
          preview, member_index,
        )
        is Some(binding) &&
        stores.iter().find_first(value => value.binding_cid == binding)
        is Some(selected) &&
        @publication.effect_preview_row_count(preview, member_index)
        is Some(selected_rows) &&
        selected_rows <= max_work - rows &&
        prepare_saved_project_file_store_member(
          original, selected, member_index, limits, max_work, current, fund,
        )
        is Some(prepared) else {
        stop("LocalOriginalEffectRequestUnavailable")
      }
      members.push(prepared)
      rows += selected_rows
    }
    let source = self.prepare_saved_project_file_content_source(
      original, request, installation, current, fund,
    )
    { original, members, source, rows, }
  })
}

///|
// Prepare the exact original holding and destination before recording the
// dispatch. Each acquired child is attached before its scope can refuse.
fn LocalCommandPreparationOriginal::prepare_saved_file_store_row(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  work : LocalNativeSavedEffectFileWork,
  source : LocalProjectFileSavedContentSource,
  selected_member : LocalProjectFileSavedStoreMember,
  ordinal : Int,
  base : @execution.ExecutionCapacity,
) -> Unit raise ClientStop {
  guard self.business is Some(business) &&
    business.saved_effect_files is Some(original_work) &&
    physical_equal(original_work, work) &&
    work.entry is Some(entry) &&
    work.ledger is Some(ledger) &&
    work.file_store_row is None &&
    self.run_observation is Some(observation) &&
    observation.store is Some(store) &&
    selected_member.requests.get(ordinal) is Some(request) else {
    stop("LocalOriginalEffectTargetUnavailable")
  }
  let target = selected_member.installation
  let limits = local_project_mock_file_limits()
  let diagnostics = self.profile.diagnostic_ceiling
  let (destination_space, destination_raw) = local_project_file_store_destination_capacity(
    target.target.root,
    request.path,
    diagnostics,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let row : LocalProjectFileStoreActiveRow = {
    destination: {
      installation: target,
      request,
      roots: [],
      open_failure: None,
    },
    store,
    selected: None,
    content: None,
    transfer: None,
    transport_returned: false,
    content_returned: false,
    capacity: None,
    dispatch_custody: NoReturnedFileStoreDispatch,
  }
  work.file_store_row = Some(row)
  // Only scratch belonging to the already closed row is reused. The entry
  // retains its high-water capacity, and the next row funds its own live sum.
  let row_phase = Some(Ref(base))
  let current = () => {
    !self.closing &&
    !self.closed &&
    self.primary is None &&
    business.saved_effect_files is Some(actual_work) &&
    physical_equal(actual_work, work) &&
    work.file_store_row is Some(actual_row) &&
    physical_equal(actual_row, row)
  }
  let fund_content = (capacity, raw) => {
    if !current() {
      return false
    }
    self.with_business_request(capture, () => {
      self.fund_saved_file_store_constructor(work, capacity, raw, row_phase~)
    }) catch {
      ClientStop(_) => false
    }
  }
  let content = self.restore_saved_project_file_content(
    source,
    request,
    store,
    limits.chunk_bytes,
    current,
    fund_content,
    restored => row.content = Some(restored),
  )
  self.with_business_request(capture, () => {
    if !self.fund_saved_file_store_constructor(
        work,
        Some(destination_space),
        Some(destination_raw),
        row_phase~,
      ) {
      stop("LocalOriginalEffectCapacityUnavailable")
    }
    let selected = match
      row.destination.open_in_current_scope(current, diagnostics) {
      Ok(value) => value
      Err(issue) => {
        self.retain_primary(CommandBusinessSource(@row_file.Filesystem(issue)))
        stop("LocalOriginalEffectTargetUnavailable")
      }
    }
    row.selected = Some(selected)
    let (root, directory, name) = selected
    let stem = "actql-store-" +
      selected_member.member_index.to_string() +
      "-" +
      ordinal.to_string()
    let staging = if stem == name { stem + "-pending" } else { stem }
    let fund = (retained, execution, raw) => {
      guard current() && row.capacity is None else {
        return Err(@initial_resources.InvalidCharge)
      }
      match
        entry.reserve_constructor_child_in_entered_scope(
          ledger, retained, execution, raw,
        ) {
        Ok(reservation) => {
          row.capacity = Some(reservation)
          Ok(reservation)
        }
        Err(issue) => {
          self.retain_primary(CommandSavedFileEntry(issue))
          Err(@initial_resources.InvalidCharge)
        }
      }
    }
    match
      @row_file.prepare_native_file_store_transfer(
        root,
        directory,
        name,
        staging,
        content.original,
        content.custody,
        limits.chunk_bytes,
        current,
        ledger,
        fund,
      ) {
      Ok(transfer) => row.transfer = Some(transfer)
      Err(issue) => {
        self.retain_primary(CommandBusinessSource(issue))
        stop("LocalOriginalEffectTargetUnavailable")
      }
    }
  })
}

///|
// Use the original current Account decision for this same installed target.
fn LocalCommandPreparationOriginal::require_saved_file_store_write(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  selected_member : LocalProjectFileSavedStoreMember,
) -> @authorization.DispatchAuthorization raise ClientStop {
  let installation = selected_member.installation
  guard installation.file.declaration is Some((declaration, scope, _)) &&
    physical_equal(declaration, installation.declaration) else {
    stop("LocalOriginalEffectInstallationUnavailable")
  }
  match
    continuation.authorize_saved_file_store_command_in_original_read(
      capture,
      selected_member.member_index,
      installation.declaration,
      scope,
      installation.binding_cid,
    ) {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandSavedFileResume(issue))
      stop("LocalOriginalEffectWriteDenied")
    }
  }
}

///|
fn LocalCommandPreparationOriginal::require_saved_file_store_row_fence(
  self : Self,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  dispatch : @local_host.NativeClientEffectDispatchClaim,
) -> Unit raise ClientStop {
  self.with_saved_effect_journal(() => {
    match continuation.fence(dispatch=Some(dispatch)) {
      Ok(@local_host.Current) => ()
      Ok(_) => stop("LocalOriginalEffectFenceUnavailable")
      Err(issue) => {
        self.retain_primary(CommandSavedFileResume(issue))
        stop("LocalOriginalEffectFenceUnavailable")
      }
    }
  })
}

///|
// Record only on the existing original Journal after a physical refusal.
// The caller has already retained the primary; a secondary failure leaves
// the original possible-send custody attached to this same row.
fn LocalCommandPreparationOriginal::retain_saved_file_store_unknown(
  self : Self,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  row : LocalProjectFileStoreActiveRow,
  dispatch : @local_host.NativeClientEffectDispatchClaim,
) -> Unit raise ClientStop {
  self.with_saved_effect_journal(() => {
    guard row.dispatch_custody is FileStoreDispositionPending(actual) &&
      physical_equal(dispatch, actual) else {
      stop("LocalOriginalEffectDispatchUnavailable")
    }
    continuation
    .record_row_unknown_in_original_read(dispatch)
    .map_err(issue => CommandSavedFileResume(issue))
    |> command_preparation_result
    |> ignore
    row.dispatch_custody = FileStoreDispositionRetained
  })
}

///|
// Run only one already backed row on the owned original. The member has
// authenticated all requests; the attempt and its transfer budget were
// reserved by this same unopened child before Journal dispatch.
fn LocalCommandPreparationOriginal::send_prepared_saved_file_store_row(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  work : LocalNativeSavedEffectFileWork,
  selected_member : LocalProjectFileSavedStoreMember,
  ordinal : Int,
  max_response_bytes : Int,
) -> (
  @effect.LogicalItemLocator,
  @effect.EffectDispatchKey,
  @effect.EffectLedgerBasis,
  @local_host.NativeClientEffectDispatchClaim,
  @authorization.DispatchAuthorization,
) raise ClientStop {
  guard self.business is Some(business) &&
    business.saved_effect_files is Some(saved) &&
    physical_equal(saved, work) &&
    work.file_store_row is Some(row) &&
    row.dispatch_custody is NoReturnedFileStoreDispatch &&
    !row.transport_returned &&
    !row.content_returned &&
    row.transfer is Some(transfer) &&
    row.content is Some(_) &&
    row.selected is Some(_) &&
    selected_member.requests.get(ordinal) is Some(request) &&
    physical_equal(row.destination.installation, selected_member.installation) &&
    physical_equal(row.destination.request, request) &&
    self.run_observation is Some(observation) &&
    observation.store is Some(store) &&
    physical_equal(row.store, store) else {
    stop("LocalOriginalEffectTargetUnavailable")
  }
  let original = continuation
    .application_original_in_original_read()
    .unwrap_or_else(() => stop("LocalCheckpointOriginalUnavailable"))
  self.require_saved_file_store_write(capture, continuation, selected_member)
  |> ignore
  let (locator, key, basis) = continuation
    .prepare_application_file_row_in_original_read(
      selected_member.member_index,
      ordinal,
      request.cid,
    )
    .unwrap_or_else(() => stop("LocalOriginalEffectRowUnavailable"))
  let (dispatch, dispatch_cid) = self.with_saved_effect_journal(() => {
    match
      continuation.dispatch_file_store_row(
        original.effect_preview(),
        selected_member.member_index,
        ordinal,
        locator,
        key,
        basis,
        request.path,
        max_response_bytes,
      ) {
      Ok(@local_host.DispatchRecorded(dispatch)) => {
        // Preserve the original before a failed Journal scope return.
        row.dispatch_custody = FileStoreDispositionPending(dispatch)
        let dispatch_cid = dispatch
          .funded_file_store_dispatch_cid()
          .unwrap_or_else(() => stop("LocalOriginalEffectDispatchUnavailable"))
        (dispatch, dispatch_cid)
      }
      Ok(_) => stop("LocalOriginalEffectRowNoSend")
      Err(issue) => {
        self.retain_primary(CommandSavedFileResume(issue))
        stop("LocalOriginalEffectDispatchUnavailable")
      }
    }
  })
  self.require_saved_file_store_write(capture, continuation, selected_member)
  |> ignore
  self.require_saved_file_store_row_fence(continuation, dispatch)
  let staged = self.with_business_request(capture, () => {
    let result = match transfer.bind_original_dispatch(dispatch_cid) {
      Ok(_) => transfer.begin_staging()
      Err(issue) => Err(issue)
    }
    if result is Err(issue) {
      self.retain_primary(CommandBusinessSource(issue))
    }
    result
  })
  if staged is Err(_) {
    self.retain_saved_file_store_unknown(continuation, row, dispatch)
    stop("LocalOriginalEffectTargetFailed")
  }
  let copied = transfer.copy_from_original_store(() => {
    self.journal_read_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None &&
    !business.active &&
    work.file_store_row is Some(actual) &&
    physical_equal(actual, row) &&
    row.dispatch_custody is FileStoreDispositionPending(original) &&
    physical_equal(original, dispatch)
  })
  if copied is Err(issue) {
    self.retain_primary(CommandBusinessSource(issue))
    self.retain_saved_file_store_unknown(continuation, row, dispatch)
    stop("LocalOriginalEffectTargetFailed")
  }
  let authorization = self.require_saved_file_store_write(
    capture, continuation, selected_member,
  )
  self.require_saved_file_store_row_fence(continuation, dispatch)
  let published = self.with_business_request(capture, () => {
    let result = match transfer.finish_staging() {
      Ok(_) => transfer.publish()
      Err(issue) => Err(issue)
    }
    if result is Err(issue) {
      self.retain_primary(CommandBusinessSource(issue))
    }
    result
  })
  if published is Err(_) {
    self.retain_saved_file_store_unknown(continuation, row, dispatch)
    stop("LocalOriginalEffectTargetFailed")
  }
  (locator, key, basis, dispatch, authorization)
}

///|
// A row is disposable only after its exact observed ACK is retained, each
// child returns physically, and the original entered ledger is settled.
fn LocalCommandPreparationOriginal::apply_prepared_saved_file_store_row(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  work : LocalNativeSavedEffectFileWork,
  selected_member : LocalProjectFileSavedStoreMember,
  ordinal : Int,
  max_response_bytes : Int,
) -> Unit raise ClientStop {
  let (locator, key, basis, dispatch, authorization) = self.send_prepared_saved_file_store_row(
    capture, continuation, work, selected_member, ordinal, max_response_bytes,
  )
  guard work.file_store_row is Some(row) &&
    row.dispatch_custody is FileStoreDispositionPending(actual) &&
    physical_equal(dispatch, actual) &&
    row.selected is Some(target) &&
    row.content is Some(content) &&
    row.transfer is Some(transfer) else {
    stop("LocalOriginalEffectTargetUnavailable")
  }
  let (receipt, head) = self.with_saved_effect_journal(() => {
    let terminal = continuation
      .record_file_store_row_receipt_in_original_read(
        dispatch,
        authorization,
        selected_member.member_index,
        ordinal,
        locator,
        key,
        selected_member.installation.declaration,
        selected_member.installation.binding_cid,
        target,
        content.original,
        transfer,
      )
      .map_err(issue => CommandSavedFileResume(issue))
      |> command_preparation_result
    row.dispatch_custody = FileStoreDispositionRetained
    terminal
  })
  self.with_business_request(capture, () => {
    command_preparation_result(row.close_destination_in_entered_scope())
  })
  command_preparation_result(row.close_content_in_original_store())
  self.with_business_request(capture, () => {
    if row.capacity is Some(capacity) {
      let ledger = work.ledger.unwrap()
      command_preparation_result(
        @initial_resources.settle_capacity(ledger, capacity).map_err(issue => {
          CommandSavedFileResource(issue)
        }),
      )
      row.capacity = None
    }
    work.file_store_row = None
  })
  work.receipts.push({
    member_index: selected_member.member_index,
    ordinal,
    locator,
    key,
    basis,
    head,
    receipt,
  })
}

///|
fn LocalCommandPreparationOriginal::apply_saved_file_store(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  continuation : @local_host.NativeLocalEffectResumeOriginal,
  approval : LocalProjectFileSavedStoreApproval,
) -> Unit raise ClientStop {
  native_timing_begin(36)
  defer native_timing_end(36)
  let (placement, capacity) = match
    (
      @local_host.native_saved_effect_constructor_placement(0L, 64L),
      saved_effect_file_application_capacity(
        approval.rows,
        @execution.execution_capacity(0L, 0L).unwrap(),
        0L,
      ),
    ) {
    (Some(raw), Some(capacity)) => (raw, capacity)
    _ => stop("LocalOriginalEffectCapacityUnavailable")
  }
  command_preparation_result(
    self.prepare_saved_effect_capacity(capture, capacity),
  )
  let work = self.begin_saved_effect_file_application(
    capture, continuation, capacity, placement,
  )
  let row_base = work.capacity
  let response_bytes = Int::min(
    approval.original.publication_limits().max_wire_bytes,
    @local_host.native_client_effect_storage_limits().response_bytes,
  )
  for selected_member in approval.members {
    self.require_saved_file_store_write(capture, continuation, selected_member)
    |> ignore
  }
  for selected_member in approval.members {
    for ordinal in 0..<selected_member.requests.length() {
      self.require_saved_file_store_write(
        capture, continuation, selected_member,
      )
      |> ignore
      self.prepare_saved_file_store_row(
        capture,
        work,
        approval.source,
        selected_member,
        ordinal,
        row_base,
      )
      self.apply_prepared_saved_file_store_row(
        capture, continuation, work, selected_member, ordinal, response_bytes,
      )
    }
  }
}
