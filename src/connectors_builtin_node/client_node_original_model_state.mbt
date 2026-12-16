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
  if files.original_file_close is Some(_) {
    return Unavailable(
      node_publication_coded_error("PublicationStoreCleanupPending"),
    )
  }
  if files.state is EvidenceFilesCleanupPending {
    return Unavailable(node_model_evidence_file_failure())
  }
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
        envelope.length() == bytes else {
        @node_journal.abort_write(unavailable)
        return None
      }
      let reference = match write.stage(target.key, envelope) {
        Ok(reference) => reference
        Err(cause) => {
          let failure = if files.original_file_close is Some(_) {
            cause
          } else {
            unavailable
          }
          @node_journal.abort_write(failure)
          return None
        }
      }
      guard write.seal() is Ok(_) else {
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
    Committed(_) => write.finish(KeepPublishedEvidenceFiles)
    Conflict(_) | DefinitelyNotCommitted(_) | Unavailable(_) =>
      write.finish(RemovePublishedEvidenceFiles)
    OutcomeUnknown(_, _) => ()
  }
  outcome
}

///|
extern "js" fn remove_empty_model_state_reservation(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
) -> Unit =
  #|(rows, namespace, bytes, objects) => {
  #|  rows.removeReservation({namespace, key: 'store'}, {bytes, objects});
  #|  rows.removeNamespaceUsage(namespace, {bytes, objects, reservations: 1n});
  #|}

///|
fn release_original_model_state_capacity(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
) -> Bool {
  guard read_node_journal_capacity(rows, namespace_name) is Some(usage) &&
    !usage.records_present &&
    !usage.payload_bytes_present &&
    usage.total > 0L &&
    usage.in_namespace is Some(previous) &&
    previous.count == 1L &&
    previous.objects >= objects &&
    previous.bytes >= bytes &&
    observe_node_model_scope(delivery_read_loan(rows), {
      namespace_name,
      key: "store",
    })
    is Some(reservation) &&
    reservation.bytes == previous.bytes &&
    reservation.objects == previous.objects else {
    return false
  }
  let remaining_bytes = previous.bytes - bytes
  let remaining_objects = previous.objects - objects
  guard (remaining_bytes == 0L) == (remaining_objects == 0L) else {
    return false
  }
  let next = if remaining_objects == 0L {
    None
  } else {
    Some((remaining_bytes, remaining_objects))
  }
  guard @capacity_arithmetic.journal_reservation_totals_after(
      (previous.count, previous.bytes, previous.objects),
      Some((previous.bytes, previous.objects)),
      next,
    )
    is Ok((next_count, next_bytes, next_objects)) else {
    return false
  }
  if remaining_objects == 0L {
    remove_empty_model_state_reservation(
      rows,
      namespace_name,
      previous.bytes,
      previous.objects,
    )
    advance_node_delivery_total(rows, usage.total, usage.total - 1L)
  } else {
    replace_node_journal_reservation(
      rows,
      namespace_name,
      "store",
      previous.bytes,
      previous.objects,
      next_bytes,
      next_objects,
    )
    advance_node_delivery_namespace_usage(
      rows,
      namespace_name,
      previous.bytes,
      previous.objects,
      1L,
      next_bytes,
      next_objects,
      next_count,
    )
  }
  true
}

///|
const ORIGINAL_MODEL_RETIREMENT_PAGE = 16

///|
pub(all) enum ClientNodeOriginalModelRetirementFileLoan {
  NoOriginalModelFiles
  OriginalModelCleanupRemaining
  OriginalModelFiles(ClientNodeModelEvidenceFiles)
}

///|
/// Resume only the existing physical cleanup witnesses under the current
/// Publisher owner. The Provider still has to admit its own Store bootstrap.
#export_name("clientBorrowNodeOriginalModelRetirementFiles")
pub fn client_borrow_node_original_model_retirement_files(
  files : ClientNodeModelEvidenceFiles,
  fund : (Int64) -> Bool,
  current : () -> Unit,
  existing : ClientNodeModelEvidenceFiles?,
  retain : (ClientNodeModelEvidenceFiles) -> Unit,
) -> Result[ClientNodeOriginalModelRetirementFileLoan, @node_journal.HostError] {
  @node_journal.attempt(() => {
    current()
    if !(files.layout is OriginalModelStateFiles) {
      @node_journal.abort_write(node_model_evidence_file_failure())
    }
    files.require_recovery_directory_closed()
    if existing is Some(original) {
      if !physical_equal(original, files) {
        @node_journal.abort_write(node_model_evidence_file_failure())
      }
      return OriginalModelFiles(files)
    }
    if !model_evidence_directory_exists(files.root) {
      return NoOriginalModelFiles
    }
    assert_original_model_state_file_layout(files.root)
    if !model_evidence_directory_exists(files.pending()) {
      return NoOriginalModelFiles
    }
    if !files.recover(
        page=Some(ORIGINAL_MODEL_RETIREMENT_PAGE.to_int64()),
        fund~,
      ) {
      return OriginalModelCleanupRemaining
    }
    files.state = EvidenceFilesReady
    retain(files)
    OriginalModelFiles(files)
  })
}

