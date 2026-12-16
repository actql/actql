///|
const NODE_EFFECT_CUSTODY_NAMESPACE : String = "effect_source_custody"

///|
// Revision 1 is physically reclaimed. Publication keeps the exact custody
// body, including cleanup_complete=false, without keeping the holding pending.
const NODE_EFFECT_CUSTODY_PUBLISHED : Int64 = 2L

///|
const NODE_EFFECT_CUSTODY_PAGE_SIZE : Int32 = 16

///|
/// A maintenance cursor over pending holdings only. Shared-material links
/// are checked only when the selected holding points to them.
pub struct ClientNodeEffectSourceRetirementPage {
  holdings : FixedArray[String]
  next : String?
}

///|
#export_name("clientReadNodeEffectSourceRetirementPage")
pub fn client_read_node_effect_source_retirement_page(
  journal : @node_journal.Journal,
  after : String,
) -> Result[ClientNodeEffectSourceRetirementPage, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("EffectCaptureCleanupPending")
  // The cursor can advance past an invalid key. It cannot select a holding.
  guard after == "" || @utf8.encode(after).length() == 71 else {
    return Err(unavailable)
  }
  journal
  .read((rows, _) => {
    let holdings = rows
      .record_reader()
      .pending_effect_holding_keys(after, NODE_EFFECT_CUSTODY_PAGE_SIZE)
    let next = if holdings.length() == NODE_EFFECT_CUSTODY_PAGE_SIZE {
      Some(holdings[NODE_EFFECT_CUSTODY_PAGE_SIZE - 1])
    } else {
      None
    }
    Ok({ holdings, next, })
  })
  .bind(result => result)
}

///|
#export_name("clientReadNodeEffectCaptureRetirementPage")
pub fn client_read_node_effect_capture_retirement_page(
  journal : @node_journal.Journal,
  after : String,
) -> Result[ClientNodeEffectSourceRetirementPage, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard after == "" || after.length() == node_effect_capture_key_bytes else {
    return Err(pending)
  }
  journal.read((rows, _) => {
    let keys = rows
      .record_reader()
      .keys_after(
        node_effect_capture_custody,
        after,
        NODE_EFFECT_CUSTODY_PAGE_SIZE,
        max_key_bytes=node_effect_capture_key_bytes,
      )
    {
      holdings: keys,
      next: if keys.length() == NODE_EFFECT_CUSTODY_PAGE_SIZE {
        Some(keys[NODE_EFFECT_CUSTODY_PAGE_SIZE - 1])
      } else {
        None
      },
    }
  })
}

///|
/// A zero delay means that no timer should be armed. A failed page keeps
/// its cursor and uses the longer delay before retrying on the active Host.
fn client_node_effect_retirement_delay_ms(
  stopped : Bool,
  source_pending : Bool,
  capture_pending : Bool,
  failed : Bool,
) -> Int32 {
  if stopped || !(source_pending || capture_pending) {
    0
  } else if failed {
    1000
  } else {
    1
  }
}

///|
struct ClientNodeEffectCaptureRetirement {
  run : NodeEffectSourceRetirementRun
  row : @publication_host.ClientJournalPhysicalRow
}

///|
pub(all) struct ClientNodeEffectCaptureRetirementSelection {
  original : ClientNodeEffectCaptureRetirement
  locator : ClientNodeEffectCaptureLocator
  definition : @publication.PublicationContract
  request : @publication_host.ClientRequestIdentity
}

///|
#export_name("clientSelectNodeEffectCaptureRetirement")
pub fn client_select_node_effect_capture_retirement(
  journal : @node_journal.Journal,
  key : String,
  scope : ClientNodeEffectSourceRetirementScope,
  access : ClientNodeEffectJournalAccess,
  originals : ClientNodeEffectSourceRetirementOriginals,
) -> Result[
  ClientNodeEffectCaptureRetirementSelection?,
  @node_journal.HostError,
] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard key.length() == node_effect_capture_key_bytes && key[36] == ':' else {
    return Err(pending)
  }
  let run_id = key[0:36].to_owned()
  let cid = key[37:].to_owned()
  guard @publication.valid_contract_cid(cid) else { return Err(pending) }
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let loan = rows.record_reader()
    let read = client_bind_node_publication_read(loan, access.fund_body, None)
    guard read.point(node_effect_capture_custody, key, 72L) is Ok(Some(row)) &&
      ClientNodeEffectCaptureLocator::decode(row.body) is Some(locator) else {
      return Err(pending)
    }
    client_select_node_source_capture_recovery(
      loan,
      scope.authority_scope_cid,
      run_id,
      access.fund_body,
      originals.fund_submission,
    ).bind(definition => {
      guard definition is Some(definition) else { return Ok(None) }
      read_node_effect_capture_retirement_run(
        loan,
        definition,
        scope.namespace_id,
        scope.authority_scope_cid,
        scope.installed,
        access,
        originals.fund_submission,
        originals.live,
        owner => originals.execution_stopped(owner),
      ).bind(value => {
        guard value is Some(run) else { return Ok(None) }
        match (row.revision, run.status) {
          (0L | 2L, @publication_host.UntransferredEffectInput) => ()
          (1L | 2L, @publication_host.TerminalEffectInput(checkpoint)) if checkpoint.checkpoint_cid ==
            cid &&
            checkpoint.checkpoint.run_id() == Some(run_id) => ()
          _ => return Ok(None)
        }
        let (_, admitted) = run.original.run()
        Ok(
          Some({
            original: { run, row, },
            locator,
            definition: admitted.definition,
            request: admitted.request,
          }),
        )
      })
    })
  })
  .bind(value => value)
}

///|
/// Decide whether reclamation still needs the authenticated capture. A
/// restarted deletion may already have retired the original physical holding.
fn client_node_effect_capture_retirement_needs_original(
  selected : ClientNodeEffectCaptureRetirementSelection,
  observed : ClientNodeEffectCaptureLocator?,
) -> Result[Bool, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  match (selected.original.row.revision, observed) {
    (2L, Some(actual)) if !client_match_node_effect_capture_locator(
        selected.locator,
        actual,
      ) => Err(pending)
    (2L, _) | (0L, None) => Ok(false)
    (0L | 1L, Some(_)) => Ok(true)
    _ => Err(pending)
  }
}

