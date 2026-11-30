///|
/// One read operation's original metadata and input loans, never an executable
/// Run, grant or process cache. Partial validation remains attached to the same
/// output until explicit close; the physical Host owns its snapshot/FD duties.
priv struct StoredSavedResultRead {
  snapshot : @host.ClientSavedSubmissionSnapshot
  journal_capacity : @resources.CapacityReservation?
  mut source_run_point : @host.ClientJournalReadPoint?
  mut source_index_point : @host.ClientJournalReadPoint?
  mut source_deletion_point : @host.ClientJournalReadPoint?
  publication_binding : String
  request : @local_run.LocalSavedReadRequest
  fences : Array[(String, String, Int64, Bytes)]
  policy_capacity : Ref[@resources.CapacityReservation?]
  mut selection_capacity : @resources.CapacityReservation?
  mut metadata_transfer_capacity : @resources.CapacityReservation?
  mut result_ordinal : Int
  mut binding_ordinal : Int
  mut expires_at : Int64
  mut selection : @publication.LocalSDKResultReadSelection?
  mut finite : @host.ClientLocalRunPolicyOriginal?
  mut planning : @local_run.LocalSavedReadPlan?
  mut descriptor : Int?
  mut reader_payload : Int?
}

///|
fn saved_result_read_current(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  result_name : String,
) -> Result[Unit, Int] {
  match submission_lookup_current(value, record, configuration) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  let tuple : @authorization.AccessTuple = {
    principal: configuration.tuple.principal,
    connection: configuration.tuple.connection,
    resource: "result/" + result_name,
    operation: "read",
  }
  guard configuration.sdk is Some(sdk) else { return Err(-32) }
  let installed_original_result = @publication.local_sdk_result_read_selection_uses_installed_result_authority(
    sdk.read,
  )
  if @authorization.local_result_read_authority_resource(
      configuration.account,
      tuple,
      installed_original_result,
    )
    is Some(_) {
    Ok(())
  } else {
    Err(-32)
  }
}

///|
fn saved_read_request_object(cursor : @decode.Cursor) -> Result[@decode.ObjectView, Int] {
  @decode.closed_object(cursor, [
    "namespaceId", "authorityScopeCid", "runDefinitionCid", "resultName", "format",
    "attemptId", "operation",
  ]).map_err(_ => -31)
}

///|
fn saved_read_operation_input(object : @decode.ObjectView) -> Result[
  @local_run.LocalSavedReadRequest,
  Int,
] {
  guard required_text(object, "resultName") is Some(result_name) &&
    !result_name.is_empty() &&
    required_text(object, "format") is Some(format) &&
    required_text(object, "attemptId") is Some(attempt_id) else {
    return Err(-31)
  }
  let operation : @local_run.LocalSavedReadOperation = match required_text(object, "operation") {
    Some("read") => ReadResult
    Some("delivery-attempt") => ObserveDeliveryAttempt
    _ => return Err(-31)
  }
  Ok({ operation, result_name, format, attempt_id, })
}

