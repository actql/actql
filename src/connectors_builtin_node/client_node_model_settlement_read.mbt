///|
fn node_model_settlement_state(
  outcome : @model.ModelCallSettlementOutcome,
) -> String {
  match outcome {
    Succeeded => "SavedSuccess"
    Failed => "SavedFailure"
  }
}

///|
pub struct ClientNodeSavedModelSettlement {
  state : String
  original : @model.SavedModelCallSettlement
  bundle : @publication.ModelCaptureBundleRead
  bundle_wire : String
  bundle_cid : String
}

///|
pub struct ClientNodeReadModelCall {
  entry : @model.SavedModelCallEntry
  settlement : ClientNodeSavedModelSettlement?
  stopped : ClientNodeStoppedModelSettlement?
}

///|
struct ClientNodeStoppedModelSettlement {
  request : @publication_host.ClientRequestIdentity
  definition : @publication.PublicationContract
  entry : @publication_host.ClientJournalPhysicalRow
  settlement : @publication_host.ClientJournalPhysicalRow
}

///|
fn read_node_model_settlement_wire(
  rows : @node_journal.ReadRows,
  storage : ClientNodeModelEvidenceStorage,
  location : @model.ModelCallSettlementEvidenceLocation,
  held : Int64,
  observe_reference~ : ((@publication_host.ClientJournalPhysicalExactRow) -> Unit)? = None,
  before_read~ : (Int32) -> Unit = _ => (),
) -> (String, Int32)? {
  guard @publication.private_evidence_aad(location.role, location.cid)
    is Some(aad) &&
    read_node_model_evidence_bytes(
      rows,
      location.holding_cid,
      aad,
      storage,
      needed => (storage.fund)(held + needed),
      observe_reference~,
      before_read~,
    )
    is Some(body) else {
    return None
  }
  let wire = @utf8.decode(body) catch { _ => return None }
  Some((wire, body.length()))
}

///|
fn admit_node_model_settlement_leaf(
  location : @model.ModelCallSettlementEvidenceLocation,
  wire : String,
  bytes : Int32,
  held : Int64,
  fund : (Int64) -> Bool,
) -> (@publication.RunEvidenceValue, Int64)? {
  let nodes = bytes.min(1024)
  guard bytes <= 16384 &&
    @model.quote_model_journal_evidence(bytes, nodes, 20)
    is Some((retained, working)) &&
    fund(held + 2L * bytes.to_int64() + working) &&
    @publication.admit_run_evidence_value(location.role, wire, 16384, nodes, 20)
    is Ok(leaf) &&
    @publication.run_evidence_value_identity(leaf) == location.cid &&
    @publication.run_evidence_value_json(leaf) == wire else {
    return None
  }
  Some((leaf, retained))
}