///|
fn effect_capture_retirement_current(
  loan : @node_sqlite.SqliteRecordLoan,
  run : NodeEffectSourceRetirementRun,
  originals : ClientNodeEffectSourceRetirementOriginals,
) -> Bool {
  client_node_journal_points_match(loan, run.selection) &&
  effect_source_publication_absent(loan, run.publication_key) &&
  !(originals.live)(run.definition_cid) &&
  originals.execution_stopped(run.owner)
}

///|
#export_name("clientBeginNodeEffectCaptureRetirement")
pub fn client_begin_node_effect_capture_retirement(
  journal : @node_journal.Journal,
  selected : ClientNodeEffectCaptureRetirement,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  capture : ClientNodeEffectPublicationCapture?,
  dependencies : FixedArray[ClientNodeEffectDependencyPayload],
  scope : ClientNodeEffectSourceRetirementScope,
  access : ClientNodeEffectJournalAccess,
  originals : ClientNodeEffectSourceRetirementOriginals,
  with_files : (
    (NodeEffectRetirementFiles, NodeEffectRetirementDirectory) -> Unit,
  ) -> Unit,
) -> ClientNodeEffectCaptureRetirement {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let { run, row, } = selected
  let (_, saved) = run.original.run()
  let exact : @publication_host.ClientJournalPhysicalExactRow = {
    namespace_name: node_effect_capture_custody,
    row,
  }
  fn eligible(loan : @node_sqlite.SqliteRecordLoan) {
    effect_capture_retirement_current(loan, run, originals) &&
    loan.matches(
      node_effect_capture_custody,
      row.key,
      Some({ revision: row.revision, body: row.body, }),
    )
  }
  if row.revision == 2L {
    guard journal.read_snapshot(rows => {
        access.assert_current()
        eligible(rows.record_reader())
      })
      is Ok(true) else {
      @node_journal.abort_write(pending)
      panic()
    }
    return selected
  }
  let unsent = row.revision == 1L &&
    run.original.effect_input_retirement_is_unsent()
  let source_rows = journal
    .read_snapshot(rows => {
      access.assert_current()
      let loan = rows.record_reader()
      let read = client_bind_node_publication_read(loan, access.fund_body, None)
      guard eligible(loan) else { return Err(pending) }
      completed_effect_source_custody(
        read,
        sources,
        saved.definition,
        scope,
        unsent,
      )
    })
    .bind(value => value)
  guard source_rows is Ok((source_rows, retired_sources)) else {
    @node_journal.abort_write(pending)
    panic()
  }
  if unsent {
    guard capture is Some(capture) else {
      @node_journal.abort_write(pending)
      panic()
    }
    let mut reclaimed = Err(pending)
    with_files((files, root) => {
      reclaimed = reclaim_node_effect_capture_payloads(
        journal,
        capture,
        dependencies,
        retired_sources,
        saved.definition,
        scope.store_authority_cid,
        access,
        eligible,
        files,
        root,
      )
    })
    if reclaimed is Err(cause) {
      @node_journal.abort_write(cause)
      panic()
    }
  }
  let outcome = journal.drive_write(
    (rows, stage) => {
      access.assert_current()
      guard eligible(rows.record_reader()) else {
        @node_journal.abort_write(pending)
        return
      }
      stage({
        guards: FixedArray::from_array([exact] + source_rows),
        mutations: [],
        exact_replacement: Some({
          original: exact,
          revision: 2L,
          body: row.body,
        }),
      })
      if unsent &&
        run.status is @publication_host.TerminalEffectInput(checkpoint) {
        let writer = rows.record_writer()
        for original in source_rows {
          if !writer.remove_exact(original.namespace_name, original.row.key, {
              revision: original.row.revision,
              body: original.row.body,
            }) {
            @node_journal.abort_write(pending)
            return
          }
        }
        retire_node_effect_continuation(
          rows,
          checkpoint.checkpoint_cid,
          access,
          scope.max_record_bytes,
        )
      }
      access.assert_current()
    },
    () => (),
    cause => @node_journal.JournalFailed(cause),
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectCaptureRetirementUnknown",
  )
  { run, row: { ..row, revision: 2L, }, }
}

///|
fn completed_effect_source_custody(
  read : ClientNodePublicationRead,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  definition : @publication.PublicationContract,
  scope : ClientNodeEffectSourceRetirementScope,
  unsent : Bool,
) -> Result[
  (Array[@publication_host.ClientJournalPhysicalExactRow], Map[String, Int64]),
  @node_journal.HostError,
] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let run_wire = @publication.publication_contract_json(definition)
  let originals : Array[@publication_host.ClientJournalPhysicalExactRow] = []
  let retired : Map[String, Int64] = Map([])
  let markers : Set[String] = Set([])
  for source in sources {
    let key = @publication.captured_effect_source_holding_cid(source)
    guard read_node_effect_source_custody_original(
        read,
        key,
        scope.store_authority_cid,
        scope.max_record_bytes,
      )
      is Ok(original) &&
      original.custody.cleanup_complete &&
      original.custody.run_wire == run_wire else {
      return Err(pending)
    }
    originals.push({
      namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE,
      row: original.row,
    })
    let material = @payload.publication_payload_material_identity(
      original.request,
    )
    retired[original.custody.physical_digest] = original.custody.physical_bytes
    if unsent && key != material && !markers.contains(material) {
      let marker = @publication.effect_source_custody_share_index_key(material)
      let body = @utf8.encode(material)
      guard read.point(
          NODE_EFFECT_CUSTODY_NAMESPACE,
          marker,
          body.length().to_int64(),
        )
        is Ok(Some(row)) &&
        row.revision == 0L &&
        row.body == body else {
        return Err(pending)
      }
      originals.push({ namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, row, })
      markers.insert(material)
    }
  }
  Ok((originals, retired))
}