///|
/// Keep a failed physical cut fenced when the Provider later takes its loan.
#export_name("clientCheckNodeOriginalModelRetirementFiles")
pub fn client_check_node_original_model_retirement_files(
  files : ClientNodeModelEvidenceFiles,
) -> Result[Unit, @node_journal.HostError] {
  if files.state is EvidenceFilesReady && files.recovery_directory is None {
    Ok(())
  } else {
    Err(node_model_evidence_file_failure())
  }
}

///|
/// The retained Scope index is present before a holding can be written. Its
/// keys locate the original Run, including Runs that already have a Result.
fn client_list_node_original_model_retirement(
  journal : @node_journal.Journal,
  after : String,
) -> Result[ClientNodeDirectModelRecoveryPage, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelScopeJournalUnavailable")
  guard after == "" || @publication.valid_contract_cid(after) else {
    return Err(unavailable)
  }
  journal
  .read((rows, _) => {
    let (definitions, next) = read_node_model_scope_index_page(
      rows.record_reader(),
      after,
      ORIGINAL_MODEL_RETIREMENT_PAGE,
    )
    if definitions.all(@publication.valid_contract_cid) {
      Ok({ definitions, next, })
    } else {
      Err(unavailable)
    }
  })
  .bind(result => result)
}

///|
priv enum OriginalModelRetirementStep {
  PrepareFiles
  DiscoverRuns(String)
  RetireRun(ClientNodeDirectModelRecoveryPage, Int32, String?)
  RetirePublished(NodePublicationRetirementPage, Int32)
}

///|
pub(all) struct NodePublishedResultRetirementPorts {
  page : (String) -> NodePublicationRetirementPage
  retire : (String) -> Unit
  report : (String?, @node_journal.HostError) -> Unit
}

///|
pub struct ClientNodeOriginalModelRetirementSweep {
  priv mut step : OriginalModelRetirementStep
}

///|
#export_name("clientStartNodeOriginalModelRetirement")
pub fn client_start_node_original_model_retirement() -> ClientNodeOriginalModelRetirementSweep {
  { step: PrepareFiles, }
}

///|
const ORIGINAL_MODEL_RETIREMENT_IDLE_MS : Int32 = 60_000

///|
const ORIGINAL_MODEL_RETIREMENT_YIELD_MS : Int32 = 1