///|
fn read_node_model_saved_settlement(
  rows : @node_journal.ReadRows,
  run : ClientNodeModelJournalRun,
  scope : @publication.BoundModelInvocationScope,
  call : @publication.RunEvidenceValue,
  slot : Int32,
  entry : @model.SavedModelCallEntry,
  locations : FixedArray[@model.ModelCallSettlementEvidenceLocation],
  evidence : ClientNodeModelEvidenceStorage,
  raw : @publication.RunEvidenceValue?,
  observe_reference~ : ((@publication_host.ClientJournalPhysicalExactRow) -> Unit)? = None,
  before_read~ : (Int32) -> Unit = _ => (),
) -> Result[ClientNodeSavedModelSettlement?, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelSettlementCustodyLost")
  let terminal_failure = locations.length() < 6
  let last = locations.length() - (if terminal_failure { 0 } else { 1 })
  let leaves = Array(capacity=last)
  let mut held = 0L
  for index in 0..<last {
    let location = locations[index]
    guard read_node_model_settlement_wire(
        rows,
        evidence,
        location,
        held,
        observe_reference~,
        before_read~,
      )
      is Some((wire, bytes)) else {
      return Err(unavailable)
    }
    if index == 0 || index == 3 {
      let original = if index == 0 { entry.attempt } else { entry.authority }
      guard location.role == @publication.run_evidence_value_name(original) &&
        location.cid == @publication.run_evidence_value_identity(original) &&
        wire == @publication.run_evidence_value_json(original) else {
        return Err(unavailable)
      }
      leaves.push(original)
    } else {
      guard admit_node_model_settlement_leaf(
          location,
          wire,
          bytes,
          held,
          evidence.fund,
        )
        is Some((leaf, retained)) else {
        return Err(unavailable)
      }
      held += retained
      leaves.push(leaf)
    }
  }
  if terminal_failure {
    guard @publication.check_stopped_model_attempt(
        scope,
        slot,
        leaves[0],
        leaves[1],
        leaves[2],
        leaves[3],
        attachment=leaves.get(4),
      )
      is Ok(_) else {
      return Err(unavailable)
    }
    return Ok(None)
  }
  let location = locations[last]
  guard location.role == "model_capture_bundle" &&
    read_node_model_settlement_wire(
      rows,
      evidence,
      location,
      held,
      observe_reference~,
      before_read~,
    )
    is Some((bundle_wire, bytes)) else {
    return Err(unavailable)
  }
  let nodes = bytes.min(20000)
  guard bytes <= 100000 &&
    @model.quote_model_journal_capture_bundle(bytes, nodes, 100)
    is Some((_, working)) &&
    (evidence.fund)(held + 2L * bytes.to_int64() + working) &&
    @publication.read_model_capture_bundle(
      bundle_wire,
      location.cid,
      100000,
      nodes,
      100,
    )
    is Ok(bundle) else {
    return Err(unavailable)
  }
  match
    @model.verify_saved_model_call_settlement(
      run.compiled,
      run.definition,
      scope,
      entry,
      call,
      leaves,
      bundle,
      raw,
    ) {
    Ok(original) =>
      Ok(
        Some({
          state: node_model_settlement_state(original.outcome),
          original,
          bundle,
          bundle_wire,
          bundle_cid: location.cid,
        }),
      )
    Err(_) => {
      ignore(@publication.release_model_capture_bundle_read(bundle))
      Err(unavailable)
    }
  }
}

///|
pub(all) struct ClientNodeModelRawHolding {
  semantic_cid : String
  holding_cid : String
}

///|
/// Read the authenticated outcome needed to select an existing HTTP holding.
/// Returning this locator supplies no evidence or send authority.
#export_name("clientReadNodeModelSettlementRawHolding")
pub fn client_read_node_model_settlement_raw_holding(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  slot : Int32,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[ClientNodeModelRawHolding?, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelSettlementCustodyLost")
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) &&
    @publication_host.client_local_node_values_publication_binding_originals(
      publisher,
      run.definition,
    )
    is Some((authority, _)) else {
    return Err(unavailable)
  }
  journal
  .read((rows, _) => {
    run.require_current()
    let reader = rows.record_reader()
    guard read_node_model_call_entry_rows(
        run,
        reader,
        scope,
        slot,
        storage.fund,
      )
      is Ok(Some((entry, _))) else {
      return Err(unavailable)
    }
    let key : @publication_host.ClientJournalPhysicalKey = {
      namespace_name: "client_model_call_settlements",
      key: entry.key,
    }
    match
      run.read_row(
        reader,
        key,
        @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES.to_int64(),
      ) {
      Ok(None) => Ok(None)
      Err(_) => Err(unavailable)
      Ok(Some(settlement)) => {
        guard @model.read_model_call_settlement_original(
            run.request,
            run.definition,
            publisher,
            scope,
            slot,
            entry,
            settlement,
            storage.fund,
          )
          is Ok(original) else {
          return Err(unavailable)
        }
        if original.locations.length() < 6 {
          return Ok(None)
        }
        let location = original.locations[2]
        guard location.role == "model_attempt_outcome" &&
          read_node_model_settlement_wire(rows, storage, location, 0L)
          is Some((wire, bytes)) &&
          admit_node_model_settlement_leaf(
            location,
            wire,
            bytes,
            0L,
            storage.fund,
          )
          is Some((outcome, _)) else {
          return Err(unavailable)
        }
        guard @publication.model_attempt_outcome_reported_raw_cid(outcome)
          is Some(semantic_cid) else {
          return Ok(None)
        }
        guard @publication.model_scoped_private_holding_cid(
            run.definition,
            authority,
            @publication.model_invocation_scope_cid(scope),
            slot_cid,
            entry.key,
            1,
            "entered",
            "model_raw_response",
          )
          is Some(holding_cid) else {
          return Err(unavailable)
        }
        Ok(Some({ semantic_cid, holding_cid, }))
      }
    }
  })
  .bind(result => result)
}