///|
fn begin_saved_result_read(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  operation : @local_run.LocalSavedReadOperation,
) -> Result[SavedJournalReadPhase, Int] {
  guard saved_result_projection_kind(record.kind) &&
    record.saved_result is None &&
    configuration.sdk is Some(sdk) &&
    configuration.host_current is Some(current_handle) &&
    value.host_currents.get(current_handle) is Some(current) &&
    record.borrow is Ok(borrow) &&
    input_cursor(value, borrow.slot) is Some(cursor) &&
    saved_read_request_object(cursor) is Ok(object) &&
    saved_read_operation_input(object) is Ok(request) &&
    request.operation == operation else {
    return Err(-31)
  }
  let result_name = request.result_name
  let permission = () => {
    saved_result_read_current(value, record, configuration, result_name)
  }
  let grouped = record.kind == INCREMENTAL_SAVED_RESULT_KIND
  let eligible = grouped && configuration.mock_project is None
  let original : Ref[StoredSavedResultRead?] = Ref(None)
  let initial_phase = match
    open_saved_journal_read_phase(
      value,
      record,
      configuration,
      permission,
      eligible,
      grouped_points=grouped,
      retained_result=Some(original),
    ) {
    Ok(phase) => phase
    Err(code) => return Err(code)
  }
  let check = initial_phase.check
  let effect_fences = []
  let attachment = if initial_phase.closed_points &&
    configuration.mock_project is None {
    select_saved_attachment(value, record, configuration, current, object)
  } else {
    None
  }
  if attachment is None &&
    retire_saved_attachment(value.root, current) is Err(_) {
    return Err(-4)
  }
  let snapshot = if attachment is Some((_, original)) {
    if physical_journal_schema(current.physical) != 1 {
      return Err(-41)
    }
    match initial_phase.finish.unwrap_or(check)() {
      Ok(_) => original
      Err(code) => return Err(code)
    }
  } else {
    match
      observe_submission_lookup(
        value,
        record,
        configuration,
        read_phase=Some(initial_phase),
        effect_read_fences=Some(effect_fences),
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Err(-42)
      Err(code) => return Err(code)
    }
  }
  guard @host.client_saved_submission_run_row(snapshot) is Some(row) else {
    return Err(-42)
  }
  let submitted = @host.client_saved_submission_record(snapshot)
  let run_original = match
    @host.inspect_client_saved_run_original(
      submitted.reference,
      row,
      -42,
      invalid_observation=Some(-32),
    ) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  let (run, _, _) = @host.client_saved_run_originals(run_original)
  guard run.publication_binding is Some(publication_binding) &&
    publication_binding ==
    @host.client_local_publication_store_binding(sdk.publication_store) else {
    return Err(-32)
  }
  let effect = if run.effect_material_originals is Some(_) {
    // No generic proof-less path for an Effectful Run.
    guard !effect_fences.is_empty() &&
      @host.client_completed_effect_file_preview(row, run) is Some(preview) else {
      return Err(-32)
    }
    Some(preview)
  } else {
    None
  }
  let retained : StoredSavedResultRead = {
    snapshot,
    journal_capacity: attachment.map(pair => pair.0.capacity),
    source_run_point: None,
    source_index_point: None,
    source_deletion_point: None,
    publication_binding,
    request,
    fences: effect_fences,
    policy_capacity: Ref(None),
    selection_capacity: None,
    metadata_transfer_capacity: None,
    result_ordinal: -1,
    binding_ordinal: -1,
    expires_at: -1L,
    selection: None,
    finite: None,
    planning: None,
    descriptor: None,
    reader_payload: None,
  }
  // The lookup and contract reads share the same physical observation. This
  // local handoff binds the one newly constructed holder to that Read.
  guard record.saved_result is None else { return Err(-32) }
  if attachment is Some((held, _)) {
    guard current.saved_attachment is Some(active) &&
      physical_equal(held, active) else {
      return Err(-32)
    }
    current.saved_attachment = None
  }
  record.saved_result = Some(retained)
  original.val = record.saved_result
  let is_task = run.task_materials_cid is Some(_) &&
    @host.client_saved_submission_task_materials_original(snapshot) is Some(_) &&
    run.effect_material_originals is None
  let can_select_file_policy = run.publication_policy_originals is Some(_) &&
    (
      (
        (is_task || effect is Some(_)) &&
        sdk_mock_file_read_selection_needed(configuration, sdk)
      ) ||
      (
        is_task &&
        sdk_local_model_file_read_selection_needed(configuration, sdk)
      )
    )
  fn select_alternate(read_cid : String) -> Result[Unit, Int] {
    guard sdk_accepted_file_read_selection_capacity(sdk)
      is Some((held, scratch)) &&
      @execution.checked_preparation_add_product(held, scratch, 1L)
      is Some(peak) else {
      return Err(-4)
    }
    let capacity = match @resources.reserve_capacity(value.root, held, peak) {
      Ok(capacity) => capacity
      Err(_) => return Err(-4)
    }
    retained.selection_capacity = Some(capacity)
    let selected = match
      check().bind(_ => {
        issue_sdk_accepted_file_read_selection(configuration, sdk)
      }) {
      Ok(selected) => selected
      Err(code) => return Err(code)
    }
    if @resources.shrink_capacity_reservation(value.root, capacity, held, 0L)
      is Err(_) {
      return Err(-4)
    }
    guard @publication.local_sdk_result_read_selection_cid(selected) == read_cid else {
      return Err(-32)
    }
    retained.selection = Some(selected)
    Ok(())
  }
  let alternate_issue : Ref[Int?] = Ref(None)
  let admit_alternate = if can_select_file_policy {
    Some(read_cid => {
      match select_alternate(read_cid) {
        Ok(_) => true
        Err(code) => {
          alternate_issue.val = Some(code)
          false
        }
      }
    })
  } else {
    None
  }
  // Match the retained finite body against the allowed selections in one
  // admission. Its exact CID chooses the mode, never the outcome of a read.
  let finite = match
    @host.admit_client_saved_run_original_policy(
      run_original.policy_evidence(),
      sdk.profile,
      sdk.adoption_cid,
      @publication.local_sdk_result_read_selection_cid(sdk.read),
      admit_alternate_read_selection=admit_alternate,
    ) {
    Ok(value) => value
    Err(_) => return Err(alternate_issue.val.unwrap_or(-32))
  }
  match check() {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  retained.finite = Some(finite)
  retained.selection = Some(retained.selection.unwrap_or(sdk.read))
  let retain = (table, key, row : @host.ClientJournalPhysicalRow?) => {
    match row {
      None => Ok(None)
      Some(row) => {
        if row.key != key {
          return Err(-41)
        }
        if retained.fences
          .iter()
          .find_first(item => item.0 == table && item.1 == key)
          is Some(held) {
          if held.2 != row.revision || held.3 != row.body {
            return Err(-32)
          }
        } else {
          retained.fences.push((table, key, row.revision, row.body))
        }
        Ok(Some(row.body))
      }
    }
  }
  let phase = if initial_phase.closed_points {
    initial_phase
  } else {
    match
      open_saved_journal_read_phase(
        value, record, configuration, permission, eligible,
      ) {
      Ok(phase) => phase
      Err(code) => return Err(code)
    }
  }
  let check = phase.check
  let deletion = match
    observe_saved_delivery_availability(retained, configuration, current, check) {
    Ok(point) => point
    Err(code) => return Err(code)
  }
  if grouped {
    // The physical response and its row copies coexist. Fund both before
    // borrowing the closed Reader for this publication dependency phase.
    match @resources.reserve_capacity(value.root, 0L, 2L * 524288L + 24576L) {
      Ok(capacity) => retained.metadata_transfer_capacity = Some(capacity)
      Err(_) => return Err(-4)
    }
  }
  let read = (table, key) => {
    let observed = if grouped &&
      phase.closed_points &&
      current.publication_read is Some(_) {
      check()
      .bind(_ => {
        read_saved_publication_point(current.publication_ticket, table, key)
      })
      .bind(row => check().map(_ => row))
    } else {
      physical_journal_row(current.publication_ticket, check, 1, table, key)
    }
    observed.bind(row => retain(table, key, row))
  }
  let read_group = if grouped && phase.closed_points {
    Some(keys => {
      match check() {
        Err(code) => return Err(code)
        Ok(_) => ()
      }
      read_saved_publication_group(current.publication_ticket, keys).map(rows => {
        rows.mapi((ordinal, row) => {
          row.bind(row => retain("publication_contract", keys[ordinal], row))
        })
      })
    })
  } else {
    None
  }
  let definition = @publication.publication_contract_identity(run.definition)
  let loaded = match effect {
    Some(preview) =>
      @publication.read_stored_effect_publication(
        configuration.run_namespace,
        configuration.authority_scope_cid,
        definition,
        read,
        check,
        256,
        8388608,
        262144,
        65536,
        64,
        131072,
        preview,
        read_group~,
      )
    None =>
      @publication.read_stored_effect_free_publication(
        configuration.run_namespace,
        configuration.authority_scope_cid,
        definition,
        read,
        check,
        256,
        8388608,
        262144,
        65536,
        64,
        131072,
        read_group~,
      )
  }
  let finished = match (loaded, phase.finish) {
    (Ok(_), Some(finish)) => finish()
    _ => Ok(())
  }
  if retained.metadata_transfer_capacity is Some(capacity) {
    if @resources.settle_capacity(value.root, capacity) is Ok(_) {
      retained.metadata_transfer_capacity = None
    } else if loaded is Ok(_) {
      return Err(-4)
    }
  }
  match finished {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  let owner = match loaded {
    Ok(Some(value)) => value
    Ok(None) => return Err(-42)
    Err(Read(code)) => return Err(code)
    Err(_) => return Err(-31)
  }
  if saved_result_source_coordinates(retained)
    is Some((run_row, table, key, revision, body)) {
    retained.source_run_point = retain_saved_source_point(
      current.installed_read,
      "client_runs",
      run_row,
    )
    retained.source_index_point = retain_saved_source_point(
      current.publication_read,
      table,
      { key, revision, body, },
    )
  }
  retained.source_deletion_point = deletion
  retained.planning = Some(@local_run.local_saved_read_plan(owner, request))
  Ok(phase)
}

///|
// The original decoder remains responsible for classifying a changed Run.
fn observe_changed_saved_run(
  physical : Int,
  original : @host.ClientJournalPhysicalRow,
  check : () -> Result[Unit, Int],
) -> Result[Unit, Int] {
  match
    physical_journal_row(
      physical,
      check,
      1,
      "client_runs",
      original.key,
      maximum_body_length=Some(262144),
    ) {
    Ok(Some(row)) if row.key == original.key &&
      row.revision == original.revision &&
      row.body == original.body => Ok(())
    Ok(Some(row)) if row.key == original.key =>
      submission_run_row_original_with_identity(row, None).bind(_ => Err(-32))
    Ok(_) => Err(-32)
    Err(code) => Err(code)
  }
}

///|
// A planning turn consumes only the contracts already admitted in the
// original Read. It has no current supplier and cannot produce coordinates.
fn advance_saved_result_read(plan : @local_run.LocalSavedReadPlan) -> Int {
  match plan.advance() {
    Ok(true) => 2
    Ok(false) => 1
    Err(@local_run.InactiveSavedRead) => -33
    Err(@local_run.ExhaustedSavedRead) => -34
    Err(@local_run.InvalidSavedRead) => -31
  }
}

///|
fn finish_saved_result_read(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  current_check : () -> Result[Unit, Int],
) -> Result[@local_run.LocalSDKReadSource, Int] {
  guard record.saved_result is Some(retained) &&
    retained.planning is Some(plan) &&
    plan.context() is Some((owner, view)) &&
    retained.finite is Some(finite) &&
    retained.selection is Some(selection) &&
    configuration.sdk is Some(sdk) else {
    return Err(-33)
  }
  guard plan.publication_request() is Some((request, request_cid)) else {
    return Err(-31)
  }
  guard configuration.host_current is Some(current_handle) &&
    value.host_currents.get(current_handle) is Some(current) &&
    current.installation_handle is Some(installation_handle) &&
    current.publication_physical is Some(physical) &&
    current.publication_authority_cid is Some(authority) &&
    value.original_metadata.get(installation_handle)
    is Some(
      {
        produced: true,
        output_closed: false,
        installation: Some(installation),
        ..
      }
    ) &&
    @host.client_local_publication_store_matches_run(
      sdk.publication_store,
      installation.original,
      request,
      request_cid,
      retained.publication_binding,
      authority,
      physical,
    ) else {
    return Err(-32)
  }
  let snapshot = retained.snapshot
  let result_name = retained.request.result_name
  guard configuration.source_free_result_policy is Some(source_policy) else {
    return Err(-32)
  }
  let (source, held) = match
    @local_run.prepare_local_saved_read_source_with_budget(
      value.root,
      retained.policy_capacity,
      selection,
      current_check,
      fund => {
        @local_run.prepare_local_saved_sdk_read_source(
          snapshot,
          finite,
          source_policy,
          configuration.account,
          configuration.tuple.principal,
          configuration.tuple.connection,
          sdk.adoption_cid,
          owner,
          view,
          selection~,
          fund_accepted_policy=fund,
        )
      },
      capacity_issue=-4,
      inactive_issue=-33,
      invalid_issue=-32,
    ) {
    Ok(prepared) => prepared
    Err(code) => return Err(code)
  }
  if retained.policy_capacity.val is Some(capacity) &&
    @resources.shrink_capacity_reservation(value.root, capacity, held, 0L)
    is Err(_) {
    return Err(-4)
  }
  let (result_ordinal, binding_ordinal, expires_at) = match
    plan.original_payload_route(
      source,
      configuration.account,
      finite,
      result_name,
      sdk.store_authority_cid,
    ) {
    Ok(route) => route
    Err(@local_run.InvalidReadRouteChain) => return Err(-31)
    Err(@local_run.ChangedReadRoute) => return Err(-32)
    Err(@local_run.ExhaustedReadRoute) => return Err(-34)
  }
  match current_check() {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  retained.result_ordinal = result_ordinal
  retained.binding_ordinal = binding_ordinal
  retained.expires_at = expires_at
  record.produced = true
  Ok(source)
}

///|
// A delivery lookup finishes its source without opening a file.
fn finish_saved_delivery_observation(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
) -> Int {
  if value.closing || value.runtime_closing || record.output_closed {
    return -5
  }
  guard record.saved_result is Some(retained) && retained.planning is Some(plan) else {
    return -33
  }
  if !plan.awaits_current() {
    return advance_saved_result_read(plan)
  }
  match
    plan.confirm_current(
      () => {
        observe_saved_result_source_points(
          value, record, configuration, retained, false,
        ).bind(_ => {
          finish_saved_result_read(value, record, configuration, () => {
            saved_result_read_current(
              value,
              record,
              configuration,
              retained.request.result_name,
            )
          })
        })
      },
      -33,
    ) {
    Err(code) => code
    Ok(_) => 0
  }
}

///|
/// Advance the same public Saved Read. A zero current handle permits only
/// planning from original data already captured. Physical entry completes
/// the next source step and keeps the descriptor as a child of this Read.
pub fn advance_saved_read_operation(
  nonce : Int64,
  handle : Int,
  current : Int,
  descriptor_ticket : Int,
  descriptor_copy_bytes : Int64,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.submissions.get(handle) is Some(parent) &&
    parent.kind == INCREMENTAL_SAVED_RESULT_KIND &&
    value.run_configurations.get(parent.configuration) is Some(configuration) else {
    return -2L
  }
  if value.closing || value.runtime_closing || parent.output_closed {
    return -5L
  }
  if current == 0 {
    guard descriptor_ticket == 0 &&
      descriptor_copy_bytes == 0L &&
      parent.invoked &&
      parent.saved_result is Some(saved) &&
      !parent.produced &&
      saved.planning is Some(plan) else {
      return -33L
    }
    if configuration_host_current(value, configuration)
      is Some({ installed_read: Some(_), .. }) ||
      configuration_host_current(value, configuration)
      is Some({ publication_read: Some(_), .. }) {
      return -33L
    }
    if plan.awaits_current() {
      return 2L
    }
    return advance_saved_result_read(plan).to_int64()
  }
  guard configuration.host_current == Some(current) &&
    value.host_currents.get(current) is Some(reader) &&
    descriptor_ticket >= 0 &&
    (descriptor_ticket != 0 || descriptor_copy_bytes == 0L) else {
    return -2L
  }
  let operation : @local_run.LocalSavedReadOperation =
    if descriptor_ticket == 0 { ObserveDeliveryAttempt } else { ReadResult }
  let initial_phase = if !parent.invoked {
    parent.invoked = true
    let phase = match begin_saved_result_read(value, parent, configuration, operation) {
      Err(code) => return code.to_int64()
      Ok(phase) => phase
    }
    guard parent.saved_result is Some(saved) && saved.planning is Some(plan) else {
      return -33L
    }
    let progress = if reader.installed_read is Some(_) { advance_saved_result_read(plan) } else { 1 }
    if progress != 2 {
      return progress.to_int64()
    }
    Some(phase)
  } else {
    None
  }
  guard parent.saved_result is Some(saved) &&
    saved.request.operation == operation &&
    !parent.produced else {
    return -33L
  }
  if descriptor_ticket == 0 {
    return finish_saved_delivery_observation(value, parent, configuration).to_int64()
  }
  guard saved_result_export_parent(value, handle, awaiting_descriptor=true)
    is Some((original, saved)) &&
    physical_equal(original, parent) &&
    saved.planning is Some(plan) &&
    plan.awaits_current() &&
    saved.descriptor is None else {
    return -33L
  }
  let child = reserve_original_payload_record(
    value,
    handle,
    SavedResult(parent, saved),
    descriptor_ticket,
    descriptor_copy_bytes,
  )
  if child <= 0 {
    return child.to_int64()
  }
  saved.descriptor = Some(child)
  guard value.payload_records.get(child) is Some(record) else { return -33L }
  read_saved_payload_descriptor(value, record, child, parent, saved, reader, initial_phase)
}

///|
fn reobserve_saved_result_read(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
  retained : StoredSavedResultRead,
) -> Result[Unit, Int] {
  guard configuration.host_current is Some(current_handle) &&
    value.host_currents.get(current_handle) is Some(current) else {
    return Err(-32)
  }
  let phase = match
    open_saved_journal_read_phase(
      value,
      record,
      configuration,
      () => {
        saved_result_read_current(
          value,
          record,
          configuration,
          retained.request.result_name,
        )
      },
      record.kind == INCREMENTAL_SAVED_RESULT_KIND,
    ) {
    Ok(phase) => phase
    Err(code) => return Err(code)
  }
  let check = phase.check
  let deletion = match
    observe_saved_delivery_availability(retained, configuration, current, check) {
    Ok(point) => point
    Err(code) => return Err(code)
  }
  let catalog_status = physical_journal_schema(current.physical)
  let read = (table, key) => {
    physical_journal_row(current.physical, check, 1, table, key)
  }
  let scan = (table, cursor) => {
    physical_journal_row(current.physical, check, 0, table, cursor)
  }
  let rebound = rebind_saved_result_originals(
    retained,
    catalog_status,
    scan,
    read,
    read_fence=Some((table, key) => {
      let ticket = if table == "public_index" || table == "publication_contract" {
        current.publication_ticket
      } else {
        current.physical
      }
      physical_journal_row(ticket, check, 1, table, key)
    }),
    match_group=if phase.finish is Some(_) {
      Some(index => {
        match_saved_publication_group(
          value,
          retained,
          index,
          current.publication_ticket,
          check,
        )
      })
    } else {
      None
    },
    target_cancellation=configuration.sdk is Some(_),
  )
  let finished = match phase.finish {
    Some(finish) => rebound.bind(_ => finish())
    None => rebound
  }
  finished.map(_ => retained.source_deletion_point = deletion)
}

///|
fn match_saved_publication_group(
  value : Instance,
  retained : StoredSavedResultRead,
  start : Int,
  ticket : Int,
  current : () -> Result[Unit, Int],
) -> Result[Int, Int] {
  let mut end = start
  let mut size = 0
  while end < retained.fences.length() && end - start < 16 {
    let (table, key, revision, body) = retained.fences[end]
    let header = 24 + "publication_contract".length() + 71
    if table != "publication_contract" ||
      key.length() != 71 ||
      revision < 0L ||
      body.length() > 16384 - size - header {
      break
    }
    size += header + body.length()
    end += 1
  }
  if end - start < 2 {
    return Ok(0)
  }
  match current() {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  // The typed row/key descriptors may coexist with the bounded request copy.
  // Keep the reservation on the original until the synchronous call returns.
  with_saved_metadata_transfer(value, retained, size, () => {
    let rows : Array[@host.ClientJournalPhysicalExactRow] = []
    for index in start..<end {
      let (table, key, revision, body) = retained.fences[index]
      rows.push({ namespace_name: table, row: { key, revision, body, }, })
    }
    match journal_match_exact_rows(ticket, rows) {
      Ok(true) => current().map(_ => rows.length())
      Ok(false) => Err(-32)
      Err(code) => Err(code)
    }
  })
}

///|
fn[T] with_saved_metadata_transfer(
  value : Instance,
  retained : StoredSavedResultRead,
  bytes : Int,
  inspect : () -> Result[T, Int],
) -> Result[T, Int] {
  guard retained.metadata_transfer_capacity is None else { return Err(-41) }
  let capacity = match
    @resources.reserve_capacity(value.root, 0L, 2L * bytes.to_int64() + 4096L) {
    Ok(capacity) => capacity
    Err(_) => return Err(-4)
  }
  retained.metadata_transfer_capacity = Some(capacity)
  let outcome = inspect()
  if @resources.settle_capacity(value.root, capacity) is Ok(_) {
    retained.metadata_transfer_capacity = None
  } else if outcome is Ok(_) {
    return Err(-4)
  }
  outcome
}

///|
fn rebind_saved_result_originals(
  retained : StoredSavedResultRead,
  catalog_status : Int,
  scan : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
  read_fence? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
  read_identity? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
  read_task_slots? : (
    (String, Int) -> Result[@host.ClientJournalPhysicalRow?, Int],
    Int,
  )? = None,
  census_ticket? : Int = 0,
  match_group? : ((Int) -> Result[Int, Int])? = None,
  census_current? : (Int) -> Int64 = _ => -41L,
  target_cancellation? : Bool = false,
  reuse_proven_task_material? : Bool = false,
  reuse_proven_fence_rows? : Bool = false,
) -> Result[Unit, Int] {
  if catalog_status != 1 {
    return Err(-41)
  }
  // The same initial admission proved the selected Run, policy and binding.
  // Rebind that exact snapshot before any original work is allowed to extend.
  let prove_reader = () => {
    if census_ticket <= 0 {
      return Ok(false)
    }
    match census_current(census_ticket) {
      0L => Ok(false)
      1L => Ok(true)
      _ => Err(-41)
    }
  }
  let mut same_material_reader = false
  let prove_task_material = if reuse_proven_task_material && census_ticket > 0 {
    Some(() => {
      match prove_reader() {
        Ok(same) => {
          same_material_reader = same
          Ok(same)
        }
        Err(code) => Err(code)
      }
    })
  } else {
    None
  }
  match
    @host.reobserve_client_saved_submission_original(
      retained.snapshot,
      read_identity.unwrap_or(read),
      read_task_slots~,
      prove_task_material~,
    ) {
    Err(code) => return Err(code)
    Ok(None) => return Err(-32)
    Ok(Some(_)) => ()
  }
  // The caller has already checked cancellation in this exact export.
  // Only the original physical Owner can prove uninterrupted readership.
  // A positive material proof is followed only by the return of the same
  // original from Common, with no physical callback between the checks.
  let same = if same_material_reader {
    true
  } else {
    match prove_reader() {
      Ok(same) => same
      Err(code) => return Err(code)
    }
  }
  if !same {
    let audit = () => {
      @host.inspect_client_cancellation_journal_inventory_with_run_identity(
        1024,
        scan,
        read,
        (row, identity) => {
          submission_run_row_original_with_identity(row, identity).map(record => {
            request: record.request,
            definition: record.definition,
            cancellation_head: record.cancellation_head,
          })
        },
        -31,
      ).map(_ => ())
    }
    match
      confirm_submission_cancellation(
        Some(retained.snapshot),
        read,
        audit,
        target_cancellation,
      ) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
  }
  // This use is limited to callbacks of an export that already checked the
  // exact fence rows above its first borrow. An effect ends the proof.
  if same && reuse_proven_fence_rows {
    return Ok(())
  }
  // Cancellation was already checked above, including the original full check
  // when no prior census was available. The physical import separately admits
  // only its own uninterrupted read-only transaction before comparing bodies.
  let mut grouped = true
  let mut index = 0
  while index < retained.fences.length() {
    if grouped &&
      retained.fences[index].0 == "publication_contract" &&
      match_group is Some(compare) {
      match compare(index) {
        Err(code) => return Err(code)
        Ok(count) if count > 0 => {
          index += count
          continue
        }
        _ => grouped = false
      }
    }
    let (table, key, revision, body) = retained.fences[index]
    index += 1
    match read_fence.unwrap_or(read)(table, key) {
      Ok(Some(row)) if row.key == key &&
        row.revision == revision &&
        row.body == body => ()
      Err(code) => return Err(code)
      _ => return Err(-32)
    }
  }
  Ok(())
}

///|
// The retained graph supplies immutable Result material. Normal delivery
// observes only the selected Run and index before using it again.
fn validate_saved_delivery_source(
  value : Instance,
  parent : StoredSubmissionProjection,
  current : StoredRunConfiguration,
  retained : StoredSavedResultRead,
  closed_read_phase? : Bool = false,
) -> Result[Bool, Int] {
  guard retained.planning is Some(plan) && plan.is_ready() else {
    return Err(-32)
  }
  observe_saved_result_source_points(
    value, parent, current, retained, closed_read_phase,
  )
}

///|
fn saved_result_source_coordinates(
  retained : StoredSavedResultRead,
) -> (@host.ClientJournalPhysicalRow, String, String, Int64, Bytes)? {
  guard @host.client_saved_submission_run_row(retained.snapshot) is Some(run) &&
    retained.fences.iter().find_first(row => row.0 == "public_index")
    is Some((table, key, revision, body)) else {
    return None
  }
  Some((run, table, key, revision, body))
}

///|
fn observe_saved_delivery_availability(
  retained : StoredSavedResultRead,
  configuration : StoredRunConfiguration,
  original : StoredHostCurrent,
  current : () -> Result[Unit, Int],
  predecessor? : InstalledJournalRead? = None,
) -> Result[@host.ClientJournalReadPoint?, Int] {
  guard @host.client_saved_submission_run_identity(retained.snapshot)
    is Some((_, definition)) &&
    @host.local_sdk_delivery_deletion_fence_for_saved(
      retained.snapshot,
      configuration.run_namespace,
      configuration.authority_scope_cid,
      @publication.publication_contract_identity(definition),
    )
    is Ok(fence) else {
    return Err(-32)
  }
  fence.require_available_with_original_read(
    (key, limit) => {
      physical_journal_row(
        original.publication_ticket, current, 1, key.namespace_name, key.key,
        maximum_body_length=Some(limit),
      )
    },
    current, -42, -32,
    active=original.publication_read,
    predecessor~,
    prior=retained.source_deletion_point,
  )
}

///|
// Metadata preparation also checks these points before returning coordinates.
fn observe_saved_result_source_points(
  value : Instance,
  parent : StoredSubmissionProjection,
  current : StoredRunConfiguration,
  retained : StoredSavedResultRead,
  closed_read_phase : Bool,
  publication_predecessor? : Ref[InstalledJournalRead?]? = None,
  borrow_delivery_source? : ((InstalledJournalRead?, InstalledJournalRead?) -> Bool)? = None,
  initial_phase? : SavedJournalReadPhase? = None,
) -> Result[Bool, Int] {
  guard current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(original) &&
    saved_result_source_coordinates(retained)
    is Some((run, table, key, revision, body)) else {
    return Err(-32)
  }
  let permission = () => {
    saved_result_read_current(value, parent, current, retained.request.result_name)
  }
  // A phase is only passed by the synchronous call that admitted the source.
  let entered = match initial_phase {
    Some(phase) if phase.closed_points && closed_read_phase &&
      publication_predecessor is None => permission().bind(_ => (phase.check)().map(_ => phase))
    _ => open_saved_journal_read_phase(
      value, parent, current, permission, closed_read_phase,
      grouped_points=closed_read_phase,
      lend_publication_predecessor=publication_predecessor is Some(_),
    )
  }
  let phase = match entered {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  // The outer Journal Read has its own mark even when the Publication
  // writer must observe real current facts around each physical step.
  let journal_read = if original.installed_read is Some(_) {
    original.installed_read
  } else {
    original.journal_data_read
  }
  let deletion = match
    observe_saved_delivery_availability(
      retained, current, original, phase.check,
      predecessor=phase.publication_predecessor,
    ) {
    Ok(point) => point
    Err(code) => return Err(code)
  }
  if borrow_delivery_source is Some(borrow) &&
    phase.closed_points &&
    phase.publication_predecessor is Some(_) &&
    borrow(journal_read, phase.publication_predecessor) {
    // The matching source covers the already-observed points in this Write.
    return phase.finish.unwrap_or(phase.check)().map(_ => {
      retained.source_deletion_point = deletion
      true
    })
  }
  let observed_run = match
    observe_saved_source_point(
      journal_read,
      retained.source_run_point,
      "client_runs",
      run,
      262144L,
      phase.check,
      () => observe_changed_saved_run(original.physical, run, phase.check),
    ) {
    Ok(point) => point
    Err(code) => return Err(code)
  }
  let index : @host.ClientJournalPhysicalRow = { key, revision, body, }
  let observed_index = match
    observe_saved_source_point(
      match original.publication_read {
        Some(read) => Some(read)
        None => phase.publication_predecessor
      },
      retained.source_index_point,
      table,
      index,
      71L,
      phase.check,
      () => {
        if phase.closed_points && original.publication_read is Some(_) &&
          table == @publication.PUBLICATION_STORE_INDEX_NAMESPACE &&
          body.length() == @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES {
          let size = 24 + @utf8.encode(table).length() +
            @utf8.encode(key).length() + body.length()
          return (phase.check)().bind(_ => {
            with_saved_metadata_transfer(value, retained, size, () => {
              match journal_match_exact_rows(original.publication_ticket, [
                  { namespace_name: table, row: index, },
                ]) {
                Ok(true) => (phase.check)()
                Ok(false) => Err(-32)
                Err(code) => Err(code)
              }
            })
          })
        }
        match
          physical_journal_row(
            original.publication_ticket,
            phase.check,
            1,
            table,
            key,
          ) {
          Ok(Some(row)) if row.key == key &&
            row.revision == revision &&
            row.body == body => Ok(())
          Ok(_) => Err(-32)
          Err(code) => Err(code)
        }
      },
      retain=phase.publication_predecessor is None,
    ) {
    Ok(point) => point
    Err(code) => return Err(code)
  }
  phase.finish.unwrap_or(phase.check)().map(_ => {
    retained.source_run_point = observed_run
    retained.source_index_point = observed_index
    retained.source_deletion_point = deletion
    if publication_predecessor is Some(out) {
      out.val = phase.publication_predecessor
    }
    phase.closed_points
  })
}

///|
/// The read operation already owns both exact bodies. Each scoped fact
/// records only the immutable original from its own physical database.
fn observe_saved_source_point(
  entered : InstalledJournalRead?,
  retained : @host.ClientJournalReadPoint?,
  table : String,
  original : @host.ClientJournalPhysicalRow,
  limit : Int64,
  check : () -> Result[Unit, Int],
  observe : () -> Result[Unit, Int],
  retain? : Bool = true,
) -> Result[@host.ClientJournalReadPoint?, Int] {
  let key : @host.ClientJournalPhysicalKey = {
    namespace_name: table,
    key: original.key,
  }
  if entered is Some((reader, stamp, returned)) && retained is Some(point) {
    match
      point.lookup(stamp, reader, returned, key, extent => {
        if extent <= limit {
          Ok(())
        } else {
          Err(-41)
        }
      }) {
      Err(code) => return Err(code)
      Ok(@host.PointObserved(Some(row))) if row.revision == original.revision &&
        physical_equal(row.body, original.body) =>
        return check().map(_ => {
          if retain {
            retain_saved_source_point(entered, table, original)
          } else {
            retained
          }
        })
      Ok(_) => ()
    }
  }
  observe().map(_ => {
    if retain {
      retain_saved_source_point(entered, table, original)
    } else {
      None
    }
  })
}

///|
fn retain_saved_source_point(
  entered : InstalledJournalRead?,
  table : String,
  row : @host.ClientJournalPhysicalRow,
) -> @host.ClientJournalReadPoint? {
  let observed : Result[@host.ClientJournalPhysicalRow?, Int] = Ok(Some(row))
  entered.bind(read => {
    let (reader, stamp, _) = read
    @host.retain_client_journal_read_point(
      stamp,
      reader,
      @host.ReadKey({ namespace_name: table, key: row.key, }),
      observed,
    )
  })
}

///|
fn validate_saved_result_read(
  value : Instance,
  record : StoredSubmissionProjection,
  configuration : StoredRunConfiguration,
) -> Result[Unit, Int] {
  guard record.saved_result is Some(retained) &&
    retained.planning is Some(plan) &&
    plan.is_ready() &&
    plan.context() is Some((owner, view)) else {
    return Err(-32)
  }
  match reobserve_saved_result_read(value, record, configuration, retained) {
    Err(code) => return Err(code)
    Ok(_) => ()
  }
  if owner.observed_result_read_materials(view, retained.request.result_name, 16)
    is Err(_) {
    return Err(-32)
  }
  saved_result_read_current(value, record, configuration, retained.request.result_name)
}

///|
fn close_saved_result_read(
  value : Instance,
  record : StoredSubmissionProjection,
) -> Int {
  guard record.saved_result is Some(retained) else { return 0 }
  if retained.planning is Some(plan) {
    if !plan.close() {
      return -9
    }
    retained.planning = None
  }
  if retained.policy_capacity.val is Some(capacity) {
    if @resources.settle_capacity(value.root, capacity) is Err(_) {
      return -4
    }
    retained.policy_capacity.val = None
  }
  retained.selection = None
  if retained.metadata_transfer_capacity is Some(capacity) {
    if @resources.settle_capacity(value.root, capacity) is Err(_) {
      return -4
    }
    retained.metadata_transfer_capacity = None
  }
  if retained.selection_capacity is Some(capacity) {
    if @resources.settle_capacity(value.root, capacity) is Err(_) {
      return -4
    }
    retained.selection_capacity = None
  }
  if retained.journal_capacity is Some(capacity) &&
    @resources.settle_capacity(value.root, capacity) is Err(_) {
    return -4
  }
  record.saved_result = None
  0
}