///|
fn retire_node_effect_continuation(
  rows : @node_journal.WriteRows,
  checkpoint_cid : String,
  access : ClientNodeEffectJournalAccess,
  max_record_bytes : Int32,
) -> Unit {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let target = effect_checkpoint_continuation_key(checkpoint_cid)
  let reservation_key = effect_checkpoint_continuation_reservation(
    checkpoint_cid,
  )
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    access.fund_body,
    None,
  )
  guard read.point(
      target.namespace_name,
      target.key,
      max_record_bytes.to_int64(),
    )
    is Ok(Some(row)) &&
    row.revision == 0L &&
    observe_node_model_scope(node_content_write_as_read(rows), {
      namespace_name: model_evidence_quota,
      key: reservation_key,
    })
    is Some(reservation) &&
    reservation.bytes == row.body.length().to_int64() &&
    reservation.objects == 1L &&
    rows
    .record_writer()
    .remove_exact(target.namespace_name, target.key, {
      revision: row.revision,
      body: row.body,
    }) else {
    @node_journal.abort_write(pending)
    return
  }
  release_node_content_reservation(rows, reservation_key, reservation.bytes)
}

///|
fn reclaim_node_effect_capture_payloads(
  journal : @node_journal.Journal,
  capture : ClientNodeEffectPublicationCapture,
  dependencies : FixedArray[ClientNodeEffectDependencyPayload],
  retired : Map[String, Int64],
  definition : @publication.PublicationContract,
  authority : String,
  access : ClientNodeEffectJournalAccess,
  eligible : (@node_sqlite.SqliteRecordLoan) -> Bool,
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
) -> Result[Unit, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let bindings : Map[String, (String, Int64)] = Map([])
  for dependency in dependencies {
    bindings[dependency.artifact_cid] = (
      dependency.physical_cid,
      dependency.byte_count,
    )
  }
  for binding in capture.durable_bindings {
    guard @publication.durable_result_binding_capture_payload(
        binding, definition, authority,
      )
      is Ok((material, digest, bytes)) else {
      return Err(pending)
    }
    if bindings.get(material) is Some(original) && original != (digest, bytes) {
      return Err(pending)
    }
    bindings[material] = (digest, bytes)
  }
  let current = () => access.assert_current()
  let aliases : Array[(String, Int64)] = []
  for material, facts in bindings {
    let (digest, bytes) = facts
    let original = journal
      .read_snapshot(rows => {
        current()
        let loan = rows.record_reader()
        let read = client_bind_node_publication_read(
          loan,
          access.fund_body,
          None,
        )
        guard eligible(loan) else { return Err(pending) }
        let payload_ns = @payload.PUBLICATION_PAYLOAD_NAMESPACE
        let extent = @payload.publication_payload_record_transport_bytes.to_int64()
        match read.point(payload_ns, material, extent) {
          Ok(Some(row)) =>
            @client_local_run.observe_local_sdk_effect_capture_payload(
              material,
              digest,
              bytes,
              authority,
              (table, key, bound) => {
                if table == payload_ns && key == material {
                  Ok(Some(row))
                } else {
                  read.point(table, key, bound.to_int64())
                }
              },
              reclaiming=true,
            )
            .map(value => Some(value))
            .map_err(_ => pending)
          Ok(None) if loan.matches(
              @payload.publication_payload_allocation_namespace(),
              material,
              None,
            ) &&
            observe_node_model_scope(rows, {
              namespace_name: payload_ns,
              key: material,
            })
            is None => Ok(None)
          _ => Err(pending)
        }
      })
      .bind(value => value)
    let original = match original {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard original is Some(original) else {
      aliases.push(facts)
      continue
    }
    retired[digest] = bytes
    if @payload.publication_payload_record_state(original.record) is Reclaimed {
      continue
    }
    let selected = {
      custody: None,
      payload: original.sealed_row,
      allocation: Some(original.allocation_row),
      record: original.record,
      peers: [],
    }
    if reclaim_node_effect_source_last_holding(
        journal,
        selected,
        eligible,
        current,
        reclaiming => {
          remove_effect_retirement_files(
            files,
            root,
            reclaiming.record,
            Some(original.allocation),
          )
        },
      )
      is Err(issue) {
      return Err(issue)
    }
  }
  // Capture may name the same content under several artifacts while only
  // one was stored. Every absent alias must have a reclaimed original.
  guard aliases.all(facts => retired.get(facts.0) == Some(facts.1)) else {
    return Err(pending)
  }
  Ok(())
}

///|
#export_name("clientFinishNodeEffectCaptureRetirement")
pub fn client_finish_node_effect_capture_retirement(
  journal : @node_journal.Journal,
  retiring : ClientNodeEffectCaptureRetirement,
  access : ClientNodeEffectJournalAccess,
  originals : ClientNodeEffectSourceRetirementOriginals,
) -> Unit {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard retiring.row.revision == 2L else {
    @node_journal.abort_write(pending)
    return
  }
  let outcome = journal.drive_write(
    (rows, _) => {
      access.assert_current()
      guard effect_capture_retirement_current(
          rows.record_reader(),
          retiring.run,
          originals,
        ) &&
        rows
        .record_writer()
        .remove_exact(node_effect_capture_custody, retiring.row.key, {
          revision: retiring.row.revision,
          body: retiring.row.body,
        }) else {
        @node_journal.abort_write(pending)
        return
      }
      access.assert_current()
    },
    () => (),
    cause => @node_journal.JournalFailed(cause),
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectCaptureRetirementUnknown",
  )
}

///|
/// An unavailable holding remains scheduled for recovery. It cannot prevent
/// the other holdings in this page from being checked under their own scope.
#export_name("clientRunNodeEffectSourceRetirementPage")
pub fn client_run_node_effect_source_retirement_page(
  holdings : FixedArray[String],
  retire : (String) -> Unit,
  report : (@node_journal.HostError) -> Unit,
) -> Unit {
  for holding in holdings {
    if !@publication.valid_contract_cid(holding) {
      report(node_publication_coded_error("EffectCaptureCleanupPending"))
      continue
    }
    if @node_journal.attempt(() => retire(holding)) is Err(cause) {
      report(cause)
    }
  }
}

///|
#export_name("clientDriveNodeEffectRetirementHoldings")
pub fn client_drive_node_effect_retirement_holdings(
  holdings : FixedArray[String],
  validate_source : Bool,
  retire : (String) -> @js_async.Promise[Unit],
  report : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    let selected = if validate_source {
      let eligible = []
      if @node_journal.attempt(() => {
          client_run_node_effect_source_retirement_page(
            holdings,
            holding => eligible.push(holding),
            report,
          )
        })
        is Err(cause) {
        return Err(cause)
      }
      FixedArray::from_array(eligible)
    } else {
      holdings
    }
    let unavailable = node_publication_coded_error(
      "EffectCaptureCleanupPending",
    )
    for holding in selected {
      if @node_journal.await_action(
          () => retire(holding),
          cause => cause,
          unavailable,
        )
        is Err(cause) {
        return Err(cause)
      }
    }
    Ok(())
  })
}

