///|
priv struct ClientNodeModelResourceCutWrite {
  saved : ClientNodeOriginalModelStateSaved
  transition : @publication_host.ClientModelResourceCutTransition
}

///|
/// Both present and absent originals matter while this Model scope is parked.
pub struct ClientNodeModelCutSlotOriginals {
  journal : @node_journal.Journal
  run_row : @publication_host.ClientJournalPhysicalRow
  run_original : @publication_host.ClientRunJournalRowOriginal
  scope : @publication.BoundModelInvocationScope
  cut_wire : String
  present : FixedArray[@publication_host.ClientJournalPhysicalExactRow]
  absent : FixedArray[@publication_host.ClientJournalPhysicalKey]
  retained_bytes : Int64
}

///|
pub(all) struct ClientNodeModelCutEvidence {
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding
  input_storage : ClientNodeModelEvidenceStorage
  settlement_storage : ClientNodeModelEvidenceStorage
  raw : (Int32) -> @publication.RunEvidenceValue?
}

///|
fn node_model_cut_absences_current(
  reader : @node_sqlite.SqliteRecordLoan,
  absent : FixedArray[@publication_host.ClientJournalPhysicalKey],
) -> Bool {
  absent.all(point => reader.matches(point.namespace_name, point.key, None))
}

///|
fn ClientNodeModelCutSlotOriginals::model_originals_current(
  self : Self,
  rows : @node_journal.ReadRows,
) -> Bool {
  self.present.all(original => {
    rows.matches_exact(
      original.namespace_name,
      original.row.key,
      original.row.revision,
      original.row.body,
    )
  }) &&
  node_model_cut_absences_current(rows.record_reader(), self.absent)
}

///|
fn node_model_cut_slot_original_cost(count : Int32) -> Int64? {
  @execution.preparation_representation_cost({
    record_headers: 6L + 5L * count.to_int64(),
    reference_slots: 12L + 12L * count.to_int64(),
    scalar_words: 12L + 8L * count.to_int64(),
    owned_utf16_units: 512L + 342L * count.to_int64(),
    // Each ordinal pointer can still be live while the Entry is read.
    owned_wire_bytes: 71L * count.to_int64(),
  })
}