///|
pub(all) struct ClientNodeModelAdmittedRawHolding {
  value : @publication.RunEvidenceValue
  retained_bytes : Int64
}

///|
/// Admit the bounded plaintext from the authenticated Raw Store, using the
/// descriptor role's existing wire limit and matching the original locator.
#export_name("clientAdmitNodeModelRawHolding")
pub fn client_admit_node_model_raw_holding(
  wire : String,
  semantic_cid : String,
  fund : (Int64) -> Bool,
) -> Result[ClientNodeModelAdmittedRawHolding, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelSettlementCustodyLost")
  guard @scalar.admit_utf8_length(wire, 8192) is Ok(bytes) &&
    @model.quote_model_journal_evidence(bytes, 128, 8)
    is Some((retained, working)) &&
    fund(retained + working) &&
    @publication.admit_run_evidence_value(
      "model_raw_response", wire, 8192, 128, 8,
    )
    is Ok(value) &&
    @publication.run_evidence_value_identity(value) == semantic_cid &&
    @publication.run_evidence_value_json(value) == wire else {
    return Err(unavailable)
  }
  Ok({ value, retained_bytes: retained, })
}

///|
/// Read the original ordinal, Entry and settlement under one Journal snapshot.
/// A missing settlement leaves the saved pre-send Entry unresolved.
#export_name("clientReadNodeModelCallSlot")
pub fn client_read_node_model_call_slot(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  slot : Int32,
  evidence : ClientNodeModelEvidenceStorage,
  raw : @publication.RunEvidenceValue?,
  before_read : (Int32) -> Unit,
) -> Result[ClientNodeReadModelCall?, @node_journal.HostError] {
  let unavailable = node_model_entry_unavailable()
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @model.prepared_model_call_at(prepared, slot) is Some(call) else {
    return Err(unavailable)
  }
  let mut received_bundle = None
  let result = journal
    .read((rows, _) => {
      run.require_current()
      let reader = rows.record_reader()
      match
        read_node_model_call_entry_rows(run, reader, scope, slot, evidence.fund) {
        Ok(None) => Ok(None)
        Err(issue) => Err(issue)
        Ok(Some((row, entry))) => {
          let key : @publication_host.ClientJournalPhysicalKey = {
            namespace_name: "client_model_call_settlements",
            key: row.key,
          }
          match
            run.read_row(
              reader,
              key,
              @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES.to_int64(),
            ) {
            Ok(None) => Ok(Some({ entry, settlement: None, stopped: None, }))
            Err(_) => Err(unavailable)
            Ok(Some(settlement)) => {
              guard @model.read_model_call_settlement_original(
                  run.request,
                  run.definition,
                  publisher,
                  scope,
                  slot,
                  row,
                  settlement,
                  evidence.fund,
                )
                is Ok(original) else {
                return Err(unavailable)
              }
              read_node_model_saved_settlement(
                rows,
                run,
                scope,
                call,
                slot,
                entry,
                original.locations,
                evidence,
                raw,
                before_read~,
              ).map(value => {
                received_bundle = value.map(saved => saved.bundle)
                let stopped = if value is None {
                  Some({
                    request: run.request,
                    definition: run.definition,
                    entry: row,
                    settlement,
                  })
                } else {
                  None
                }
                Some({ entry, settlement: value, stopped, })
              })
            }
          }
        }
      }
    })
    .bind(result => result)
  if result is Err(_) && received_bundle is Some(bundle) {
    ignore(@publication.release_model_capture_bundle_read(bundle))
  }
  result
}