///|
priv struct NodeEffectSourceRetirementRun {
  original : @publication_host.ClientLocalSavedRunOriginal
  status : @publication_host.ClientEffectInputRetirementState
  selection : @publication_host.ClientJournalPointSelection
  definition_cid : String
  publication_key : String
  owner : @publication_host.ClientLocalExecutionOwnerOriginal
}

///|
priv struct NodeEffectSourceCustodyOriginal {
  row : @publication_host.ClientJournalPhysicalRow
  custody : @publication.EffectSourceCustodyWire
  request : @payload.PublicationPayloadRequest
}

///|
fn read_node_effect_source_custody_original(
  read : ClientNodePublicationRead,
  holding : String,
  store_authority_cid : String,
  max_record_bytes : Int32,
) -> Result[NodeEffectSourceCustodyOriginal, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard read.point(
      NODE_EFFECT_CUSTODY_NAMESPACE,
      holding,
      max_record_bytes.to_int64(),
    )
    is Ok(Some(row)) else {
    return Err(pending)
  }
  admit_node_effect_source_custody_original(
    row, holding, store_authority_cid, max_record_bytes,
  )
}

///|
fn admit_node_effect_source_custody_original(
  row : @publication_host.ClientJournalPhysicalRow,
  holding : String,
  store_authority_cid : String,
  max_record_bytes : Int32,
) -> Result[NodeEffectSourceCustodyOriginal, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let wire = @utf8.decode(row.body) catch { _ => return Err(pending) }
  guard @publication.decode_effect_source_custody_wire(wire, max_record_bytes)
    is Ok(custody) &&
    custody.holding_cid == holding &&
    custody.store_authority_cid == store_authority_cid &&
    @publication.valid_contract_cid(custody.physical_digest) &&
    (if custody.cleanup_complete {
      row.revision == 1L
    } else {
      row.revision == 0L || row.revision == NODE_EFFECT_CUSTODY_PUBLISHED
    }) &&
    @payload.admit_publication_payload_request_json(
      custody.request_wire,
      "sha256:" + @sha.hex(@utf8.encode(custody.request_wire)),
    )
    is Ok(request) &&
    @payload.publication_payload_request_store_authority(request) ==
    store_authority_cid &&
    custody.physical_bytes <=
    @payload.publication_payload_request_max_bytes(request) else {
    return Err(pending)
  }
  Ok({ row, custody, request, })
}

///|
fn read_node_effect_source_retirement_run(
  loan : @node_sqlite.SqliteRecordLoan,
  custody : @publication.EffectSourceCustodyWire,
  namespace_id : String,
  authority_scope_cid : String,
  installed : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  live : (String) -> Bool,
  stopped : (@publication_host.ClientLocalExecutionOwnerOriginal) -> Bool,
) -> Result[NodeEffectSourceRetirementRun?, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard @publication.admit_publication_contract(
      "run_definition",
      custody.run_wire,
      262144,
      65536,
      64,
    )
    is Ok(definition) else {
    return Err(pending)
  }
  if custody.cleanup_complete ||
    @publication.run_definition_namespace(definition) != Some(namespace_id) {
    return Ok(None)
  }
  read_node_effect_capture_retirement_run(
    loan,
    @publication.publication_contract_identity(definition),
    namespace_id,
    authority_scope_cid,
    installed,
    access,
    fund_submission,
    live,
    stopped,
    expected_run_wire=Some(custody.run_wire),
  )
}

///|
fn read_node_effect_capture_retirement_run(
  loan : @node_sqlite.SqliteRecordLoan,
  definition_cid : String,
  namespace_id : String,
  authority_scope_cid : String,
  installed : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  live : (String) -> Bool,
  stopped : (@publication_host.ClientLocalExecutionOwnerOriginal) -> Bool,
  expected_run_wire~ : String? = None,
) -> Result[NodeEffectSourceRetirementRun?, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  if live(definition_cid) {
    return Ok(None)
  }
  guard @publication.publication_index_scope_storage_key(
      namespace_id, authority_scope_cid, definition_cid, 262144, 65536, 64,
    )
    is Ok(publication_key) else {
    return Err(pending)
  }
  // Presence is sufficient to retain the input. The write below still
  // confirms absence under the same authority before changing custody.
  if !effect_source_publication_absent(loan, publication_key) {
    return Ok(None)
  }
  let selection = @publication_host.new_client_journal_point_selection()
  let read = client_bind_node_publication_read(
    loan,
    access.fund_body,
    Some(selection),
  )
  let mut funded_task_peak = 0L
  fn fund_task_growth(peak : Int64) -> Bool {
    if peak <= funded_task_peak {
      return true
    }
    guard access.fund_construction.unwrap_or(access.fund_body)(
      peak - funded_task_peak,
    ) else {
      return false
    }
    funded_task_peak = peak
    true
  }
  let saved = match
    client_read_journal_saved_run_original(
      namespace_id,
      authority_scope_cid,
      definition_cid,
      installed,
      read,
      fund_submission,
      access.fund_run,
      fund_task_growth,
      access.fund_nested,
      access.current,
      None,
    ) {
    Ok((saved, _, _, _)) => saved
    Err(SavedRunMissing) => return Ok(None)
    Err(issue) => return Err(client_node_saved_run_read_error(issue))
  }
  guard saved.effect_input_retirement_state() is Some(status) else {
    return Ok(None)
  }
  let (_, run) = saved.run()
  if status is @publication_host.UntransferredEffectInput {
    // A direct Effect owns its prepared capture without an active Checkpoint.
    // A stopped writer is insufficient to retire that capture or its inputs.
    match
      read.point(
        "client_effect_custody",
        @publication_host.client_request_scope_cid(run.request),
        117416L,
      ) {
      Ok(None) => ()
      Ok(Some(_)) => return Ok(None)
      Err(_) => return Err(pending)
    }
  }
  if expected_run_wire is Some(wire) &&
    @publication.publication_contract_json(run.definition) != wire {
    return Err(pending)
  }
  let (owner_point, extent) = @publication_host.client_local_node_values_execution_owner_point(
    run.request,
  )
  guard read.point(owner_point.namespace_name, owner_point.key, extent)
    is Ok(Some(owner_row)) &&
    @publication_host.admit_client_local_node_values_execution_owner_receipt(
      run.request,
      run.definition,
      owner_row,
    )
    is Ok(receipt) else {
    return Err(pending)
  }
  let owner = @publication_host.client_local_node_values_execution_owner_original(
    receipt,
  )
  if !stopped(owner) {
    return Ok(None)
  }
  Ok(
    Some({
      original: saved,
      status,
      selection,
      definition_cid,
      publication_key,
      owner,
    }),
  )
}

