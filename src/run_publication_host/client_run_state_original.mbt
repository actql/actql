///|
const CLIENT_RUN_STATE_ORIGINAL_BYTES : Int32 = 131072

///|
/// Private saved metadata, not execution authority, current availability,
/// control revision or a new versioned RunState. Preserve exact original bytes.
struct ClientRunStateOriginal {
  manifest : @publication.PublicationContract?
  status : @publication.RunOutcomeStatus
  reconcile_run : Bool
  state_wire : String
  wire : String
}

///|
/// The same validated immutable Manifest DATA retained by this original.
/// It supplies no Store fact, current availability or read authorization.
pub fn ClientRunStateOriginal::original_manifest(
  self : ClientRunStateOriginal,
) -> @publication.PublicationContract? {
  self.manifest
}

///|
pub fn ClientRunStateOriginal::is_unpublished_terminal(
  self : ClientRunStateOriginal,
) -> Bool {
  self.manifest is None &&
  self.status is (@publication.Failed | @publication.Cancelled)
}

///|
pub fn ClientRunStateOriginal::needs_physical_reconciliation(
  self : ClientRunStateOriginal,
) -> Bool {
  self.reconcile_run
}

///|
pub fn ClientRunStateOriginal::state_wire(
  self : ClientRunStateOriginal,
) -> String {
  self.state_wire
}

///|
pub fn ClientRunStateOriginal::wire(self : ClientRunStateOriginal) -> String {
  self.wire
}

///|
/// The existing Core owns both closed Manifest and RunState validation. This
/// serializer cannot issue the Native opaque actual-Store observation.
pub fn prepare_client_run_state_original(
  definition : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  state_wire : String,
) -> Result[ClientRunStateOriginal, ClientJournalDecodingIssue] {
  match
    @publication.validate_original_succeeded_run_state(
      definition, manifest, state_wire, 65536, 8192, 64,
    ) {
    Ok(_) => ()
    Err(_) => return Err(CustodyLost)
  }
  encode_client_run_state_original(
    definition,
    Some(manifest),
    state_wire,
    @publication.Succeeded,
  )
}

