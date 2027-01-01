///|
/// The range of one pending Checkpoint page in the original Journal.
pub struct ClientCheckpointPendingPage {
  namespace_name : String
  after_key : String
  count : Int32
}

///|
/// Same-loan records from the ordered index and its original owner.
pub(all) struct ClientCheckpointPendingRow {
  order : ClientJournalPhysicalRow
  originals : FixedArray[ClientJournalPhysicalExactRow]
}

///|
/// The linked originals belong to this one physical Read.
pub fn ClientCheckpointPendingRow::read(
  self : Self,
  namespace_name : String,
  key : String,
) -> ClientJournalPhysicalRow? {
  for exact in self.originals {
    if exact.namespace_name == namespace_name && exact.row.key == key {
      return Some(exact.row)
    }
  }
  None
}

///|
/// The validated pending Checkpoint and its public subject metadata.
pub(all) struct ClientCheckpointPendingOriginal {
  scope : String
  persisted_at : String
  checkpoint : @checkpoint.SealedCheckpoint
  request_id : String?
  prepared_invocation_cid : String?
  cancelled : Bool
  targets : FixedArray[ClientJournalPhysicalKey]
}

///|
fn[E] read_pending_model_metadata(
  waiting : ClientModelWaitingOriginal,
  run : ClientRunJournalEncoding,
  observation : String?,
  observed_at : String?,
  read_model_scope : (String, String) -> Result[Bool, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
) -> Result[ClientCheckpointPendingOriginal?, E] {
  let artifact = waiting.checkpoint.artifact
  if observed_at is Some(at) &&
    !(@checkpoint.checkpoint_expired_at(artifact, at) is Ok(false)) {
    return Ok(None)
  }
  guard observation is Some(wire) else { return Err(custody_lost) }
  let maximum = CLIENT_RUN_JOURNAL_BODY_BYTES
  match fund(wire.length() * 3, 8192, 64) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard restore_client_run_observation_originals_wire(
      run.definition,
      wire,
      maximum,
      8192,
      64,
      program=Some(client_request_program_cid(run.request)),
    )
    is Ok(original) else {
    return Err(custody_lost)
  }
  let definition = @publication.publication_contract_identity(run.definition)
  read_model_scope(definition, artifact.checkpoint.required_artifact_cid).bind(found => {
    guard found else { return Err(custody_lost) }
    Ok(
      waiting.pending_metadata(
        @publication.run_evidence_value_identity(original.prepared),
      ),
    )
  })
}

///|
/// Select the waiting original by its Run, not by a prefix in a public ID.
/// The same borrowed Read supplies the locator, Run, and retained originals.
pub fn[E] read_client_pending_run_checkpoint(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[
    (ClientRunJournalEncoding, String?, String?, Bool),
    E,
  ],
  read_model_scope : (String, String) -> Result[Bool, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_task_read : (Int64) -> Result[Unit, E],
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  observed_at~ : String? = None,
) -> Result[ClientCheckpointPendingOriginal?, E] {
  let (location, row, decoded) = match
    read_checkpoint_owner(
      namespace_id, authority_scope_cid, locator, read, decode_run, custody_lost,
      fund, before_submission,
    ) {
    Ok(Some(RunOwner(location, row, decoded))) => (location, row, decoded)
    Ok(Some(PreparationOwner(original))) => {
      if original.record.verified_wire is Some(_) {
        return Ok(None)
      }
      if observed_at is Some(at) &&
        (
          original.cancelled ||
          !(@checkpoint.checkpoint_expired_at(original.record.artifact, at)
          is Ok(false))
        ) {
        return Ok(None)
      }
      return Ok(Some(original.record.pending(original.cancelled)))
    }
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let (run, _, observation, _) = decoded
  // An Effect Run can first wait on Model input. The Model ID selects the
  // reader, which still authenticates the exact stored checkpoint and kind.
  let kind = original_run_checkpoint_kind(run, location)
  if kind != @checkpoint.ModelInvocation {
    return read_selected_effect_checkpoint(
      namespace_id,
      authority_scope_cid,
      store_binding,
      locator,
      location,
      row,
      decoded,
      read,
      custody_lost,
      fund,
      ConfiguredMetadata,
      fund_material_read=Some(fund_task_read),
      before_submission~,
      kind~,
    ).bind(original => {
      match original {
        Some(PendingEffect(waiting)) =>
          if !is_source_read_checkpoint_id(location.checkpoint_id) ||
            source_read_identity_matches(waiting.checkpoint.artifact) {
            Ok(
              match observed_at {
                Some(at) => waiting.pending_page_original(at)
                None => waiting.pending_index_original()
              },
            )
          } else {
            Err(custody_lost)
          }
        _ => Ok(None)
      }
    })
  }
  let cancelled = run.cancellation_requested()
  // A cancelled Model's ordered row remains owned by the waiting-exit Write
  // until physical stop. Authenticate it for pagination without listing it.
  if !original_model_waiting_revision_matches(run, location, row.revision) ||
    (cancelled && observed_at is Some(_)) {
    return Ok(None)
  }
  read_active_model_waiting(
    namespace_id,
    authority_scope_cid,
    store_binding,
    locator,
    location,
    row,
    run,
    read,
    custody_lost,
    fund,
    fund_task_read=Some(fund_task_read),
    cancelled~,
  ).bind(waiting => {
    read_pending_model_metadata(
      waiting, run, observation, observed_at, read_model_scope, custody_lost, fund,
    )
  })
}

///|
pub(all) enum ClientCheckpointReviewOriginal {
  PreparationReview(ClientPreparationOriginal)
  EffectReview(ClientEffectCheckpointOriginal)
  TargetReadReview(ClientEffectCheckpointOriginal)
  SourceReadReview(ClientEffectCheckpointOriginal)
  ModelReview(ClientModelWaitingOriginal)
  ClosedModelReview(ClientClosedModelCheckpointOriginal)
}

///|
/// Select the Review's original Run from the same borrowed Journal state.
pub fn[E] read_client_checkpoint_review_original(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[
    (ClientRunJournalEncoding, String?, String?, Bool),
    E,
  ],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_task_read : (Int64) -> Result[Unit, E],
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  effect_binding~ : ClientEffectWaitingBinding = ConfiguredMetadata,
  close_cancelled_model~ : Bool = false,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
) -> Result[ClientCheckpointReviewOriginal?, E] {
  read_checkpoint_owner(
    namespace_id, authority_scope_cid, locator, read, decode_run, custody_lost, fund,
    before_submission,
  ).bind(selected => {
    let (location, row, decoded) = match selected {
      Some(RunOwner(location, row, decoded)) => (location, row, decoded)
      Some(PreparationOwner(original)) =>
        return Ok(Some(PreparationReview(original)))
      None => return Ok(None)
    }
    let (run, _, _, _) = decoded
    let kind = original_run_checkpoint_kind(run, location)
    if kind != @checkpoint.ModelInvocation {
      return read_selected_effect_checkpoint(
        namespace_id,
        authority_scope_cid,
        store_binding,
        locator,
        location,
        row,
        decoded,
        read,
        custody_lost,
        fund,
        effect_binding,
        fund_material_read=Some(fund_task_read),
        before_submission~,
        kind~,
        expired_review_marker~,
      ).bind(original => {
        guard original is Some(value) else { return Ok(None) }
        if kind != @checkpoint.ReadAccess {
          return Ok(Some(EffectReview(value)))
        }
        if !is_source_read_checkpoint_id(location.checkpoint_id) {
          return Ok(Some(TargetReadReview(value)))
        }
        let artifact = match value {
          PendingEffect(waiting) => waiting.checkpoint.artifact
          ClosedEffect(closed) => closed.checkpoint.artifact
        }
        guard source_read_identity_matches(artifact) else {
          return Err(custody_lost)
        }
        Ok(Some(SourceReadReview(value)))
      })
    }
    if run.cancellation_requested() &&
      original_model_waiting_revision_matches(run, location, row.revision) {
      match
        read_active_model_waiting(
          namespace_id,
          authority_scope_cid,
          store_binding,
          locator,
          location,
          row,
          run,
          read,
          custody_lost,
          fund,
          fund_task_read=Some(fund_task_read),
          cancelled=true,
        ) {
        Ok(waiting) =>
          return Ok(
            if close_cancelled_model {
              Some(ModelReview(waiting))
            } else {
              None
            },
          )
        Err(_) => () // The accepted cancellation may already have closed the Checkpoint in its original Write.
      }
    }
    if location.is_archived() || row.revision != location.waiting_revision {
      guard client_request_identity_relation(location.request, run.request) ==
        SameRequest &&
        @publication.run_definition_namespace(run.definition) ==
        Some(namespace_id) &&
        run.publication_binding == Some(store_binding) &&
        run.dispatch_reserved &&
        run.physical_start_claimed else {
        return Err(custody_lost)
      }
      return read_closed_client_checkpoint(
        locator,
        location,
        row,
        decoded,
        read,
        custody_lost,
        fund,
        ConfiguredMetadata,
        @checkpoint.ModelInvocation,
        expired_review_marker~,
      ).map(closed => {
        let (checkpoint, approval, current, _) = closed
        Some(
          ClosedModelReview({
            request: location.request,
            checkpoint,
            approval,
            current,
            waiting_revision: location.waiting_revision,
          }),
        )
      })
    }
    read_active_model_waiting(
      namespace_id,
      authority_scope_cid,
      store_binding,
      locator,
      location,
      row,
      run,
      read,
      custody_lost,
      fund,
      fund_task_read=Some(fund_task_read),
    ).map(original => Some(ModelReview(original)))
  })
}

///|
fn original_model_waiting_revision_matches(
  run : ClientRunJournalEncoding,
  location : ClientCheckpointLocator,
  revision : Int64,
) -> Bool {
  location.state is ActiveCheckpointLocator &&
  revision ==
  location.waiting_revision +
  (if run.cancellation_requested() { 1L } else { 0L })
}

///|
fn original_run_checkpoint_kind(
  run : ClientRunJournalEncoding,
  locator : ClientCheckpointLocator,
) -> @checkpoint.CheckpointKind {
  // The ID only selects a decoder. A Source review must also re-derive the
  // ID from the checkpoint's admitted Run and required artifact.
  if run.effect_material_originals is None ||
    locator.checkpoint_id.has_prefix("model-") {
    return @checkpoint.ModelInvocation
  }
  if is_source_read_checkpoint_id(locator.checkpoint_id) ||
    (
      @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
      locator.checkpoint_id.has_prefix(run_id + "-target-")
    ) {
    @checkpoint.ReadAccess
  } else {
    @checkpoint.EffectSet
  }
}

///|
fn is_source_read_checkpoint_id(value : String) -> Bool {
  value.has_prefix("source-") &&
  valid_client_request_cid("sha256:" + value[7:].to_owned())
}

///|
fn source_read_identity_matches(
  artifact : @checkpoint.SealedCheckpoint,
) -> Bool {
  let checkpoint = artifact.checkpoint
  guard checkpoint.kind == @checkpoint.ReadAccess &&
    checkpoint.subject is @checkpoint.RunUnit(run_id~, ..) else {
    return false
  }
  @checkpoint.effect_source_read_checkpoint_id(
    run_id,
    checkpoint.required_artifact_cid,
  ) ==
  Some(checkpoint.checkpoint_id)
}

///|
pub fn ClientCheckpointPendingOriginal::write_summary(
  self : Self,
  writer : @encode.Writer,
) -> Bool raise {
  write_client_checkpoint_summary(
    self.checkpoint,
    writer,
    self.request_id,
    self.prepared_invocation_cid,
  )
}

///|
fn client_checkpoint_pending_namespace(authority_scope_cid : String) -> String {
  "client_pending_checkpoints/" + authority_scope_cid
}

///|
/// Hex preserves SQLite's UTF-8 ordering. The separator sorts before digits,
/// so a timestamp prefix sorts before the complete timestamp, as in SQL.
fn client_checkpoint_pending_key(at : String, cid : String) -> String {
  @sha.hex_bytes(@utf8.encode(at)) + "!" + cid
}

///|
/// Keep only the physical addresses needed to validate the same Read.
pub fn client_checkpoint_pending_insert(
  authority_scope_cid : String,
  persisted_at : String,
  checkpoint : @checkpoint.SealedCheckpoint,
  originals : FixedArray[ClientJournalPhysicalKey],
) -> Result[ClientJournalPhysicalMutation, ClientCheckpointJournalIssue] {
  try {
    let writer = @encode.writer(4096, 24, 3)
    @encode.begin_array(writer)
    for target in originals {
      @encode.begin_array(writer)
      @encode.string_value(writer, target.namespace_name)
      @encode.string_value(writer, target.key)
      @encode.end_array(writer)
    }
    @encode.end_array(writer)
    Ok({
      target: {
        namespace_name: client_checkpoint_pending_namespace(authority_scope_cid),
        key: client_checkpoint_pending_key(
          persisted_at,
          checkpoint.checkpoint_cid,
        ),
      },
      expected_revision: None,
      body: @utf8.encode(@encode.finish(writer)),
    })
  } catch {
    _ => Err(InvalidMaterial)
  }
}

///|
/// Select the locator from the bounded pointer. The original Run must still
/// reproduce the entire pointer before the page can return any metadata.
pub fn client_pending_checkpoint_locator_key(body : Bytes) -> String? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 4096,
      max_nodes: 24,
      max_depth: 3,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 24,
      max_depth: 3,
      max_string_bytes: 4096,
      max_total_string_bytes: 4096,
    })
    is Ok(cursor) &&
    @decode.elements(cursor) is Ok(targets) &&
    targets.length() >= 2 &&
    @decode.elements(targets[1]) is Ok([namespace_name, key]) &&
    @decode.text(namespace_name) is Ok("client_checkpoint_id_index") else {
    return None
  }
  @decode.text(key).to_option()
}