///|
fn effect_source_publication_absent(
  loan : @node_sqlite.SqliteRecordLoan,
  key : String,
) -> Bool {
  loan.matches(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, key, None) &&
  loan.matches("metadata_deletion_fences", key, None)
}

///|
/// Exact rows of the last holding selected under its original Run and Store.
/// The allocation row is retained as evidence after its directory is gone.
priv struct NodeEffectSourceReclamation {
  custody : (@publication_host.ClientJournalPhysicalRow, Bytes)?
  payload : @publication_host.ClientJournalPhysicalRow
  allocation : @publication_host.ClientJournalPhysicalRow?
  record : @payload.PublicationPayloadRecord
  peers : FixedArray[@publication_host.ClientJournalPhysicalExactRow]
}

///|
fn NodeEffectSourceReclamation::guards(
  self : Self,
) -> FixedArray[@publication_host.ClientJournalPhysicalExactRow] {
  let guards : Array[@publication_host.ClientJournalPhysicalExactRow] = [
    {
      namespace_name: @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      row: self.payload,
    },
  ]
  if self.custody is Some((row, _)) {
    guards.push({ namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, row, })
  }
  if self.allocation is Some(row) {
    guards.push({
      namespace_name: @payload.publication_payload_allocation_namespace(),
      row,
    })
  }
  for peer in self.peers {
    guards.push(peer)
  }
  FixedArray::from_array(guards)
}

///|
fn NodeEffectSourceReclamation::matches(
  self : Self,
  loan : @node_sqlite.SqliteRecordLoan,
) -> Bool {
  self
  .guards()
  .all(original => {
    let row = original.row
    loan.matches(
      original.namespace_name,
      row.key,
      Some({ revision: row.revision, body: row.body, }),
    )
  })
}

///|
fn NodeEffectSourceReclamation::payload_mutation(
  self : Self,
  body : Bytes,
) -> @publication_host.ClientJournalPhysicalMutation {
  {
    target: {
      namespace_name: @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      key: self.payload.key,
    },
    expected_revision: Some(self.payload.revision),
    body,
  }
}

///|
fn NodeEffectSourceReclamation::complete_custody(
  self : Self,
) -> @publication_host.ClientJournalPhysicalMutation? {
  self.custody.map(value => {
    let (row, body) = value
    {
      target: { namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, key: row.key, },
      expected_revision: Some(row.revision),
      body,
    }
  })
}

///|
fn begin_node_effect_source_reclamation(
  journal : @node_journal.Journal,
  selected : NodeEffectSourceReclamation,
  eligible : (@node_sqlite.SqliteRecordLoan) -> Bool,
  current : () -> Unit,
) -> Result[NodeEffectSourceReclamation, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  if @payload.publication_payload_record_state(selected.record) is Reclaiming {
    return journal
      .read_snapshot(rows => {
        current()
        let loan = rows.record_reader()
        if eligible(loan) && selected.matches(loan) {
          Ok(selected)
        } else {
          Err(pending)
        }
      })
      .bind(result => result)
  }
  guard @payload.prepare_publication_payload_reclaiming(selected.record)
    is Ok(transition) &&
    @payload.publication_payload_transition_expected_revision(transition).to_int64() ==
    selected.payload.revision &&
    @payload.publication_payload_transition_durable_json(transition) is Ok(wire) else {
    return Err(pending)
  }
  let body = @utf8.encode(wire)
  let outcome = journal.commit_run_write(
    rows => {
      guard eligible(rows.record_reader()) else {
        @node_journal.abort_write(pending)
        return None
      }
      Some({
        guards: selected.guards(),
        mutations: [selected.payload_mutation(body)],
        exact_replacement: None,
      })
    },
    current,
  )
  match outcome {
    Committed(_) =>
      @payload.commit_publication_payload_transition(transition, true)
      .map(record => {
        ..selected,
        payload: {
          ..selected.payload,
          revision: selected.payload.revision + 1L,
          body,
        },
        record,
      })
      .map_err(_ => pending)
    Conflict(cause) | DefinitelyNotCommitted(cause) | Unavailable(cause) =>
      Err(cause)
    OutcomeUnknown(_, cause) => Err(cause.unwrap_or(pending))
  }
}

///|
fn finish_node_effect_source_reclamation(
  journal : @node_journal.Journal,
  selected : NodeEffectSourceReclamation,
  eligible : (@node_sqlite.SqliteRecordLoan) -> Bool,
  current : () -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard @payload.prepare_publication_payload_reclaimed(selected.record)
    is Ok(transition) &&
    @payload.publication_payload_transition_expected_revision(transition).to_int64() ==
    selected.payload.revision &&
    @payload.publication_payload_transition_durable_json(transition) is Ok(wire) else {
    return Err(pending)
  }
  let outcome = journal.drive_write(
    (rows, stage) => {
      current()
      guard eligible(rows.record_reader()) else {
        @node_journal.abort_write(pending)
        return
      }
      let mutations = [selected.payload_mutation(@utf8.encode(wire))]
      if selected.complete_custody() is Some(custody) {
        mutations.push(custody)
      }
      stage({
        guards: selected.guards(),
        mutations: FixedArray::from_array(mutations),
        exact_replacement: None,
      })
      release_node_content_reservation(
        rows,
        selected.payload.key,
        @payload.publication_payload_request_max_bytes(
          @payload.publication_payload_record_request(selected.record),
        ),
      )
      current()
    },
    () => (),
    cause => @node_journal.JournalFailed(cause),
  )
  match outcome {
    Committed(_) => Ok(())
    Conflict(cause) | DefinitelyNotCommitted(cause) | Unavailable(cause) =>
      Err(cause)
    OutcomeUnknown(_, cause) => Err(cause.unwrap_or(pending))
  }
}