///|
/// Metadata for an original unpublished Run. No successful Manifest, Result
/// read, dispatch or physical-stop authority is synthesized by this encoder.
pub fn prepare_client_unpublished_run_state_original(
  definition : @publication.PublicationContract,
  state_wire : String,
  model_failure~ : @publication.BoundModelHttpFailure? = None,
) -> Result[ClientRunStateOriginal, ClientJournalDecodingIssue] {
  let locator = model_failure.map(failure => {
    let (attempt_cid, raw_cid) = @publication.model_http_failure_evidence_identity(
      failure,
    )
    ModelFailure(attempt_cid, raw_cid)
  })
  let bound = model_failure.map(failure => {
    let (attempt_cid, _) = @publication.model_http_failure_evidence_identity(
      failure,
    )
    (attempt_cid, failure)
  })
  let (status, action) = match
    @publication.validate_original_unpublished_run_observation(
      definition,
      state_wire,
      65536,
      8192,
      64,
      model_failure=bound,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  encode_client_run_state_original(
    definition,
    None,
    state_wire,
    status,
    reconcile_run=action is ReconcileRun,
    locator~,
  )
}

///|
/// Seal the selected Entry locator beside the public Unknown observation.
/// The original Native transaction authenticates Entry before this encoder.
pub fn prepare_client_dependent_model_unknown_run_state_original(
  definition : @publication.PublicationContract,
  state_wire : String,
  attempt_cid : String,
  entry_digest : String,
) -> Result[ClientRunStateOriginal, ClientJournalDecodingIssue] {
  guard valid_client_request_cid(attempt_cid) &&
    valid_client_request_cid(entry_digest) else {
    return Err(CustodyLost)
  }
  guard @publication.validate_original_unpublished_run_observation(
      definition, state_wire, 65536, 8192, 64,
    )
    is Ok((@publication.NeedsReconciliation, action)) else {
    return Err(CustodyLost)
  }
  encode_client_run_state_original(
    definition,
    None,
    state_wire,
    @publication.NeedsReconciliation,
    reconcile_run=action is ReconcileRun,
    locator=Some(DependentModelUnknown(attempt_cid, entry_digest)),
  )
}

///|
// These locators are private observation metadata, never dispatch or replay
// permission. Only an authenticated current reader can resolve either role.
priv enum ClientRunStateModelLocator {
  ModelFailure(String, String)
  DependentModelUnknown(String, String)
}

///|
fn encode_client_run_state_original(
  definition : @publication.PublicationContract,
  manifest : @publication.PublicationContract?,
  state_wire : String,
  status : @publication.RunOutcomeStatus,
  reconcile_run~ : Bool = false,
  locator~ : ClientRunStateModelLocator? = None,
) -> Result[ClientRunStateOriginal, ClientJournalDecodingIssue] {
  encode_client_run_state_original_body(
    @publication.publication_contract_identity(definition),
    manifest.map(@publication.publication_contract_json),
    state_wire,
    locator,
  ).map(wire => { manifest, status, reconcile_run, state_wire, wire, })
}

///|
fn encode_client_run_state_original_body(
  definition_cid : String,
  manifest_wire : String?,
  state_wire : String,
  locator : ClientRunStateModelLocator?,
) -> Result[String, ClientJournalDecodingIssue] {
  try {
    let writer = @encode.writer(CLIENT_RUN_STATE_ORIGINAL_BYTES, 8, 1)
    @encode.begin_object(writer)
    @encode.key(writer, "manifest")
    match manifest_wire {
      Some(value) => @encode.string_value(writer, value)
      None => @encode.null_value(writer)
    }
    match locator {
      Some(ModelFailure(attempt_cid, raw_cid)) => {
        @encode.key(writer, "model_failure_attempt_cid")
        @encode.string_value(writer, attempt_cid)
        @encode.key(writer, "model_failure_raw_cid")
        @encode.string_value(writer, raw_cid)
      }
      Some(DependentModelUnknown(attempt_cid, entry_digest)) => {
        @encode.key(writer, "model_unknown_attempt_cid")
        @encode.string_value(writer, attempt_cid)
        @encode.key(writer, "model_unknown_entry_digest")
        @encode.string_value(writer, entry_digest)
      }
      None => ()
    }
    @encode.key(writer, "run_definition_cid")
    @encode.string_value(writer, definition_cid)
    @encode.key(writer, "state")
    @encode.string_value(writer, state_wire)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(CustodyLost)
  }
}

///|
/// Canonical saved DATA held under an authenticated Submission and Run.
/// A selected Model locator remains opaque until its Store proof is admitted.
pub struct ClientRetainedRunStateOriginal {
  definition : @publication.PublicationContract
  original : ClientRunStateOriginal
  priv model_locator : ClientRunStateModelLocator?
  observation : (Int64, String)?
  control : (Int64, Bool)?
}

///|
/// Join the canonical envelope to the observation of the original Run row.
/// Admission alone cannot expose a pending Model diagnostic.
pub fn admit_client_retained_run_state_original(
  definition : @publication.PublicationContract,
  wire : String,
  revision : Int64,
  key : String,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientRetainedRunStateOriginal, ClientJournalDecodingIssue] {
  let retained = match
    decode_client_run_state_original_body(
      definition,
      wire,
      false,
      before_construction~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication.run_definition_run_id(definition) is Ok(run_id) &&
    @publication.prepare_run_state_observation(
      retained.original.state_wire,
      run_id,
      revision,
      65536,
      8192,
      64,
    )
    is Ok(observation) &&
    observation.key() == key &&
    observation.wire(revision).to_option() == Some(retained.original.state_wire) else {
    return Err(CustodyLost)
  }
  Ok({
    ..retained,
    observation: Some((revision, key)),
    control: observation.control_revision_and_stop(),
  })
}

///|
/// Match the original observation again without rescanning either wire. This
/// comparison does not resolve a pending Model diagnostic.
pub fn ClientRetainedRunStateOriginal::matches(
  self : Self,
  definition : @publication.PublicationContract,
  wire : String,
  revision : Int64,
  key : String,
) -> Bool {
  @publication.publication_contract_identity(self.definition) ==
  @publication.publication_contract_identity(definition) &&
  self.original.wire == wire &&
  self.observation == Some((revision, key))
}

///|
pub(all) enum ClientSavedRunStateRestoreIssue[E] {
  InvalidSavedState
  SavedModelProofRequired
  SavedModelObservation(E)
}

///|
fn ClientRetainedRunStateOriginal::requires_model_proof(
  self : ClientRetainedRunStateOriginal,
) -> Bool {
  self.model_locator is Some(_)
}

///|
pub struct ClientSavedRunState {
  original : ClientRunStateOriginal?
  state_wire : String
  control_revision : Int64
  owner_observation : @publication.RunOwnerObservation
}

///|
pub fn ClientRetainedRunStateOriginal::owner_observation(
  self : Self,
) -> @publication.RunOwnerObservation? {
  self.observation.map(observed => {
    let (revision, physical_stop_confirmed) = self.control.unwrap_or(
      (observed.0, false),
    )
    { status: self.original.status, revision, physical_stop_confirmed, }
  })
}

///|
fn restore_checkpoint_saved_run_state(
  state : @checkpoint.RunStateView,
  control_revision : Int64,
  control : @publication.RunControlFacts?,
) -> Result[ClientSavedRunState, ClientCheckpointJournalIssue] {
  checkpoint_journal_status_observation(state, control_revision, control~).bind(observation => {
      observation
      .wire(control_revision)
      .map_err(_ => ClientCheckpointJournalIssue::InvalidMaterial)
      .map(state_wire => {
        original: None,
        state_wire,
        control_revision,
        owner_observation: observation.owner_observation(control_revision),
      })
    },
  )
}

///|
/// The stopped producer does not own the Checkpoint's lifecycle.
pub fn ClientRetainedRunStateOriginal::checkpoint_producer_stopped_revision(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
) -> Int64? {
  guard (
      client_effect_run_checkpoint(checkpoint.artifact) ||
      checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation
    ) &&
    self.original.status == @publication.Running &&
    self.control is Some((revision, true)) else {
    return None
  }
  Some(revision)
}

///|
/// A terminal answer can still refer to the stopped waiting producer. The
/// original locator and the exact successor revision are checked separately.
pub fn ClientCheckpointJournalRecord::waiting_exit_retains_producer_stop(
  self : Self,
) -> Bool {
  match self.artifact.checkpoint.kind {
    @checkpoint.ModelInvocation =>
      self.state.status == @publication.Cancelled &&
      self.resolution_cid is None &&
      self.verified_wire is None &&
      self.resume_intent_id is None &&
      self.resume_intent is None &&
      @checkpoint.checkpoint_expired_at(self.artifact, self.updated_at) ==
      Ok(true)
    @checkpoint.ReadAccess =>
      self.is_unsent_cancelled_effect() &&
      self.resolution_cid is Some(_) &&
      self.verified_wire is Some(_)
    _ => false
  }
}

///|
/// Restore the state of an already authenticated Submission/Run pair. The
/// original state and observation coordinates must agree. An active checkpoint
/// with no saved observation retains its own original projection and revision.
/// The optional callbacks borrow physical Model evidence on the same Read.
pub fn[E] restore_client_saved_run_state(
  definition : @publication.PublicationContract,
  control_revision : Int64,
  checkpoint : ClientCheckpointJournalRecord?,
  original_wire : String?,
  observation : (Int64, String?)?,
  retained : ClientRetainedRunStateOriginal?,
  checkpoint_control~ : @publication.RunControlFacts? = None,
  checkpoint_locator~ : ClientCheckpointLocator? = None,
  model~ : (
    (String, String) -> Result[@publication.BoundModelHttpFailure, E],
    (String, String) -> Result[Unit, E],
  )? = None,
) -> Result[ClientSavedRunState?, ClientSavedRunStateRestoreIssue[E]] {
  guard original_wire is Some(wire) &&
    observation is Some((revision, Some(key))) else {
    // Until the first retained Submission observation, the Checkpoint's
    // authenticated Run row is the owner of its lifecycle and revision.
    let unobserved = match observation {
      None | Some((0L, None)) => true
      _ => false
    }
    if original_wire is None && unobserved && checkpoint is Some(current) {
      return restore_checkpoint_saved_run_state(
          current.state,
          control_revision,
          checkpoint_control,
        )
        .map_err(_ => InvalidSavedState)
        .map(state => Some(state))
    }
    return Ok(None)
  }
  guard retained is Some(selected) &&
    selected.matches(definition, wire, revision, key) else {
    return Err(InvalidSavedState)
  }
  // A stopped producer has a separate Running observation. The Checkpoint
  // owns lifecycle, availability and next action.
  if checkpoint is Some(current) &&
    selected.checkpoint_producer_stopped_revision(current)
    is Some(stopped_revision) {
    guard stopped_revision <= control_revision else {
      return Err(InvalidSavedState)
    }
    let stopped = match current.state.status {
      @publication.WaitingCheckpoint => current.resolution_cid is None
      @publication.Cancelled =>
        current.resolution_cid is None &&
        (
          current.artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
          current.is_unsent_cancelled_effect()
        )
      @publication.Failed | @publication.NeedsReconciliation =>
        current.artifact.checkpoint.kind == @checkpoint.EffectSet &&
        current.resume_intent
        is Some({ state: @checkpoint.ResumeCompleted, .. })
      _ => false
    }
    let control = checkpoint_control.map(facts => {
      // Cancellation may advance control once while the physical producer
      // stays stopped. Preserve that evidence across the terminal transition.
      let cancelled_after_stop = facts.cancellation_requested &&
        (
          current.state.status is @publication.NeedsReconciliation ||
          current.state.status is @publication.Cancelled
        ) &&
        stopped_revision + 1L == control_revision
      // A signed Target rejection or a Model expiry can close a stopped
      // wait in one successor without requesting cancellation.
      let exited_after_stop = !facts.cancellation_requested &&
        current.waiting_exit_retains_producer_stop() &&
        selected.original.original_manifest() is None &&
        checkpoint_locator is Some(locator) &&
        locator.state is ActiveCheckpointLocator &&
        locator.checkpoint_id == current.artifact.checkpoint.checkpoint_id &&
        locator.checkpoint_cid == current.artifact.checkpoint_cid &&
        locator.waiting_revision == stopped_revision &&
        stopped_revision + 1L == control_revision
      {
        ..facts,
        physical_close_confirmed: exited_after_stop ||
        (
          stopped &&
          (
            (
              stopped_revision == control_revision &&
              !facts.cancellation_requested
            ) ||
            cancelled_after_stop
          )
        ),
      }
    })
    return restore_checkpoint_saved_run_state(
        current.state,
        control_revision,
        control,
      )
      .map_err(_ => InvalidSavedState)
      .map(state => Some(state))
  }
  let state = match selected.model_locator {
    None => selected.original
    Some(locator) => {
      guard model is Some((read_failure, read_unknown)) else {
        return Err(SavedModelProofRequired)
      }
      // Admit each result through the same retained proof resolver as every
      // other reader. The physical supplier cannot choose the locator.
      let result = match locator {
        ModelFailure(attempt, raw) => {
          let physical = match read_failure(attempt, raw) {
            Ok(value) => value
            Err(issue) => return Err(SavedModelObservation(issue))
          }
          selected.resolve(resolve_model_failure=Some((_, _) => Some(physical)))
        }
        DependentModelUnknown(attempt, entry_digest) => {
          match read_unknown(attempt, entry_digest) {
            Ok(_) => ()
            Err(issue) => return Err(SavedModelObservation(issue))
          }
          selected.resolve(resolve_dependent_model_unknown=Some((_, _) => true))
        }
      }
      match result {
        Ok(value) => value
        Err(_) => return Err(InvalidSavedState)
      }
    }
  }
  guard selected.owner_observation() is Some(owner_observation) else {
    return Err(InvalidSavedState)
  }
  Ok(
    Some({
      original: Some(state),
      state_wire: state.state_wire(),
      control_revision,
      owner_observation,
    }),
  )
}

///|
/// Observe the retained Model disposition for cancellation. The caller
/// checks the original Journal evidence on the same read. This operation
/// never lends the state wire or any private Model diagnostic.
pub fn[E] ClientRetainedRunStateOriginal::model_terminal_for_cancellation(
  self : Self,
  observe_failure : (String, String) -> Result[Unit, E],
  observe_unknown : (String, String) -> Result[Unit, E],
) -> Result[Bool, ClientSavedRunStateRestoreIssue[E]] {
  let verified = match self.model_locator {
    Some(ModelFailure(attempt, raw)) => observe_failure(attempt, raw)
    Some(DependentModelUnknown(attempt, entry)) =>
      observe_unknown(attempt, entry)
    None => return Err(InvalidSavedState)
  }
  verified
  .map(_ => self.original.is_unpublished_terminal())
  .map_err(issue => SavedModelObservation(issue))
}

///|
/// Return the public original only after resolving the exact selected proof.
pub fn ClientRetainedRunStateOriginal::resolve(
  self : Self,
  resolve_model_failure~ : ((String, String) -> @publication.BoundModelHttpFailure?)? = None,
  resolve_dependent_model_unknown~ : ((String, String) -> Bool)? = None,
) -> Result[ClientRunStateOriginal, ClientJournalDecodingIssue] {
  match self.model_locator {
    None => Ok(self.original)
    Some(ModelFailure(attempt, raw)) => {
      guard resolve_model_failure is Some(resolve) &&
        resolve(attempt, raw) is Some(failure) &&
        @publication.model_http_failure_evidence_identity(failure) ==
        (attempt, raw) &&
        @publication.validate_original_unpublished_run_state(
          self.definition,
          self.original.state_wire,
          65536,
          8192,
          64,
          model_failure=Some((attempt, failure)),
        )
        is Ok(@publication.Failed) else {
        return Err(CustodyLost)
      }
      Ok(self.original)
    }
    Some(DependentModelUnknown(attempt, entry_digest)) => {
      guard self.observation is Some(_) &&
        resolve_dependent_model_unknown is Some(resolve) &&
        resolve(attempt, entry_digest) else {
        return Err(CustodyLost)
      }
      Ok(self.original)
    }
  }
}

///|
/// Read original metadata under the authenticated original Run. No recompile,
/// recapture, availability query, grant or permission is issued on restoration.
pub fn restore_client_run_state_original(
  definition : @publication.PublicationContract,
  wire : String,
  resolve_model_failure~ : ((String, String) -> @publication.BoundModelHttpFailure?)? = None,
) -> Result[ClientRunStateOriginal, ClientJournalDecodingIssue] {
  decode_client_run_state_original_body(definition, wire, false).bind(retained => {
    retained.resolve(resolve_model_failure~)
  })
}

///|
/// Validate authentic retained metadata without making missing historical
/// observation counters into public state, permission or a restoration repair.
pub fn validate_client_historical_run_state_original(
  definition : @publication.PublicationContract,
  wire : String,
) -> Result[Unit, ClientJournalDecodingIssue] {
  decode_client_run_state_original_body(definition, wire, true).map(_ => ())
}

///|
fn decode_client_run_state_original_body(
  definition : @publication.PublicationContract,
  wire : String,
  historical : Bool,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientRetainedRunStateOriginal, ClientJournalDecodingIssue] {
  let parsed = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: CLIENT_RUN_STATE_ORIGINAL_BYTES,
      max_nodes: 8,
      max_depth: 1,
    }) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard @decode.admit(parsed, {
      max_nodes: 8,
      max_depth: 1,
      max_string_bytes: if !historical && before_construction is Some(_) {
        CLIENT_RUN_STATE_ORIGINAL_BYTES
      } else {
        65536
      },
      max_total_string_bytes: CLIENT_RUN_STATE_ORIGINAL_BYTES,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "manifest", "model_failure_attempt_cid", "model_failure_raw_cid", "model_unknown_attempt_cid",
      "model_unknown_entry_digest", "run_definition_cid", "state",
    ])
    is Ok(object) else {
    return Err(CustodyLost)
  }
  let text = key => {
    @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
  }
  guard text("state") is Some(state_wire) &&
    text("run_definition_cid") ==
    Some(@publication.publication_contract_identity(definition)) else {
    return Err(CustodyLost)
  }
  match
    (
      @decode.lookup(object, "model_failure_attempt_cid"),
      @decode.lookup(object, "model_failure_raw_cid"),
      @decode.lookup(object, "model_unknown_attempt_cid"),
      @decode.lookup(object, "model_unknown_entry_digest"),
    ) {
    (None, None, None, None) => ()
    (Some(attempt), Some(raw), None, None) => {
      guard !historical &&
        @decode.lookup(object, "manifest") is Some(value) &&
        @decode.is_null(value) &&
        @decode.text(attempt) is Ok(attempt_cid) &&
        @decode.text(raw) is Ok(raw_cid) &&
        valid_client_request_cid(attempt_cid) &&
        valid_client_request_cid(raw_cid) else {
        return Err(CustodyLost)
      }
      let locator = ModelFailure(attempt_cid, raw_cid)
      guard encode_client_run_state_original(
          definition,
          None,
          state_wire,
          @publication.Failed,
          locator=Some(locator),
        )
        is Ok(original) &&
        original.wire == wire else {
        return Err(CustodyLost)
      }
      return Ok({
        definition,
        original,
        model_locator: Some(locator),
        observation: None,
        control: None,
      })
    }
    (None, None, Some(attempt), Some(entry)) => {
      guard !historical &&
        @decode.lookup(object, "manifest") is Some(value) &&
        @decode.is_null(value) &&
        @decode.text(attempt) is Ok(attempt_cid) &&
        @decode.text(entry) is Ok(entry_digest) &&
        prepare_client_dependent_model_unknown_run_state_original(
          definition, state_wire, attempt_cid, entry_digest,
        )
        is Ok(original) &&
        original.wire == wire else {
        return Err(CustodyLost)
      }
      return Ok({
        definition,
        original,
        model_locator: Some(DependentModelUnknown(attempt_cid, entry_digest)),
        observation: None,
        control: None,
      })
    }
    _ => return Err(CustodyLost)
  }
  if @decode.lookup(object, "manifest") is Some(value) && @decode.is_null(value) {
    // New unpublished metadata always requires its real saved observation
    // revision. Historical absence is not repaired to an executable zero.
    return match
      prepare_client_unpublished_run_state_original(definition, state_wire) {
      Ok(original) if original.wire == wire =>
        Ok({
          definition,
          original,
          model_locator: None,
          observation: None,
          control: None,
        })
      _ => Err(CustodyLost)
    }
  }
  // Only an observed original Read may fund a Manifest past the legacy
  // limit. Its closed envelope, original Run and revision still have to
  // compare equal after the nested admission.
  guard text("manifest") is Some(manifest_wire) &&
    @scalar.admit_utf8_length(manifest_wire, CLIENT_RUN_STATE_ORIGINAL_BYTES)
    is Ok(manifest_bytes) else {
    return Err(CustodyLost)
  }
  if manifest_bytes > 65536 {
    guard !historical &&
      before_construction is Some(fund) &&
      @scalar.admit_utf8_length(wire, CLIENT_RUN_STATE_ORIGINAL_BYTES)
      is Ok(envelope_bytes) &&
      client_journal_nested_json_preflight(
        manifest_wire,
        max_input_bytes=manifest_bytes,
        max_nodes=8192,
        max_depth=64,
      )
      is Some((_, longest, nodes, depth)) else {
      return Err(CustodyLost)
    }
    match
      fund(
        SubmittedJournalStateManifest(
          envelope_bytes, manifest_bytes, longest, nodes, depth,
        ),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let manifest = match
    @publication.admit_publication_contract(
      "result_manifest", manifest_wire, manifest_bytes, 8192, 64,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  if historical {
    if @publication.validate_historical_original_succeeded_run_state(
        definition, manifest, state_wire, 65536, 8192, 64,
      )
      is Err(_) {
      return Err(CustodyLost)
    }
    return match
      encode_client_run_state_original(
        definition,
        Some(manifest),
        state_wire,
        @publication.Succeeded,
      ) {
      Ok(original) if original.wire == wire =>
        Ok({
          definition,
          original,
          model_locator: None,
          observation: None,
          control: None,
        })
      _ => Err(CustodyLost)
    }
  }
  match prepare_client_run_state_original(definition, manifest, state_wire) {
    Ok(original) if original.wire == wire =>
      Ok({
        definition,
        original,
        model_locator: None,
        observation: None,
        control: None,
      })
    _ => Err(CustodyLost)
  }
}