///|
/// Borrow one original snapshot of the Run, Scope index, fixed-input
/// references and each Scope's Entries and settlements. The cut document
/// projects only the selected Scope. The other originals still fence it.
#export_name("clientCaptureNodeModelCutSlotOriginals")
pub fn client_capture_node_model_cut_slot_originals(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  evidence : ClientNodeModelCutEvidence,
) -> Result[ClientNodeModelCutSlotOriginals, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ModelOriginalCurrentCutUnavailable",
  )
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @model.prepared_model_call_count(prepared) is Some(count) else {
    return Err(unavailable)
  }
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  guard @publication.publication_contract_identity(run.definition) ==
    definition_cid &&
    physical_equal(
      evidence.input_storage.files,
      evidence.settlement_storage.files,
    ) &&
    physical_equal(evidence.input_storage.files.journal, journal) &&
    node_model_cut_slot_original_cost(count) is Some(overhead) &&
    @execution.preparation_representation_cost({
      record_headers: 2L,
      reference_slots: 6L,
      scalar_words: 1L,
      owned_utf16_units: 71L,
      owned_wire_bytes: MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
    })
    is Some(reference_cost) &&
    (run.fund_body)(overhead) else {
    return Err(unavailable)
  }
  journal
  .read((rows, _) => {
    run.require_current()
    let reader = rows.record_reader()
    let mut retained = overhead
    let funded = {
      ..run,
      fund_body: bytes => (run.fund_body)(retained + bytes),
    }
    let input_storage = {
      ..evidence.input_storage,
      fund: bytes => (evidence.input_storage.fund)(retained + bytes),
    }
    let settlement_storage = {
      ..evidence.settlement_storage,
      fund: bytes => (evidence.settlement_storage.fund)(retained + bytes),
    }
    let run_key : @publication_host.ClientJournalPhysicalKey = {
      namespace_name: "client_runs",
      key: @publication_host.client_request_scope_cid(run.request),
    }
    guard funded.read_row(
        reader,
        run_key,
        @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      )
      is Ok(Some(run_row)) &&
      @publication_host.retain_client_run_journal_row_original(
        run_row.body,
        run.request,
        run.definition,
        require_retained_identity=true,
        before_construction=Some(stage => {
          client_fund_node_run_journal_decode(stage, run.fund_run)
        }),
      )
      is Ok(run_original) else {
      return Err(unavailable)
    }
    retained += run_row.body.length().to_int64()
    guard node_model_scope_index_point(reader, definition_cid, funded.fund_body)
      is Ok(Some(index)) &&
      @model.read_model_scope_index(index.revision, index.body)
      is Some(locations) &&
      locations.iter().find_first(item => item.scope_cid == scope_cid)
      is Some(location) else {
      return Err(unavailable)
    }
    retained += index.body.length().to_int64()
    let present : Array[@publication_host.ClientJournalPhysicalExactRow] = [
      {
        namespace_name: node_model_scope_index_namespace,
        row: {
          key: definition_cid,
          revision: index.revision,
          body: index.body,
        },
      },
    ]
    let absent = Array(capacity=count)
    let slots : Array[@publication.ModelJournalCutSlot] = Array(capacity=count)
    let on_reference = reference => {
      let next = retained + reference_cost
      if !(run.fund_body)(next) {
        @node_journal.abort_write(unavailable)
      }
      retained = next
      present.push(reference)
    }
    for item in locations {
      let selected = item.scope_cid == scope_cid
      let receipt : @publication_host.ClientModelCapturedInputReceipt = {
        owner_id: "model-" + run_id,
        cid: item.input_cid,
        run_id,
        run_definition_cid: definition_cid,
      }
      guard receipt.aad() is Some(aad) &&
        read_node_model_captured_input_original(
          rows,
          receipt,
          aad,
          input_storage,
          input_storage.fund,
          observe_reference=Some(on_reference),
        )
        is Some(input) &&
        node_admit_captured_resume_scope(input, item.scope_cid, receipt)
        is Some(current_scope) else {
        return Err(unavailable)
      }
      let scope_count = @publication.model_invocation_scope_slots(current_scope).length()
      if !selected {
        guard node_model_cut_slot_original_cost(scope_count) is Some(cost) &&
          (run.fund_body)(retained + cost) else {
          return Err(unavailable)
        }
        retained += cost
      }
      for slot in 0..<scope_count {
        let ordinal = @model.model_call_entry_journal_ordinal_key(
          current_scope, slot,
        )
        match
          read_node_model_call_entry_point(funded, reader, current_scope, slot) {
          Ok(None) => {
            absent.push(ordinal)
            if selected {
              slots.push(@publication.CutUnsent)
            }
          }
          Ok(Some((pointer, entry))) => {
            retained += entry.body.length().to_int64()
            guard @model.read_saved_model_call_entry(
                current_scope,
                slot,
                run.request,
                entry,
                settlement_storage.fund,
              )
              is Ok(original_entry) else {
              return Err(unavailable)
            }
            present.push({
              namespace_name: ordinal.namespace_name,
              row: pointer,
            })
            present.push({
              namespace_name: "client_model_call_originals",
              row: entry,
            })
            let settlement : @publication_host.ClientJournalPhysicalKey = {
              namespace_name: "client_model_call_settlements",
              key: entry.key,
            }
            match
              funded.read_row(
                reader,
                settlement,
                @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES.to_int64(),
              ) {
              Ok(None) => {
                absent.push(settlement)
                if selected {
                  slots.push(
                    @publication.CutEntered(1L, original_entry.identity_cid),
                  )
                }
              }
              Ok(Some(row)) => {
                retained += row.body.length().to_int64()
                guard @model.read_model_call_settlement_original(
                    run.request,
                    run.definition,
                    evidence.publisher,
                    current_scope,
                    slot,
                    entry,
                    row,
                    settlement_storage.fund,
                  )
                  is Ok(index) else {
                  return Err(unavailable)
                }
                present.push({ namespace_name: settlement.namespace_name, row, })
                if !selected {
                  continue
                }
                guard @model.prepared_model_call_at(prepared, slot)
                  is Some(call) else {
                  return Err(unavailable)
                }
                let settlement_evidence = match
                  read_node_model_saved_settlement(
                    rows,
                    run,
                    scope,
                    call,
                    slot,
                    original_entry,
                    index.locations,
                    settlement_storage,
                    (evidence.raw)(slot),
                    observe_reference=Some(on_reference),
                  ) {
                  Ok(value) => value
                  Err(cause) => return Err(cause)
                }
                let outcome = settlement_evidence.map(saved => {
                  saved.original.outcome
                })
                if settlement_evidence is Some(saved) {
                  ignore(
                    @publication.release_model_capture_bundle_read(saved.bundle),
                  )
                }
                guard @model.quote_model_journal_evidence(
                    @model.MODEL_CALL_SETTLEMENT_INDEX_BYTES,
                    48,
                    4,
                  )
                  is Some((identity_retained, identity_work)) &&
                  (settlement_storage.fund)(identity_retained + identity_work) &&
                  index.identity_facts(original_entry, outcome) is Some(facts) &&
                  @publication_host.client_seal_model_journal_settlement_identity(
                    facts,
                  )
                  is Ok(identity) else {
                  return Err(unavailable)
                }
                slots.push(
                  @publication.CutSettled(
                    1L,
                    original_entry.identity_cid,
                    facts.state,
                    @publication.run_evidence_value_identity(identity),
                  ),
                )
              }
              Err(_) => return Err(unavailable)
            }
          }
          Err(_) => return Err(unavailable)
        }
      }
    }
    guard run_original.resource_cut_data(
        run_row,
        scope,
        location.input_cid,
        FixedArray::from_array(slots),
        funded.fund_body,
      )
      is Some(cut) &&
      run_original.resource_cut_target(scope) is Some(target) else {
      return Err(unavailable)
    }
    let maximum = target.max_body_bytes.to_int()
    let nodes = 7 * count + 20
    let depth = 4
    // Keep the original projection alongside the normalization and writer.
    let projection_bytes = 2048L * count.to_int64() + 4096L
    guard (funded.fund_body)(2L * projection_bytes) else {
      return Err(unavailable)
    }
    let cut_wire = try {
      let canonical = @identity.from_json(
        cut,
        nodes,
        depth,
        maximum,
        data_keys=true,
      )
      let bytes = @identity.measure_value(canonical, maximum, nodes, depth)
      guard @encode.text_writer_live_key_inventory(bytes, 0, depth)
        is Some(writer) &&
        @execution.preparation_representation_cost({
          record_headers: writer.record_headers,
          reference_slots: writer.reference_slots,
          scalar_words: writer.scalar_words,
          owned_utf16_units: writer.owned_utf16_units,
          owned_wire_bytes: 0L,
        })
        is Some(writer_bytes) &&
        (funded.fund_body)(2L * projection_bytes + writer_bytes) else {
        return Err(unavailable)
      }
      @identity.stringify_value(canonical, bytes, nodes, depth)
    } catch {
      _ => return Err(unavailable)
    }
    retained += 2L * cut_wire.length().to_int64()
    Ok({
      journal,
      run_row,
      run_original,
      scope,
      cut_wire,
      present: FixedArray::from_array(present),
      absent: FixedArray::from_array(absent),
      retained_bytes: retained,
    })
  })
  .bind(result => result)
}