///|
fn reclaim_node_effect_source_last_holding(
  journal : @node_journal.Journal,
  selected : NodeEffectSourceReclamation,
  eligible : (@node_sqlite.SqliteRecordLoan) -> Bool,
  current : () -> Unit,
  erase : (NodeEffectSourceReclamation) -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  begin_node_effect_source_reclamation(journal, selected, eligible, current).bind(reclaiming => {
      @node_journal.attempt(() => {
        current()
        erase(reclaiming)
      }).bind(_ => {
        finish_node_effect_source_reclamation(
          journal, reclaiming, eligible, current,
        )
      })
    },
  )
}

///|
pub(all) struct ClientNodeEffectSourceRetirementScope {
  namespace_id : String
  authority_scope_cid : String
  store_authority_cid : String
  installed : @publication_host.ClientLocalNodeValuesInstalledPolicy
  max_record_bytes : Int32
}

///|
pub(all) struct ClientNodeEffectSourceRetirementOriginals {
  features : FixedArray[Bool]
  fund_submission : ClientNodeJournalDecodeFunding
  with_captured_sources : (
    ClientNodeEffectCaptureLocator,
    @publication.PublicationContract,
    (FixedArray[@publication.CapturedEffectSourceArtifact]) -> Unit,
  ) -> Unit
  fund_capture : (Int64) -> Bool
  live : (String) -> Bool
  stopped : (@publication_host.ClientLocalExecutionOwnerOriginal) -> Bool
  drained_owner : @publication_host.ClientLocalExecutionOwnerOriginal?
}

///|
fn ClientNodeEffectSourceRetirementOriginals::execution_stopped(
  self : Self,
  original : @publication_host.ClientLocalExecutionOwnerOriginal,
) -> Bool {
  if self.drained_owner is Some(drained) &&
    drained.token == original.token &&
    drained.anchor_identity == original.anchor_identity {
    return true
  }
  (self.stopped)(original)
}

///|
fn admitted_untransferred_effect_source(
  original : @publication_host.ClientLocalSavedRunOriginal,
  custody : @publication.EffectSourceCustodyWire,
  features : FixedArray[Bool],
  read : ClientNodePublicationRead,
  fund : (Int64) -> Bool,
) -> Bool {
  let (_, run) = original.run()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard features.length() == 7 &&
    run.effect_material_originals is Some(wire) &&
    @publication_host.read_client_effect_material_journal_packet(
      wire,
      (namespace_name, key) => {
        guard @publication_host.client_saved_run_reference_point_extent(
            namespace_name, 0L,
          )
          is Some(bound) else {
          return Err(PublisherChanged)
        }
        read.point(namespace_name, key, bound)
      },
      PublisherChanged,
      fund_workspace=Some(bytes => {
        if fund(bytes) {
          Ok(())
        } else {
          Err(EvidenceReservationRefused)
        }
      }),
    )
    is Ok(packet) &&
    client_program_admit_effect_run_materials(
      packet.materials_wire,
      definition_cid,
      features[0],
      features[1],
      features[2],
      features[3],
      features[4],
      features[5],
      features[6],
      Some(run.request),
    )
    is Ok(materials) &&
    @publication.admit_publication_contract(
      "effect_source_artifact",
      custody.source_wire,
      262144,
      65536,
      64,
    )
    is Ok(source) else {
    return false
  }
  let headers = @program_check.effect_program_static_headers(
    @publication_host.prepared_client_effect_computation_candidate(
      materials.prepared,
    ),
  )
  for index in 0..<@stage_syntax.effect_header_count(headers) {
    if @stage_syntax.effect_header_at(headers, index) is Some(header) &&
      @publication.effect_source_artifact_holding_cid(
        source,
        @stage_syntax.effect_header_id(header),
        definition_cid,
        custody.store_authority_cid,
      ) ==
      Some(custody.holding_cid) {
      return true
    }
  }
  false
}

///|
priv struct EffectSourceRetirementGroup {
  peers : FixedArray[@publication_host.ClientJournalPhysicalExactRow]
  last : Bool
}

///|
fn node_effect_source_retirement_group(
  rows : @node_journal.ReadRows,
  read : ClientNodePublicationRead,
  candidate : NodeEffectSourceCustodyOriginal,
  run : NodeEffectSourceRetirementRun,
  scope : ClientNodeEffectSourceRetirementScope,
  originals : ClientNodeEffectSourceRetirementOriginals,
) -> Result[EffectSourceRetirementGroup, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let material = @payload.publication_payload_material_identity(
    candidate.request,
  )
  let marker = @publication.effect_source_custody_share_index_key(material)
  let marker_body = @utf8.encode(material)
  let found = match
    read.point(
      NODE_EFFECT_CUSTODY_NAMESPACE,
      marker,
      marker_body.length().to_int64(),
    ) {
    Ok(value) => value
    Err(_) => return Err(pending)
  }
  let peers : Array[@publication_host.ClientJournalPhysicalExactRow] = []
  if found is Some(row) {
    guard row.revision == 0L && row.body == marker_body else {
      return Err(pending)
    }
    peers.push({ namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, row, })
  }
  let (_, admitted_run) = run.original.run()
  let custody = candidate.custody
  match run.status {
    @publication_host.UntransferredEffectInput => {
      guard found is None &&
        candidate.row.key == material &&
        admitted_untransferred_effect_source(
          run.original,
          custody,
          originals.features,
          read,
          originals.fund_capture,
        ) else {
        return Err(pending)
      }
      Ok({ peers: [], last: true, })
    }
    @publication_host.TerminalEffectInput(checkpoint) => {
      guard read_node_effect_capture_locator(
          rows,
          checkpoint,
          originals.fund_capture,
          selected=run.selection,
        )
        is Some(capture) &&
        @publication.admit_publication_contract(
          "effect_source_artifact",
          custody.source_wire,
          262144,
          65536,
          64,
        )
        is Ok(artifact) else {
        return Err(pending)
      }
      fn select(
        sources : FixedArray[@publication.CapturedEffectSourceArtifact],
      ) {
        let artifact_cid = @publication.publication_contract_identity(artifact)
        let mut seen_candidate = false
        let mut seen_primary = false
        let mut remaining = 0
        let seen_holdings : Set[String] = Set([])
        let mut members = 0
        for source in sources {
          guard @publication.captured_effect_source_artifact_cid(source) ==
            artifact_cid else {
            continue
          }
          let key = @publication.captured_effect_source_holding_cid(source)
          guard !seen_holdings.contains(key) &&
            @publication.captured_effect_source_payload_facts(
              source,
              admitted_run.definition,
            )
            is Some(_) &&
            @publication.captured_effect_source_store_authority_cid(source) ==
            scope.store_authority_cid else {
            return Err(pending)
          }
          seen_holdings.insert(key)
          let original = if key == candidate.row.key {
            candidate
          } else {
            match
              read_node_effect_source_custody_original(
                read,
                key,
                scope.store_authority_cid,
                scope.max_record_bytes,
              ) {
              Ok(value) => value
              Err(cause) => return Err(cause)
            }
          }
          let in_group = @payload.publication_payload_material_identity(
              original.request,
            ) ==
            material
          let binding = if in_group { custody } else { original.custody }
          guard @publication.native_effect_source_custody_record_json(
              admitted_run.definition,
              source,
              binding.request_wire,
              scope.store_authority_cid,
              binding.physical_digest,
              binding.physical_bytes,
              original.custody.cleanup_complete,
              scope.max_record_bytes,
            )
            is Ok(exact) &&
            @utf8.encode(exact) == original.row.body else {
            return Err(pending)
          }
          if !in_group {
            continue
          }
          members += 1
          seen_candidate = seen_candidate || key == candidate.row.key
          seen_primary = seen_primary || key == material
          if !original.custody.cleanup_complete {
            remaining += 1
          }
          if key != candidate.row.key {
            peers.push({
              namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE,
              row: original.row,
            })
          }
        }
        guard seen_candidate &&
          seen_primary &&
          remaining > 0 &&
          (members > 1) == (found is Some(_)) else {
          return Err(pending)
        }
        Ok({ peers: FixedArray::from_array(peers), last: remaining == 1, })
      }
      let group : Ref[
        Result[EffectSourceRetirementGroup, @node_journal.HostError],
      ] = Ref(Err(pending))
      (originals.with_captured_sources)(capture, admitted_run.definition, sources => {
        group.val = select(sources)
      })
      group.val
    }
  }
}

