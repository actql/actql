///|
/// The original Run selected by the existing Resource acquisition. The
/// holding still names the same semantic document and original Checkpoint key.
pub struct ClientNodeOriginalModelStatePoint {
  files : ClientNodeModelEvidenceFiles
  cut : ClientNodeModelCutSlotOriginals
  holding_cid : String
  semantic_cid : String
  resource_state_cid : String
  priv park : @publication_host.ClientModelResourcePark
}

///|
pub(all) struct ClientNodeOriginalModelStateOrigin {
  scope : @publication_host.ClientModelReadScope
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  graph : @publication_host.ClientInferPlanGraph
  layout : @publication_host.ClientNodeModelPreparationLayout?
  installation : @check_environment.ModelResponseProfileInstallation
  runtime_artifact_cid : String
  layout_artifact_cid : String
  probability : @check_environment.DecisionProbabilityProfile?
  storage : ClientNodeOriginalModelStorageBinding
}

///|
#export_name("clientNodeOriginalModelStateOriginWire")
pub fn client_node_original_model_state_origin_wire(
  origin : ClientNodeOriginalModelStateOrigin,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @node_journal.HostError] {
  @publication_host.client_model_original_origin_wire(
    origin.scope,
    origin.compiled,
    origin.definition,
    origin.graph,
    origin.layout,
    origin.installation,
    origin.runtime_artifact_cid,
    origin.layout_artifact_cid,
    origin.probability,
    origin.storage.evidence,
    (max_wire_bytes, max_nodes, max_depth),
  ).map_err(_ => {
    node_publication_coded_error("ModelOriginalResourceOriginUnavailable")
  })
}

///|
priv struct NodeOriginalModelStateFile {
  body : Bytes
  reference : @publication_host.ClientJournalPhysicalExactRow
}

///|
/// The checked state bytes and the exact Journal row that located them.
pub struct ClientNodeOriginalModelStateSaved {
  priv selected : ClientNodeOriginalModelStatePoint
  priv file : NodeOriginalModelStateFile
}

///|
/// Derive the holding only after the checked document matches the cut borrowed
/// with this Run. The following Write still compares the exact records and
/// the digest of the supplied document bytes.
fn client_select_node_original_model_state(
  files : ClientNodeModelEvidenceFiles,
  cut : ClientNodeModelCutSlotOriginals,
  document : @publication.ModelOriginalResourceDocument,
  origin : ClientNodeOriginalModelStateOrigin,
  park : @publication_host.ClientModelResourcePark,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientNodeOriginalModelStatePoint, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "OriginalModelStateBindingMismatch",
  )
  guard files.layout is OriginalModelStateFiles &&
    physical_equal(files.journal, cut.journal) &&
    physical_equal(files, origin.storage.files) &&
    client_program_check_infer_original_parked_storage_origin(
      origin.scope,
      origin.compiled,
      origin.definition,
      origin.graph,
      park,
      document,
      origin.layout,
      origin.installation,
      origin.runtime_artifact_cid,
      origin.layout_artifact_cid,
      origin.probability,
      origin.storage.evidence,
    )
    is Ok(_) else {
    return Err(unavailable)
  }
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    cut.scope,
  )
  guard @publication.model_original_resource_origin_field(document, "run_id") ==
    Some(run_id) &&
    @publication.model_original_resource_origin_field(
      document, "run_definition_cid",
    ) ==
    Some(definition_cid) &&
    @publication.model_original_resource_document_identity_for_cut(
      document,
      cut.cut_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Some(identity) &&
    @publication.original_model_state_holding_cid(run_id, identity.document_cid)
    is Some(holding_cid) else {
    return Err(unavailable)
  }
  let selected = {
    files,
    cut,
    holding_cid,
    semantic_cid: identity.document_cid,
    resource_state_cid: identity.resource_state_cid,
    park,
  }
  guard selected.target() is Some(_) else { return Err(unavailable) }
  Ok(selected)
}

///|
fn ClientNodeOriginalModelStatePoint::target(
  self : Self,
) -> @publication_host.ClientJournalPhysicalKey? {
  let run = self.cut.run_row
  guard run.revision >= 0L &&
    @publication_host.client_run_journal_row_original_matches(
      self.cut.run_original,
      run.body,
    ) &&
    self.cut.run_original.resource_state_target(
      self.cut.scope,
      self.holding_cid,
    )
    is Some(target) &&
    target.key ==
    run.key +
    ":" +
    @publication.model_invocation_scope_cid(self.cut.scope) +
    ":" +
    self.holding_cid else {
    return None
  }
  Some(target)
}