///|
/// The existing waiting validators join these same records. An ordered
/// index entry selects that join and supplies no separate authority.
fn client_checkpoint_pending_run_targets(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  artifact : @checkpoint.SealedCheckpoint,
) -> FixedArray[ClientJournalPhysicalKey]? {
  guard @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return None
  }
  let scope = client_request_authority_scope_cid(request)
  let run_key = client_request_scope_cid(request)
  let targets : Array[ClientJournalPhysicalKey] = [
    { namespace_name: "client_runs", key: run_key, },
    {
      namespace_name: "client_checkpoint_id_index",
      key: client_checkpoint_locator_key(
        scope,
        artifact.checkpoint.checkpoint_id,
      ),
    },
    {
      namespace_name: "client_run_reference_index",
      key: client_saved_run_reference_locator_key(
        namespace_id,
        scope,
        @publication.publication_contract_identity(definition),
      ),
    },
    {
      namespace_name: "client_submitted_intents",
      key: client_request_caller_id(request),
    },
  ]
  if artifact.checkpoint.kind == @checkpoint.EffectSet {
    targets.push({ namespace_name: "client_effect_custody", key: run_key, })
  }
  Some(FixedArray::from_array(targets))
}

///|
/// Construct both indexes for the same waiting Run revision.
pub fn client_waiting_checkpoint_indexes(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  artifact : @checkpoint.SealedCheckpoint,
  waiting_revision : Int64,
  at : String,
) -> Result[
  (ClientJournalPhysicalRow, ClientJournalPhysicalMutation),
  ClientCheckpointJournalIssue,
] {
  let scope = client_request_authority_scope_cid(request)
  guard client_checkpoint_pending_run_targets(request, definition, artifact)
    is Some(targets) else {
    return Err(InvalidMaterial)
  }
  client_checkpoint_locator_body(request, artifact, waiting_revision).bind(body => {
    client_checkpoint_pending_insert(scope, at, artifact, targets).map(pending => {
      let locator : ClientJournalPhysicalRow = {
        key: client_checkpoint_locator_key(
          scope,
          artifact.checkpoint.checkpoint_id,
        ),
        revision: 0L,
        body,
      }
      (locator, pending)
    })
  })
}