///|
/// Advance at most one page under the caller's existing owner. The Host
/// supplies only the scoped loans and arms its timer with the returned delay.
#export_name("clientAdvanceNodeOriginalModelRetirement")
pub fn client_advance_node_original_model_retirement(
  sweep : ClientNodeOriginalModelRetirementSweep,
  journal : @node_journal.Journal,
  current : () -> Unit,
  prepare : () -> ClientNodeOriginalModelRetirementFileLoan,
  retire : (String, String?) -> String?,
  report : (String?, @node_journal.HostError) -> Unit,
  publication : NodePublishedResultRetirementPorts?,
) -> Int32 {
  fn discover_published(
    after : String,
    otherwise : OriginalModelRetirementStep,
  ) -> Int32 {
    if publication is Some(ports) {
      match @node_journal.attempt(() => (ports.page)(after)) {
        Ok(page) => {
          sweep.step = RetirePublished(page, 0)
          return ORIGINAL_MODEL_RETIREMENT_YIELD_MS
        }
        Err(cause) => (ports.report)(None, cause)
      }
    }
    sweep.step = otherwise
    ORIGINAL_MODEL_RETIREMENT_IDLE_MS
  }
  fn discover(after : String) -> Int32 {
    match
      @node_journal.attempt(current).bind(_ => {
        client_list_node_original_model_retirement(journal, after)
      }) {
      Ok(page) => {
        sweep.step = RetireRun(page, 0, None)
        ORIGINAL_MODEL_RETIREMENT_YIELD_MS
      }
      Err(cause) => {
        report(None, cause)
        ORIGINAL_MODEL_RETIREMENT_IDLE_MS
      }
    }
  }
  match sweep.step {
    PrepareFiles =>
      match @node_journal.attempt(prepare) {
        Ok(OriginalModelFiles(_)) => {
          sweep.step = DiscoverRuns("")
          ORIGINAL_MODEL_RETIREMENT_YIELD_MS
        }
        Ok(OriginalModelCleanupRemaining) => ORIGINAL_MODEL_RETIREMENT_YIELD_MS
        Ok(NoOriginalModelFiles) => discover_published("", PrepareFiles)
        Err(cause) => {
          report(None, cause)
          ORIGINAL_MODEL_RETIREMENT_IDLE_MS
        }
      }
    DiscoverRuns(after) => discover(after)
    RetireRun(page, index, holding_after) =>
      if index < page.definitions.length() {
        let definition = page.definitions[index]
        let next = match
          @node_journal.attempt(() => retire(definition, holding_after)) {
          Ok(after) => after
          Err(cause) => {
            report(Some(definition), cause)
            None
          }
        }
        sweep.step = if next is Some(_) {
          RetireRun(page, index, next)
        } else {
          RetireRun(page, index + 1, None)
        }
        ORIGINAL_MODEL_RETIREMENT_YIELD_MS
      } else {
        match page.next {
          Some(after) => discover(after)
          None => discover_published("", DiscoverRuns(""))
        }
      }
    RetirePublished(page, index) => {
      guard publication is Some(ports) else {
        sweep.step = PrepareFiles
        return ORIGINAL_MODEL_RETIREMENT_IDLE_MS
      }
      if index < page.run_definitions.length() {
        let definition = page.run_definitions[index]
        if @node_journal.attempt(() => (ports.retire)(definition)) is Err(cause) {
          (ports.report)(Some(definition), cause)
        }
        sweep.step = RetirePublished(page, index + 1)
        ORIGINAL_MODEL_RETIREMENT_YIELD_MS
      } else {
        match page.next {
          Some(after) => discover_published(after, PrepareFiles)
          None => {
            sweep.step = PrepareFiles
            ORIGINAL_MODEL_RETIREMENT_IDLE_MS
          }
        }
      }
    }
  }
}

///|
/// Page through the selected Run's Link and holding keys without opening any
/// body. An unlinked holding uses the same key range and is eligible too.
fn read_node_original_model_state_retirement_page(
  rows : @node_journal.ReadRows,
  run : @publication_host.ClientJournalPhysicalRow,
  after : String?,
) -> Result[(Array[String], String?), @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "OriginalModelStateBindingMismatch",
  )
  let prefix = run.key + ":"
  let cursor = after.unwrap_or(prefix)
  guard @publication.valid_contract_cid(run.key) && cursor.has_prefix(prefix) else {
    return Err(unavailable)
  }
  let count = ORIGINAL_MODEL_RETIREMENT_PAGE
  let keys = rows
    .record_reader()
    .keys_between(
      @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
      cursor,
      run.key + ";",
      count,
      ORIGINAL_MODEL_STATE_KEY_BYTES,
    )
  let holdings = []
  for key in keys {
    if key.has_prefix(prefix) &&
      key.length() == 2 * @model.MODEL_SCOPE_INDEX_CID_BYTES + 1 &&
      @publication.valid_contract_cid(key[prefix.length():].to_owned()) {
      continue
    }
    guard key.has_prefix(prefix) &&
      OriginalModelStateFiles.file_name(key) is Some(_) else {
      return Err(unavailable)
    }
    holdings.push(key)
  }
  let next = if keys.length() == count { Some(keys[count - 1]) } else { None }
  Ok((holdings, next))
}