///|
fn prepare_node_effect_source_reclamation(
  read : ClientNodePublicationRead,
  candidate : NodeEffectSourceCustodyOriginal,
  group : EffectSourceRetirementGroup,
  max_record_bytes : Int32,
) -> Result[NodeEffectSourceReclamation, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let material = @payload.publication_payload_material_identity(
    candidate.request,
  )
  let limit = @payload.publication_payload_record_transport_bytes.to_int64()
  let allocation = match
    read.point(
      @payload.publication_payload_allocation_namespace(),
      material,
      limit,
    ) {
    Ok(value) => value
    Err(_) => return Err(pending)
  }
  if allocation is Some(row) &&
    @payload.admit_publication_payload_allocation(candidate.request, row.body)
    is Err(_) {
    return Err(pending)
  }
  guard read.point(@payload.PUBLICATION_PAYLOAD_NAMESPACE, material, limit)
    is Ok(Some(payload)) &&
    @payload.admit_observed_publication_payload_record(
      material,
      payload.revision,
      payload.body,
    )
    is Ok(durable) &&
    @payload.restore_durable_publication_payload_record(durable) is Ok(record) &&
    @payload.publication_payload_request_identity(
      @payload.publication_payload_record_request(record),
    ) ==
    @payload.publication_payload_request_identity(candidate.request) &&
    candidate.custody.completed_wire(max_record_bytes) is Ok(completed) else {
    return Err(pending)
  }
  if @payload.publication_payload_record_state(record) is (Sealed | Reclaiming) &&
    @payload.publication_payload_record_generation(record) is Some(generation) &&
    (
      generation.size != candidate.custody.physical_bytes ||
      @payload.publication_payload_record_digest(record) !=
      candidate.custody.physical_digest
    ) {
    return Err(pending)
  }
  Ok({
    custody: Some((candidate.row, @utf8.encode(completed))),
    payload,
    allocation,
    record,
    peers: group.peers,
  })
}

///|
fn complete_node_effect_source_earlier_holding(
  journal : @node_journal.Journal,
  selected : NodeEffectSourceReclamation,
  eligible : (@node_sqlite.SqliteRecordLoan) -> Bool,
  current : () -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  guard selected.complete_custody() is Some(custody) else {
    return Err(pending)
  }
  let outcome = journal.commit_run_write(
    rows => {
      guard eligible(rows.record_reader()) else {
        @node_journal.abort_write(pending)
        return None
      }
      Some({
        guards: selected.guards(),
        mutations: [custody],
        exact_replacement: None,
      })
    },
    current,
  )
  match outcome {
    Committed(_) => Ok(())
    Conflict(cause) | DefinitelyNotCommitted(cause) | Unavailable(cause) =>
      Err(cause)
    OutcomeUnknown(_, cause) => Err(cause.unwrap_or(pending))
  }
}

///|
pub(all) struct ClientNodeEffectRetirementCapture {
  definition : @publication.PublicationContract
  locator : ClientNodeEffectCaptureLocator
  request : @publication_host.ClientRequestIdentity
}

///|
#export_name("clientReadNodeEffectRetirementCapture")
pub fn client_read_node_effect_retirement_capture(
  journal : @node_journal.Journal,
  holding : String,
  scope : ClientNodeEffectSourceRetirementScope,
  access : ClientNodeEffectJournalAccess,
  originals : ClientNodeEffectSourceRetirementOriginals,
) -> Result[ClientNodeEffectRetirementCapture?, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  journal
  .read_snapshot(rows => {
    access.assert_current()
    select_node_effect_source_retirement(
      rows, holding, scope, access, originals,
    ).bind(value => {
      guard value is Some((_, run)) &&
        run.status is @publication_host.TerminalEffectInput(checkpoint) else {
        return Ok(None)
      }
      guard read_node_effect_capture_locator(
          rows,
          checkpoint,
          originals.fund_capture,
          selected=run.selection,
        )
        is Some(locator) else {
        return Err(pending)
      }
      let (_, original) = run.original.run()
      Ok(
        Some({
          definition: original.definition,
          request: original.request,
          locator,
        }),
      )
    })
  })
  .bind(value => value)
}