///|
/// Borrow the projected data without re-reading the Run or its Model records.
#export_name("clientNodeModelResourceCutData")
pub fn client_node_model_resource_cut_data(
  original : ClientNodeModelCutSlotOriginals,
) -> String {
  original.cut_wire
}

///|
/// Invoked by the combined Store after staging, while the same SQLite Write
/// is open. Keep one saved cut at a time and use its original point reads.
#export_name("clientCheckNodeModelResourceCutsBeforeCommit")
pub fn client_check_node_model_resource_cuts_before_commit(
  rows : @node_journal.ReadRows,
  maximum_records : Int32,
) -> Unit {
  let reader = rows.record_reader()
  let cut_namespace = @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE
  let maximum = @publication_host.CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES.to_int64()
  let changed = node_publication_coded_error(
    "ModelOriginalCurrentCutInvalidationRequired",
  )
  let run_scope_holding_key_bytes = 3 * @model.MODEL_SCOPE_INDEX_CID_BYTES + 2
  let page_length = 16
  let read = (target : @publication_host.ClientJournalPhysicalKey) => {
    reader
    .read(target.namespace_name, target.key, maximum, _ => true)
    .map(row => {
      row.map(point => {
        let original : @publication_host.ClientJournalPhysicalRow = {
          key: target.key,
          revision: point.revision,
          body: point.body,
        }
        original
      })
    })
    .map_err(_ => ())
  }
  let mut after = ""
  let mut seen = 0L
  while true {
    let keys = reader.keys_after_except_initial_shape(
      cut_namespace,
      after,
      page_length,
      run_scope_holding_key_bytes,
      run_scope_holding_key_bytes,
      MODEL_EVIDENCE_FILE_REFERENCE_BYTES,
    )
    let count = keys.length()
    if seen + count.to_int64() > maximum_records.to_int64() {
      @node_journal.abort_write(changed)
      return
    }
    for key in keys {
      guard read({ namespace_name: cut_namespace, key, }) is Ok(Some(row)) &&
        @publication_host.client_model_resource_cut_precommit_current(
          row,
          read,
          _ => true,
        ) else {
        @node_journal.abort_write(changed)
        return
      }
    }
    if count < page_length {
      return
    }
    after = keys[count - 1]
    seen += count.to_int64()
  }
}

