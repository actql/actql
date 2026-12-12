///|
type NodeModelInputReceipt = @publication_host.ClientModelCapturedInputReceipt

///|
pub(all) struct ClientNodeModelInputRun {
  current : () -> Bool
  fund_body : (Int64) -> Bool
  fund_run : ClientNodeJournalDecodeFunding
  max_reservations : Int64
}

///|
fn model_captured_input_key(
  definition_cid : String,
  input_cid : String,
) -> String {
  "captured-input:" + definition_cid + ":" + input_cid
}

///|
fn read_node_model_captured_input_original(
  rows : @node_journal.ReadRows,
  receipt : NodeModelInputReceipt,
  aad : Bytes,
  storage : ClientNodeModelEvidenceStorage,
  cover : (Int64) -> Bool,
  observe_reference~ : ((@publication_host.ClientJournalPhysicalExactRow) -> Unit)? = None,
  on_corrupt~ : () -> Unit = () => (),
) -> Bytes? {
  guard read_node_model_evidence_bytes(
      rows,
      model_captured_input_key(receipt.run_definition_cid, receipt.cid),
      aad,
      storage,
      cover,
      extent=@publication.ModelInput,
      observe_reference~,
      on_corrupt~,
    )
    is Some(body) else {
    return None
  }
  let original = @publication_host.client_model_captured_input_receipt(
    receipt.run_id,
    receipt.run_definition_cid,
    body,
  )
  if original.cid == receipt.cid {
    Some(body)
  } else {
    None
  }
}

///|
#export_name("clientRetainNodeModelCapturedInput")
pub fn client_retain_node_model_captured_input(
  journal : @node_journal.Journal,
  first : @publication_host.ClientLocalNodeModelJournalOriginal,
  prepared : @model.ModelPreparedCallSet,
  run : ClientNodeModelInputRun,
  storage : ClientNodeModelEvidenceStorage,
  run_id : String,
  run_definition_cid : String,
  wire : String,
) -> Result[NodeModelInputReceipt, @node_journal.HostError] {
  let invalid = node_publication_coded_error("InvalidModelInputCustody")
  guard @model.prepared_model_scope(prepared) is Some(scope) else {
    return Err(invalid)
  }
  let (scope_run, scope_definition, _) = @publication.model_invocation_scope_run(
    scope,
  )
  guard scope_run == run_id && scope_definition == run_definition_cid else {
    return Err(invalid)
  }
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  guard @publication_host.client_model_captured_input_extent(wire)
    is Some(bytes) &&
    @publication.private_evidence_record_bytes(
      bytes,
      extent=@publication.ModelInput,
    )
    is Some(quoted) &&
    quoted <= storage.max_record_bytes else {
    return Err(invalid)
  }
  let extent = quoted.to_int64()
  let plain = bytes.to_int64()
  let peak = 4L * plain + 3L * extent + 512L
  guard (storage.fund)(peak) else { return Err(invalid) }
  let body = @utf8.encode(wire)
  let receipt = @publication_host.client_model_captured_input_receipt(
    run_id, run_definition_cid, body,
  )
  guard receipt.aad() is Some(aad) else { return Err(invalid) }
  let key = model_captured_input_key(receipt.run_definition_cid, receipt.cid)
  let target : NodeModelQuota = {
    namespace_name: model_evidence_namespace,
    key,
  }
  let files = storage.files.begin()
  let outcome = journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      let run_key = @publication_host.client_model_captured_input_run_key(first)
      guard client_bind_node_publication_read(reader, run.fund_body, None).point(
          run_key.namespace_name,
          run_key.key,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(original)) &&
        @publication_host.client_model_captured_input_matches_run(
          first,
          run_id,
          run_definition_cid,
          original,
          value => client_fund_node_run_journal_decode(value, run.fund_run),
        ) &&
        node_model_scope_index_point(reader, run_definition_cid, run.fund_body)
        is Ok(prior) else {
        @node_journal.abort_write(invalid)
        return None
      }
      let index = match
        @model.prepare_model_scope_index_append(
          prior.map(row => (row.revision, row.body)),
          { scope_cid, input_cid: receipt.cid, },
          run.fund_body,
        ) {
        Ok(Some(index)) => index
        Ok(None) => {
          if read_node_model_captured_input_original(
              delivery_read_loan(rows),
              receipt,
              aad,
              storage,
              needed => plain + needed <= peak || (storage.fund)(plain + needed),
            )
            is None {
            @node_journal.abort_write(invalid)
          }
          return None
        }
        Err(_) => {
          @node_journal.abort_write(invalid)
          return None
        }
      }
      guard reader.matches(model_evidence_namespace, key, None) &&
        storage.files.reserve(rows, (extent, 1L), run.max_reservations) is Ok(_) &&
        seal_node_private_evidence_bytes(
          storage.key,
          aad,
          body,
          extent=@publication.ModelInput,
        )
        is Some(encrypted) &&
        files.stage(key, encrypted) is Ok(reference) &&
        files.seal() is Ok(_) else {
        @node_journal.abort_write(invalid)
        return None
      }
      Some({
        guards: [],
        mutations: [
          { target, expected_revision: None, body: reference, },
          {
            target: {
              namespace_name: node_model_scope_index_namespace,
              key: run_definition_cid,
            },
            expected_revision: prior.map(row => row.revision),
            body: index,
          },
        ],
        exact_replacement: None,
      })
    },
    () => if !(run.current)() { @node_journal.abort_write(invalid) },
  )
  match outcome {
    Committed(_) => {
      files.finish(KeepPublishedEvidenceFiles)
      Ok(receipt)
    }
    Conflict(cause) | Unavailable(cause) | DefinitelyNotCommitted(cause) => {
      files.finish(RemovePublishedEvidenceFiles)
      Err(cause)
    }
    OutcomeUnknown(_, Some(cause)) => Err(cause)
    OutcomeUnknown(_, None) => Err(invalid)
  }
}

///|
#export_name("clientReadNodeModelCapturedInput")
pub fn client_read_node_model_captured_input(
  journal : @node_journal.Journal,
  receipt : NodeModelInputReceipt,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[Bytes, @node_journal.HostError] {
  let invalid = node_publication_coded_error("InvalidModelInputCustody")
  guard receipt.aad() is Some(aad) else { return Err(invalid) }
  let mut corrupt = false
  journal
  .read((rows, _) => {
    read_node_model_captured_input_original(
      rows,
      receipt,
      aad,
      storage,
      storage.fund,
      on_corrupt=() => corrupt = true,
    )
  })
  .bind(value => {
    match value {
      Some(bytes) => Ok(bytes)
      None if corrupt =>
        Err(node_publication_coded_error("PublicationObjectCorrupt"))
      None => Err(invalid)
    }
  })
}