///|
/// Keep the original two-part opaque cursor and ask for one lookahead row.
pub fn client_checkpoint_pending_page(
  authority_scope_cid : String,
  after : String,
  limit : Int32,
) -> Result[ClientCheckpointPendingPage, ClientCheckpointJournalIssue] {
  if limit < 1 || limit > 100 {
    return Err(InvalidMaterial)
  }
  let after_key = if after.is_empty() {
    ""
  } else {
    guard after.split("|").to_array() is [at, cid] &&
      !at.is_empty() &&
      !cid.is_empty() else {
      return Err(InvalidMaterial)
    }
    client_checkpoint_pending_key(at.to_owned(), cid.to_owned())
  }
  Ok({
    namespace_name: client_checkpoint_pending_namespace(authority_scope_cid),
    after_key,
    count: limit + 1,
  })
}

///|
/// A candidate gives no authority to emit metadata. Admit its actual owner
/// first, then confirm the ordered entry names that still-waiting Checkpoint.
pub fn[E] ClientCheckpointPendingPage::write(
  self : Self,
  writer : @encode.Writer,
  rows : FixedArray[ClientCheckpointPendingRow],
  admit_original : (ClientCheckpointPendingRow) -> Result[
    ClientCheckpointPendingOriginal,
    E,
  ],
  custody_lost : E,
  observed_at~ : String? = None,
) -> Result[Unit, E] {
  if rows.length() > self.count {
    return Err(custody_lost)
  }
  let limit = self.count - 1
  let mut after_key = self.after_key
  let mut next = ""
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "items")
    @encode.begin_array(writer)
    for ordinal, row in rows {
      let original = match admit_original(row) {
        Ok(original) => original
        Err(issue) => return Err(issue)
      }
      guard client_checkpoint_pending_insert(
          original.scope,
          original.persisted_at,
          original.checkpoint,
          original.targets,
        )
        is Ok(expected) &&
        expected.target.namespace_name == self.namespace_name &&
        expected.target.key == row.order.key &&
        expected.body == row.order.body &&
        row.order.revision == expected.successor_revision() &&
        row.order.key.lexical_compare(after_key) > 0 else {
        return Err(custody_lost)
      }
      if ordinal < limit {
        let visible = match observed_at {
          None => true
          Some(at) =>
            match @checkpoint.checkpoint_expired_at(original.checkpoint, at) {
              Ok(expired) => !expired
              Err(_) => return Err(custody_lost)
            }
        }
        if visible && !original.cancelled && !original.write_summary(writer) {
          return Err(custody_lost)
        }
        after_key = row.order.key
        next = original.persisted_at + "|" + original.checkpoint.checkpoint_cid
      }
    }
    @encode.end_array(writer)
    if rows.length() == self.count {
      @encode.key(writer, "next")
      @encode.string_value(writer, next)
    }
    @encode.end_object(writer)
    Ok(())
  } catch {
    _ => Err(custody_lost)
  }
}