///|
/// Apply the Common cut plan in the original combined Journal. A result with
/// no acknowledgement stamp can identify a saved write, but it cannot release
/// a parked Resource or authorize a send.
fn client_commit_node_model_resource_cut(
  journal : @node_journal.Journal,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  original : ClientNodeModelResourceCutWrite,
  resumption : ClientNodeModelEntryResume?,
) -> @publication_host.ClientJournalCommitObservation[
  @publication_host.ClientJournalOriginalDataStamp,
  @node_journal.HostError,
  @node_journal.HostError,
  @node_journal.HostError,
] {
  let unavailable = node_publication_coded_error(
    "ModelOriginalCurrentCutUnavailable",
  )
  journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      let selected = original.saved.selected.cut
      guard selected.run_row.key ==
        @publication_host.client_request_scope_cid(run.request) &&
        original.transition.resource_state_cid ==
        original.saved.selected.resource_state_cid &&
        @model.prepared_model_scope(prepared) is Some(scope) &&
        physical_equal(journal, selected.journal) &&
        @publication.model_invocation_scope_cid(selected.scope) ==
        @publication.model_invocation_scope_cid(scope) &&
        node_model_cut_absences_current(reader, selected.absent) &&
        selected.run_original.resource_cut_target(scope) is Some(target) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      if resumption is Some(selected) &&
        !selected.lease.identifies(
          selected.claim,
          selected.intent_id,
          selected.checkpoint_cid,
          selected.resolution_cid,
        ) {
        @node_journal.abort_write(unavailable)
        return None
      }
      let funded = {
        ..run,
        fund_body: bytes => (run.fund_body)(selected.retained_bytes + bytes),
      }
      guard funded.read_row(reader, target.key, target.max_body_bytes)
        is Ok(previous) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      let prior_bytes = previous
        .map(row => row.body.length().to_int64())
        .unwrap_or(0L)
      match
        @publication_host.prepare_client_model_resource_cut_write(
          selected.run_row,
          selected.run_original,
          scope,
          previous,
          original.transition,
          resumption.map(selected => (selected.lease, (selected.clock)())),
          bytes => (funded.fund_body)(prior_bytes + bytes),
          cut_originals=selected.present + [original.saved.file.reference],
          cut_absences=selected.absent,
        ) {
        Ok(plan) => Some(plan)
        Err(CutResumeClaimStale) => {
          @node_journal.abort_write(
            node_publication_coded_error("ResumeClaimStale"),
          )
          None
        }
        Err(InvalidCutOriginal) => {
          @node_journal.abort_write(unavailable)
          None
        }
      }
    },
    () => run.require_current(),
  )
}