///|
fn read_node_original_model_state(
  files : ClientNodeModelEvidenceFiles,
  rows : @node_journal.ReadRows,
  target : @publication_host.ClientJournalPhysicalKey,
  key : Bytes,
  aad : Bytes,
  semantic_cid : String,
  fund : (Int64) -> Bool,
) -> NodeOriginalModelStateFile? {
  let original = Ref(None)
  guard files.read_committed(
      rows,
      target.key,
      files.record_maximum,
      fund,
      observe_reference=Some(row => original.val = Some(row)),
    )
    is Some(envelope) &&
    original.val is Some(reference) &&
    open_node_private_evidence(
      envelope,
      aad,
      key,
      @publication.OriginalModelState,
    )
    is Some(body) &&
    "sha256:" + @sha.hex(body) == semantic_cid else {
    return None
  }
  Some({ body, reference, })
}

///|
/// Retain the file and its independent Store quota under the same Journal
/// Write. The acknowledgement keeps the original storage proof; the cut
/// still needs its own link, invalidation and Resource acknowledgement.
#export_name("clientRetainNodeOriginalModelState")
pub fn client_retain_node_original_model_state(
  files : ClientNodeModelEvidenceFiles,
  selected : ClientNodeOriginalModelStatePoint,
  key : Bytes,
  body : Bytes,
  max_reservations : Int64,
  fund : (Int64) -> Bool,
  current : () -> Unit,
) -> @publication_host.ClientJournalCommitObservation[
  @publication_host.ClientJournalOriginalDataStamp,
  @node_journal.HostError,
  @node_journal.HostError,
  @node_journal.HostError,
] {
  let unavailable = node_publication_coded_error(
    "OriginalModelStateBindingMismatch",
  )
  guard files.layout is OriginalModelStateFiles &&
    physical_equal(files, selected.files) &&
    key.length() == 32 &&
    selected.target() is Some(target) else {
    return Unavailable(unavailable)
  }
  retain_node_original_model_state_at(
    files,
    selected.cut.run_row,
    target,
    selected.semantic_cid,
    key,
    body,
    max_reservations,
    bytes => fund(selected.cut.retained_bytes + bytes),
    current,
    originals_current=rows => selected.cut.model_originals_current(rows),
  )
}

///|
fn retain_node_original_model_state_at(
  files : ClientNodeModelEvidenceFiles,
  run : @publication_host.ClientJournalPhysicalRow,
  target : @publication_host.ClientJournalPhysicalKey,
  semantic_cid : String,
  key : Bytes,
  body : Bytes,
  max_reservations : Int64,
  fund : (Int64) -> Bool,
  current : () -> Unit,
  originals_current~ : (@node_journal.ReadRows) -> Bool = _ => true,
) -> @publication_host.ClientJournalCommitObservation[
  @publication_host.ClientJournalOriginalDataStamp,
  @node_journal.HostError,
  @node_journal.HostError,
  @node_journal.HostError,
] {
  let unavailable = node_publication_coded_error(
    "OriginalModelStateBindingMismatch",
  )
  let extent = @publication.OriginalModelState
  guard @publication.private_evidence_record_bytes(body.length(), extent~)
    is Some(bytes) else {
    return Unavailable(node_publication_coded_error("PublicationObjectLimit"))
  }
  guard @publication.original_model_state_evidence_aad(semantic_cid)
    is Some(aad) &&
    "sha256:" + @sha.hex(body) == semantic_cid else {
    return Unavailable(unavailable)
  }
  let write = files.begin()
  let outcome = files.journal.commit_run_write(
    rows => {
      let read = delivery_read_loan(rows)
      guard read.matches_exact("client_runs", run.key, run.revision, run.body) &&
        originals_current(read) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      if !rows.record_reader().matches(target.namespace_name, target.key, None) {
        guard read_node_original_model_state(
            files, read, target, key, aad, semantic_cid, fund,
          )
          is Some(saved) &&
          saved.body == body else {
          @node_journal.abort_write(unavailable)
          return None
        }
        return None
      }
      let retained = bytes.to_int64()
      let working = 4L * body.length().to_int64() + 2L * retained + 512L
      guard files.reserve(rows, (retained, 1L), max_reservations, fund=() => {
          fund(retained + working)
        })
        is Ok(_) else {
        @node_journal.abort_write(
          node_publication_coded_error("PublicationStoreCapacity"),
        )
        return None
      }
      guard seal_node_private_evidence_bytes(key, aad, body, extent~)
        is Some(envelope) &&
        envelope.length() == bytes &&
        write.stage(target.key, envelope) is Ok(reference) &&
        write.seal() is Ok(_) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      Some({
        guards: [],
        mutations: [{ target, expected_revision: None, body: reference, }],
        exact_replacement: None,
      })
    },
    current,
  )
  match outcome {
    Committed(_) => write.finish(KeepCommittedEvidenceFiles)
    Conflict(_) | DefinitelyNotCommitted(_) | Unavailable(_) =>
      write.finish(DiscardUncommittedEvidenceFiles)
    OutcomeUnknown(_, _) => ()
  }
  outcome
}

