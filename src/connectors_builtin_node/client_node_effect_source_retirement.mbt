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
  let definition_cid = @publication.publication_contract_identity(definition)
  if @publication.run_definition_namespace(definition) != Some(namespace_id) ||
    live(definition_cid) {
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
  guard @publication.publication_contract_json(run.definition) ==
    custody.run_wire else {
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
  custody : @publication_host.ClientJournalPhysicalRow
  completed_custody : Bytes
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
    { namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, row: self.custody, },
    {
      namespace_name: @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      row: self.payload,
    },
  ]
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
      stage({
        guards: selected.guards(),
        mutations: [
          selected.payload_mutation(@utf8.encode(wire)),
          {
            target: {
              namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE,
              key: selected.custody.key,
            },
            expected_revision: Some(selected.custody.revision),
            body: selected.completed_custody,
          },
        ],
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
    Bytes,
    @publication.PublicationContract,
    (FixedArray[@publication.CapturedEffectSourceArtifact]) -> Unit,
  ) -> Unit
  // True defers reclamation until the scoped file reader supplies sources.
  with_physical_captured_sources : (
    @publication.PublicationContract,
    (FixedArray[@publication.CapturedEffectSourceArtifact]) -> Unit,
  ) -> Bool
  storage : ClientNodeModelEvidenceStorage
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
) -> Bool {
  let (_, run) = original.run()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard features.length() == 7 &&
    run.effect_material_originals is Some(wire) &&
    @publication_host.read_client_effect_material_journal_packet(wire)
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
) -> Result[EffectSourceRetirementGroup?, @node_journal.HostError] {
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
        ) else {
        return Err(pending)
      }
      Ok(Some({ peers: [], last: true, }))
    }
    @publication_host.TerminalEffectInput(checkpoint) => {
      let (capture_key, capture_reservation) = effect_checkpoint_capture_point(
        checkpoint.checkpoint_cid,
      )
      guard @publication.private_evidence_aad(
          "effect_capture",
          checkpoint.checkpoint_cid,
        )
        is Some(aad) &&
        read_node_private_evidence_bytes(
          rows,
          capture_key,
          capture_reservation,
          aad,
          originals.storage,
          originals.storage.fund,
          selected=Some(run.selection),
        )
        is Ok(capture) &&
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
        let members : Set[String] = Set([])
        for source in sources {
          guard @publication.captured_effect_source_artifact_cid(source) ==
            artifact_cid else {
            continue
          }
          let key = @publication.captured_effect_source_holding_cid(source)
          guard !members.contains(key) &&
            @publication.captured_effect_source_payload_facts(
              source,
              admitted_run.definition,
            )
            is Some(_) &&
            @publication.captured_effect_source_store_authority_cid(source) ==
            scope.store_authority_cid else {
            return Err(pending)
          }
          members.insert(key)
          seen_primary = seen_primary || key == material
          let original = if key == candidate.row.key {
            seen_candidate = true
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
          guard @publication.native_effect_source_custody_record_json(
              admitted_run.definition,
              source,
              custody.request_wire,
              scope.store_authority_cid,
              custody.physical_digest,
              custody.physical_bytes,
              original.custody.cleanup_complete,
              scope.max_record_bytes,
            )
            is Ok(exact) &&
            @utf8.encode(exact) == original.row.body else {
            return Err(pending)
          }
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
          (members.length() > 1) == (found is Some(_)) else {
          return Err(pending)
        }
        Ok({ peers: FixedArray::from_array(peers), last: remaining == 1, })
      }
      let group : Ref[
        Result[EffectSourceRetirementGroup?, @node_journal.HostError],
      ] = Ref(Err(pending))
      fn selected(
        sources : FixedArray[@publication.CapturedEffectSourceArtifact],
      ) {
        group.val = select(sources).map(value => Some(value))
      }
      match capture {
        Some(bytes) =>
          (originals.with_captured_sources)(
            bytes,
            admitted_run.definition,
            selected,
          )
        None => {
          // Only the authenticated Table continuation can request a file
          // read. An absent inline capture remains a custody error.
          guard read_node_effect_checkpoint_continuation(
              rows,
              checkpoint,
              originals.storage,
              selected=Some(run.selection),
            )
            is Ok(continuation) else {
            return Err(pending)
          }
          let wire = @utf8.decode(continuation) catch {
            _ => return Err(pending)
          }
          guard node_effect_has_physical_capture(wire) else {
            return Err(pending)
          }
          // The Host may obtain the scoped file loan outside this Read.
          // A subsequent call repeats admission before any change to custody.
          if (originals.with_physical_captured_sources)(
              admitted_run.definition,
              selected,
            ) {
            return Ok(None)
          }
        }
      }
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
    custody: candidate.row,
    completed_custody: @utf8.encode(completed),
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
  let outcome = journal.commit_run_write(
    rows => {
      guard eligible(rows.record_reader()) else {
        @node_journal.abort_write(pending)
        return None
      }
      Some({
        guards: selected.guards(),
        mutations: [
          {
            target: {
              namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE,
              key: selected.custody.key,
            },
            expected_revision: Some(selected.custody.revision),
            body: selected.completed_custody,
          },
        ],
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
    let loan = rows.record_reader()
    let read = client_bind_node_publication_read(loan, access.fund_body, None)
    read_node_effect_source_custody_original(
      read,
      holding,
      scope.store_authority_cid,
      scope.max_record_bytes,
    ).bind(candidate => {
      if candidate.custody.cleanup_complete ||
        candidate.row.revision == NODE_EFFECT_CUSTODY_PUBLISHED {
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
      ).bind(value => {
        guard value is Some(run) else { return Ok(None) }
        node_effect_source_retirement_group(
          rows, read, candidate, run, scope, originals,
        ).bind(group => {
          guard group is Some(group) else { return Ok(None) }
          prepare_node_effect_source_reclamation(
            read,
            candidate,
            group,
            scope.max_record_bytes,
          ).map(selected => Some((run, group.last, selected)))
        })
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
/// The encrypted Table capture stays available until each original source
/// holding has completed its existing retirement.
#export_name("clientConfirmNodeTableEffectCaptureRetirement")
pub fn client_confirm_node_table_effect_capture_retirement(
  journal : @node_journal.Journal,
  definition : @publication.PublicationContract,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  scope : ClientNodeEffectSourceRetirementScope,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  live : (String) -> Bool,
  stopped : (@publication_host.ClientLocalExecutionOwnerOriginal) -> Bool,
) -> Result[String?, @node_journal.HostError] {
  let pending = node_publication_coded_error("EffectCaptureCleanupPending")
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let loan = rows.record_reader()
    let read = client_bind_node_publication_read(loan, access.fund_body, None)
    let wire = @publication.publication_contract_json(definition)
    let mut original = None
    for source in sources {
      let key = @publication.captured_effect_source_holding_cid(source)
      let candidate = match
        read_node_effect_source_custody_original(
          read,
          key,
          scope.store_authority_cid,
          scope.max_record_bytes,
        ) {
        Ok(value) => value
        Err(cause) => return Err(cause)
      }
      guard candidate.custody.run_wire == wire &&
        candidate.custody.source_wire ==
        @publication.captured_effect_source_artifact_json(source) &&
        @publication.captured_effect_source_payload_facts(source, definition)
        is Some(_) else {
        return Err(pending)
      }
      if !candidate.custody.cleanup_complete {
        return Ok(None)
      }
      if original is None {
        original = Some(candidate.custody)
      }
    }
    guard original is Some(custody) else { return Err(pending) }
    read_node_effect_source_retirement_run(
      loan,
      custody,
      scope.namespace_id,
      scope.authority_scope_cid,
      scope.installed,
      access,
      fund_submission,
      live,
      stopped,
    ).map(run => {
      match run {
        Some({ status: TerminalEffectInput(_), .. }) =>
          @publication.effect_computation_record_holding_cid(
            definition,
            scope.store_authority_cid,
          )
        _ => None
      }
    })
  })
  .bind(result => result)
}