///|
pub(all) struct ClientNodeRestoredModelCall {
  attempt_cid : String
  state : String
  bundle_cid : String?
  stopped : ClientNodeStoppedModelSettlement?
  original : ClientNodeRestoredModelAttempt?
}

///|
pub(all) struct ClientNodeRestoredModelAttempt {
  attempt_wire : String
  authority_wire : String
  authority_cid : String
  deferred : @model.SavedModelResponseClaim?
}

///|
fn node_model_recovery_response(
  entry : @model.SavedModelCallEntry,
  admission : @model.SavedModelResponseAdmission,
) -> ClientNodeRestoredModelAttempt? {
  let deferred = match admission {
    @model.NoResponseLookup => return None
    @model.ImmediateResponseLookup => None
    @model.DeferredResponseLookup(claim) => Some(claim)
  }
  Some({
    attempt_wire: @publication.run_evidence_value_json(entry.attempt),
    authority_wire: @publication.run_evidence_value_json(entry.authority),
    authority_cid: @publication.run_evidence_value_identity(entry.authority),
    deferred,
  })
}

///|
/// Attach one durable original to a fresh execution. Wait for the original
/// Journal Read to return before restoring the slot; an entered attempt
/// without a saved settlement remains unknown.
#export_name("clientRestoreNodeModelCall")
pub fn client_restore_node_model_call(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  slot : Int32,
  evidence : ClientNodeModelEvidenceStorage,
  raw : @publication.RunEvidenceValue?,
) -> Result[ClientNodeRestoredModelCall?, @node_journal.HostError] {
  client_read_node_model_call_slot(
    journal,
    run,
    prepared,
    publisher,
    slot,
    evidence,
    raw,
    _ => (),
  ).bind(saved => {
    match saved {
      None => Ok(None)
      Some({ entry, stopped: Some(stopped), .. }) =>
        Ok(
          Some({
            attempt_cid: @publication.run_evidence_value_identity(entry.attempt),
            state: "SavedFailure",
            bundle_cid: None,
            stopped: Some(stopped),
            original: None,
          }),
        )
      Some({ entry, settlement: None, .. }) => {
        let unavailable = node_model_entry_unavailable()
        guard @model.prepared_model_scope(prepared) is Some(scope) &&
          @model.read_saved_model_response_admission(
            entry,
            scope,
            slot,
            evidence.fund,
          )
          is Ok(admission) else {
          return Err(unavailable)
        }
        @model.restore_prepared_model_unknown(
          prepared,
          slot,
          entry.attempt,
          entry.authority,
        )
        .map_err(_ => node_model_entry_unavailable())
        .map(_ => {
          Some({
            attempt_cid: @publication.run_evidence_value_identity(entry.attempt),
            state: "EnteredUnknown",
            bundle_cid: None,
            stopped: None,
            original: node_model_recovery_response(entry, admission),
          })
        })
      }
      Some({ entry, settlement: Some(settlement), .. }) => {
        let { outcome, capture, records, attachment, } = settlement.original
        let restored = @model.restore_prepared_model_call(
          prepared,
          slot,
          capture,
          records,
          Some(settlement.bundle),
          attachment,
          settlement=@model.ConfirmedSettlement,
        )
        ignore(
          @publication.release_model_capture_bundle_read(settlement.bundle),
        )
        restored
        .map_err(_ => node_model_entry_unavailable())
        .map(_ => {
          Some({
            attempt_cid: @publication.run_evidence_value_identity(entry.attempt),
            state: node_model_settlement_state(outcome),
            bundle_cid: Some(settlement.bundle_cid),
            stopped: None,
            original: None,
          })
        })
      }
    }
  })
}