///|
#export_name("clientReadNodeOriginalModelState")
pub fn client_read_node_original_model_state(
  files : ClientNodeModelEvidenceFiles,
  selected : ClientNodeOriginalModelStatePoint,
  key : Bytes,
  fund : (Int64) -> Bool,
  current : () -> Unit,
) -> Result[ClientNodeOriginalModelStateSaved, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "OriginalModelStateBindingMismatch",
  )
  guard files.layout is OriginalModelStateFiles &&
    physical_equal(files, selected.files) &&
    key.length() == 32 &&
    selected.target() is Some(target) &&
    @publication.original_model_state_evidence_aad(selected.semantic_cid)
    is Some(aad) else {
    return Err(unavailable)
  }
  files.journal
  .read((rows, _) => {
    current()
    let run = selected.cut.run_row
    guard rows.matches_exact("client_runs", run.key, run.revision, run.body) &&
      selected.cut.model_originals_current(rows) else {
      return Err(unavailable)
    }
    match
      read_node_original_model_state(
        files,
        rows,
        target,
        key,
        aad,
        selected.semantic_cid,
        bytes => fund(selected.cut.retained_bytes + bytes),
      ) {
      Some(file) => {
        current()
        Ok({ selected, file, })
      }
      None => Err(unavailable)
    }
  })
  .bind(result => result)
}

///|
#export_name("clientNodeOriginalModelStateSavedBody")
pub fn client_node_original_model_state_saved_body(
  saved : ClientNodeOriginalModelStateSaved,
) -> Bytes {
  saved.file.body
}

///|
/// Reopen the exact encrypted file only once the state Write has returned an
/// acknowledgement. Finding its row after an unknown return is insufficient.
#export_name("clientSaveNodeOriginalModelState")
pub fn client_save_node_original_model_state(
  cut : ClientNodeModelCutSlotOriginals,
  origin : ClientNodeOriginalModelStateOrigin,
  park : @publication_host.ClientModelResourcePark,
  key : Bytes,
  origin_wire : String,
  state_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_reservations : Int64,
  fund : (Int64) -> Bool,
  current : () -> Unit,
) -> Result[ClientNodeOriginalModelStateSaved, @node_journal.HostError] {
  let binding = origin.storage
  let files = binding.files
  let unavailable = node_publication_coded_error(
    "OriginalModelStateBindingMismatch",
  )
  guard @publication.encode_model_original_resource_document(
      origin_wire,
      state_wire,
      cut.cut_wire,
      "parked",
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Ok(wire) &&
    @publication.read_model_original_resource_document(
      wire, max_wire_bytes, max_nodes, max_depth,
    )
    is Ok(document) else {
    return Err(unavailable)
  }
  let selected = match
    client_select_node_original_model_state(
      files, cut, document, origin, park, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(selected) => selected
    Err(issue) => return Err(issue)
  }
  let body = @utf8.encode(wire)
  client_model_resource_cut_write_ack(
    client_retain_node_original_model_state(
      files, selected, key, body, max_reservations, fund, current,
    ),
    "ModelOriginalStateOutcomeUnknown",
  )
  .bind(_ => {
    client_read_node_original_model_storage(binding, files, key, current)
  })
  .bind(_ => {
    client_read_node_original_model_state(files, selected, key, fund, current)
  })
}