///|
fn retire_node_original_model_state_page(
  files : ClientNodeModelEvidenceFiles,
  run : @publication_host.ClientJournalPhysicalRow,
  submission : @publication_host.ClientJournalPhysicalRow,
  keys : ArrayView[String],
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
  let prefix = run.key + ":"
  guard files.layout is OriginalModelStateFiles &&
    files.state is EvidenceFilesReady &&
    !keys.is_empty() &&
    keys.length() <= ORIGINAL_MODEL_RETIREMENT_PAGE &&
    keys.all(key => {
      key.has_prefix(prefix) && files.layout.file_name(key) is Some(_)
    }) else {
    return Unavailable(unavailable)
  }
  let namespace_name = files.layout.record_namespace()
  let retirement = files.begin()
  let result = files.journal.drive_write(
    (rows, _) => {
      current()
      let read = delivery_read_loan(rows)
      guard read.matches_exact("client_runs", run.key, run.revision, run.body) &&
        read.matches_exact(
          "client_submitted_intents",
          submission.key,
          submission.revision,
          submission.body,
        ) else {
        @node_journal.abort_write(unavailable)
        return
      }
      let records = rows.record_writer()
      let reader = read.record_reader()
      let mut charged_bytes = 0L
      for key in keys {
        guard reader.read(
            namespace_name,
            key,
            MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
            fund,
          )
          is Ok(Some(reference)) &&
          reference.revision == 0L &&
          NodeModelEvidenceFileReference::decode(
            reference.body,
            files.record_maximum,
          )
          is Some(file) &&
          fund(file.bytes.to_int64()) &&
          records.remove_exact(namespace_name, key, reference) else {
          @node_journal.abort_write(unavailable)
          return
        }
        match retirement.stage_removal(key, file) {
          Ok(_) => charged_bytes += file.bytes.to_int64()
          Err(cause) => {
            @node_journal.abort_write(cause)
            return
          }
        }
      }
      guard release_original_model_state_capacity(
        rows,
        namespace_name,
        charged_bytes,
        keys.length().to_int64(),
      ) else {
        @node_journal.abort_write(unavailable)
        return
      }
      // Keep all cleanup witnesses durable before the one Write may commit.
      node_content_sync_directory(files.pending())
    },
    () => (),
    cause => @node_journal.JournalFailed(cause),
  )
  match result {
    Committed(_) => retirement.finish(RemovePublishedEvidenceFiles)
    Conflict(_) | DefinitelyNotCommitted(_) | Unavailable(_) =>
      retirement.finish(KeepPublishedEvidenceFiles)
    OutcomeUnknown(_, _) => files.state = EvidenceFilesCleanupPending
  }
  result
}

///|
/// Advance one page after the saved Run and its retention deadline have been
/// admitted. An ambiguous COMMIT stops the scan until physical recovery.
fn drive_node_original_model_state_retirement_page(
  files : ClientNodeModelEvidenceFiles,
  run : @publication_host.ClientJournalPhysicalRow,
  submission : @publication_host.ClientJournalPhysicalRow,
  after : String?,
  fund : (Int64) -> Bool,
  current : () -> Unit,
) -> Result[String?, @node_journal.HostError] {
  guard files.layout is OriginalModelStateFiles &&
    !(files.state is EvidenceFilesCleanupPending) else {
    return Err(node_model_evidence_file_failure())
  }
  let (keys, next) = match
    files.journal
    .read((rows, _) => {
      current()
      read_node_original_model_state_retirement_page(rows, run, after)
    })
    .bind(result => result) {
    Ok(page) => page
    Err(issue) => return Err(issue)
  }
  if keys.is_empty() {
    return Ok(next)
  }
  match
    retire_node_original_model_state_page(
      files,
      run,
      submission,
      keys[:],
      fund,
      current,
    ) {
    Committed(_) if files.state is EvidenceFilesReady => Ok(next)
    Conflict(issue) | DefinitelyNotCommitted(issue) | Unavailable(issue) =>
      Err(issue)
    OutcomeUnknown(_, Some(cause)) => Err(cause)
    Committed(_) | OutcomeUnknown(_, None) =>
      Err(node_model_evidence_file_failure())
  }
}

///|
/// Work on a single retained Run. The original terminal outcome and accepted
/// deadline must agree before borrowing even the keys of its Model holdings.
#export_name("clientRetireNodeOriginalModelStatePage")
pub fn client_retire_node_original_model_state_page(
  files : ClientNodeModelEvidenceFiles,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  observed_at : String,
  after : String?,
  fund : (Int64) -> Bool,
  current : () -> Unit,
) -> Result[String?, @node_journal.HostError] {
  guard saved.model_original_retirement_preimage() is Some(original) &&
    original.deletion_due(observed_at) else {
    return Ok(None)
  }
  drive_node_original_model_state_retirement_page(
    files,
    original.run,
    original.submission,
    after,
    fund,
    current,
  )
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