///|
fn select_node_effect_source_retirement(
  rows : @node_journal.ReadRows,
  holding : String,
  scope : ClientNodeEffectSourceRetirementScope,
  access : ClientNodeEffectJournalAccess,
  originals : ClientNodeEffectSourceRetirementOriginals,
) -> Result[
  (NodeEffectSourceCustodyOriginal, NodeEffectSourceRetirementRun)?,
  @node_journal.HostError,
] {
  let loan = rows.record_reader()
  let read = client_bind_node_publication_read(loan, access.fund_body, None)
  read_node_effect_source_custody_original(
    read,
    holding,
    scope.store_authority_cid,
    scope.max_record_bytes,
  ).bind(candidate => {
    if candidate.row.revision == NODE_EFFECT_CUSTODY_PUBLISHED {
      return Ok(None)
    }
    read_node_effect_source_retirement_run(
      loan,
      candidate.custody,
      scope.namespace_id,
      scope.authority_scope_cid,
      scope.installed,
      access,
      originals.fund_submission,
      originals.live,
      owner => originals.execution_stopped(owner),
    ).map(value => value.map(run => (candidate, run)))
  })
}

///|
#export_name("clientRetireNodeEffectSourceHolding")
pub fn client_retire_node_effect_source_holding(
  journal : @node_journal.Journal,
  holding : String,
  scope : ClientNodeEffectSourceRetirementScope,
  access : ClientNodeEffectJournalAccess,
  originals : ClientNodeEffectSourceRetirementOriginals,
  files : NodeEffectRetirementFiles,
  files_root : NodeEffectRetirementDirectory,
) -> Result[Unit, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  let current = () => access.assert_current()
  journal
  .read_snapshot(rows => {
    current()
    let read = client_bind_node_publication_read(
      rows.record_reader(),
      access.fund_body,
      None,
    )
    select_node_effect_source_retirement(
      rows, holding, scope, access, originals,
    ).bind(value => {
      guard value is Some((candidate, run)) else { return Ok(None) }
      node_effect_source_retirement_group(
        rows, read, candidate, run, scope, originals,
      ).bind(group => {
        prepare_node_effect_source_reclamation(
          read,
          candidate,
          group,
          scope.max_record_bytes,
        ).map(selected => Some((run, group.last, selected)))
      })
    })
  })
  .bind(result => result)
  .bind(value => {
    guard value is Some((run, last, selected)) else { return Ok(()) }
    fn eligible(loan : @node_sqlite.SqliteRecordLoan) {
      (
        selected.allocation is Some(_) ||
        loan.matches(
          @payload.publication_payload_allocation_namespace(),
          selected.payload.key,
          None,
        )
      ) &&
      client_node_journal_points_match(loan, run.selection) &&
      effect_source_publication_absent(loan, run.publication_key) &&
      !(originals.live)(run.definition_cid) &&
      originals.execution_stopped(run.owner)
    }
    if last {
      reclaim_node_effect_source_last_holding(
        journal,
        selected,
        eligible,
        current,
        reclaiming => {
          let allocation = match reclaiming.allocation {
            None => None
            Some(row) =>
              match
                @payload.admit_publication_payload_allocation(
                  @payload.publication_payload_record_request(reclaiming.record),
                  row.body,
                ) {
                Ok(value) => Some(value)
                Err(_) => {
                  @node_journal.abort_write(pending)
                  return
                }
              }
          }
          remove_effect_retirement_files(
            files,
            files_root,
            reclaiming.record,
            allocation,
          )
        },
      )
    } else {
      complete_node_effect_source_earlier_holding(
        journal, selected, eligible, current,
      )
    }
  })
}

///|
pub(all) struct NodeEffectCaptureRetirementFiles {
  inspect : () -> @js_async.Promise[ClientNodeEffectCaptureLocator?]
  deletion : () -> @js_async.Promise[ClientNodeEffectCaptureLocator?]
  begin_captured : () -> @js_async.Promise[ClientNodeEffectCaptureRetirement]
  begin_reclaimed : () -> ClientNodeEffectCaptureRetirement
  close_reader : () -> @js_async.Promise[Bool]
  retire_holding : () -> @js_async.Promise[Bool]
  finish : (ClientNodeEffectCaptureRetirement) -> Unit
}

///|
extern "js" fn effect_capture_retirement_read_failure(
  cause : @node_journal.HostError,
) -> @node_journal.HostError = "cause => Object.assign(new Error('MoonBitHostFailure', { cause }), { code: 'MoonBitHostFailure' })"

///|
async fn close_effect_capture_retirement_reader(
  files : NodeEffectCaptureRetirementFiles,
) -> Unit raise NodeEffectRestoreFailure {
  if !await_effect_restore_port(files.close_reader) {
    raise effect_restore_unavailable("EffectCaptureCleanupPending")
  }
}

///|
/// Keep the retirement decision and its confirmable order with the original.
#export_name("clientDriveNodeEffectCaptureRetirement")
pub fn client_drive_node_effect_capture_retirement(
  selected : ClientNodeEffectCaptureRetirementSelection?,
  open : (ClientNodeEffectCaptureRetirementSelection) -> @js_async.Promise[
    NodeEffectCaptureRetirementFiles,
  ],
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      guard selected is Some(selected) else { return absent_node_query_value() }
      let files = await_effect_restore_port(() => open(selected))
      let observed = match await_effect_restore_port(files.inspect) {
        None => await_effect_restore_port(files.deletion)
        Some(observed) => Some(observed)
      }
      let needs_original = match
        client_node_effect_capture_retirement_needs_original(selected, observed) {
        Ok(needs_original) => needs_original
        Err(cause) =>
          return reject_node_query(
            effect_capture_retirement_read_failure(cause),
          )
      }
      let retiring = try {
        if needs_original {
          await_effect_restore_port(files.begin_captured)
        } else {
          restore_effect_port(files.begin_reclaimed)
        }
      } catch {
        NodeEffectRestoreHostFailure(cause) => {
          close_effect_capture_retirement_reader(files)
          return reject_node_query(cause)
        }
      }
      close_effect_capture_retirement_reader(files)
      if !await_effect_restore_port(files.retire_holding) {
        return reject_node_query(
          @node_journal.coded_error("EffectCaptureCleanupPending"),
        )
      }
      restore_effect_port(() => (files.finish)(retiring))
      absent_node_query_value()
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}
