///|
pub(all) enum ClientNodePublicationIssue {
  PublisherChanged
  ReadRefused(@node_sqlite.SqlitePointIssue)
  WriteRefused
  DeliveryRecordWriteRefused
  EvidenceReservationRefused
}

///|
struct ClientNodePublicationRead {
  loan : @node_sqlite.SqliteRecordLoan
  fund : (Int64) -> Bool
  selected : @publication_host.ClientJournalPointSelection?
  capture : ClientNodePublicationCapture?
}

///|
type ObservedCapture = (
  @node_sqlite.SqliteRecordMark,
  String,
  @publication.StoredCaptureIdentity,
)

///|
struct ClientNodePublicationCapture {
  retain : (@publication.StoredCaptureIdentity) -> Unit
  mut retained : ObservedCapture?
  mut pending : ObservedCapture?
}

///|
#export_name("clientNewNodePublicationCapture")
pub fn client_new_node_publication_capture(
  retain : (@publication.StoredCaptureIdentity) -> Unit,
) -> ClientNodePublicationCapture {
  { retain, retained: None, pending: None, }
}

///|
#export_name("clientReturnNodePublicationCapture")
pub fn ClientNodePublicationCapture::client_return_node_publication_capture(
  self : ClientNodePublicationCapture,
) -> Unit {
  if self.pending is Some(_) {
    self.retained = self.pending
    self.pending = None
  }
}

///|
#export_name("clientRefuseNodePublicationCapture")
pub fn ClientNodePublicationCapture::client_refuse_node_publication_capture(
  self : ClientNodePublicationCapture,
) -> Unit {
  self.pending = None
}

///|
/// START stages only the delivery's own contracts and usage in this same
/// Write. Sample before COMMIT so a later foreign Write invalidates the proof.
fn ClientNodePublicationRead::observe_delivery_start(self : Self) -> Unit {
  if self.capture is Some(cache) &&
    cache.pending is Some((_, cid, proof)) &&
    self.loan.mark() is Ok(mark) {
    cache.pending = Some((mark, cid, proof))
  }
}

///|
#export_name("clientNewNodeJournalPointSelection")
pub fn client_new_node_journal_point_selection() -> @publication_host.ClientJournalPointSelection {
  @publication_host.new_client_journal_point_selection()
}

///|
#export_name("clientBindNodePublicationRead")
pub fn client_bind_node_publication_read(
  loan : @node_sqlite.SqliteRecordLoan,
  fund : (Int64) -> Bool,
  selected : @publication_host.ClientJournalPointSelection?,
  capture : ClientNodePublicationCapture?,
) -> ClientNodePublicationRead {
  { loan, fund, selected, capture, }
}

///|
#export_name("clientNodeJournalPointsMatch")
pub fn client_node_journal_points_match(
  loan : @node_sqlite.SqliteRecordLoan,
  selection : @publication_host.ClientJournalPointSelection,
) -> Bool {
  selection.matches((key, original) => {
    loan.matches(
      key.namespace_name,
      key.key,
      original.map(row => { revision: row.revision, body: row.body, }),
    )
  })
}

///|
struct ClientNodeStoredPublicationObservation {
  journal : @node_journal.Journal
  journal_points : @publication_host.ClientJournalPointSelection?
  publication_points : @publication_host.ClientJournalPointSelection
  recheck_unscoped : Bool
  recheck_on_return : Bool
  current : () -> Bool
  denied : () -> @node_journal.HostError
  changed : () -> @node_journal.HostError
  mut manifest_use : @publication_host.ClientManifestReadUse?
}

///|
#export_name("clientSelectNodeStoredPublicationObservation")
pub fn client_select_node_stored_publication_observation(
  journal : @node_journal.Journal,
  required_result : String?,
  unscoped : Bool,
  saved : Bool,
  current : () -> Bool,
  denied : () -> @node_journal.HostError,
  changed : () -> @node_journal.HostError,
) -> (
  ClientNodeStoredPublicationObservation,
  @publication_host.ClientJournalPointSelection,
  @publication_host.ClientJournalPointSelection?,
) {
  let publication_points = @publication_host.new_client_journal_point_selection()
  let journal_points = required_result.map(_ => {
    @publication_host.new_client_journal_point_selection()
  })
  let selected = {
    journal,
    journal_points,
    publication_points,
    recheck_unscoped: unscoped,
    recheck_on_return: saved || unscoped,
    current,
    denied,
    changed,
    manifest_use: None,
  }
  (selected, publication_points, journal_points)
}

///|
extern "js" fn node_publication_journal_loan(
  rows : @node_journal.ReadRows,
) -> @node_sqlite.SqliteRecordLoan = "(rows) => rows.recordLoan()"

///|
fn ClientNodeStoredPublicationObservation::assert_current(self : Self) -> Unit {
  if !(self.current)() {
    @node_journal.abort_write((self.denied)())
  }
}

///|
#export_name("clientWithNodeStoredPublicationCurrent")
pub fn client_with_node_stored_publication_current(
  selected : ClientNodeStoredPublicationObservation,
  borrow : ((@node_sqlite.SqliteRecordLoan, (() -> Unit) -> Unit) -> Unit) -> Unit,
) -> Result[Unit, @node_journal.HostError] {
  fn confirm() {
    borrow((loan, consume) => {
      if selected.recheck_unscoped {
        selected.assert_current()
      }
      if !client_node_journal_points_match(loan, selected.publication_points) {
        @node_journal.abort_write((selected.changed)())
      }
      consume(() => selected.assert_current())
      if selected.recheck_on_return {
        selected.assert_current()
      }
    })
  }
  @node_journal.attempt(() => {
    selected.assert_current()
    if selected.journal_points is Some(points) {
      // A failed Publisher loan must still return the read-only Journal loan.
      selected.journal
      .read((rows, _) => {
        if client_node_journal_points_match(
            node_publication_journal_loan(rows),
            points,
          ) {
          @node_journal.attempt(confirm)
        } else {
          Err((selected.changed)())
        }
      })
      .bind(outcome => outcome)
    } else {
      confirm()
      Ok(())
    }
  }).bind(outcome => outcome)
}

///|
#export_name("clientWriteNodePublicationClock")
pub fn client_write_node_publication_clock(
  loan : @node_sqlite.SqliteRecordLoan,
  writer : @node_sqlite.SqliteRecordWriteLoan,
  clock : String,
  now : () -> String,
  fund : (Int64) -> Bool,
  current : () -> Unit,
) -> Result[String, ClientNodePublicationWriteIssue] {
  let row = match loan.read("trusted_clock", clock, 64L, fund) {
    Ok(row) => row
    Err(issue) => return Err(ClockReadRefused(issue))
  }
  let observed = now()
  let prior = row.map(row => (row.revision, row.body))
  guard @publication_host.admit_client_publication_clock_sample(observed)
    is Some(sample) else {
    return Err(ClockRegression)
  }
  let change = match sample.change(clock, prior) {
    @publication_host.RetainClock => None
    @publication_host.WriteClock(change) => Some(change)
    @publication_host.MalformedClock => return Err(MalformedClock)
    @publication_host.ClockRegression => return Err(ClockRegression)
  }
  current()
  if change is Some(change) &&
    !writer.stage(
      change.target.namespace_name,
      change.target.key,
      change.expected_revision,
      change.body,
    ) {
    return Err(RecordWriteRefused)
  }
  Ok(observed)
}

///|
fn ClientNodePublicationRead::point(
  self : Self,
  namespace_name : String,
  key : String,
  limit : Int64,
) -> Result[
  @publication_host.ClientJournalPhysicalRow?,
  ClientNodePublicationIssue,
] {
  self.loan
  .read(namespace_name, key, limit, self.fund)
  .map(point => {
    let row : @publication_host.ClientJournalPhysicalRow? = point.map(point => {
      key,
      revision: point.revision,
      body: point.body,
    })
    if self.selected is Some(selection) {
      selection.retain({ namespace_name, key, }, row)
    }
    row
  })
  .map_err(issue => ReadRefused(issue))
}

///|
pub(all) enum ClientNodeValuesStoredPublicationIssue {
  OriginalChanged
  Storage(ClientNodePublicationIssue)
  Stored(@publication.StoredPublicationReadIssue[ClientNodePublicationIssue])
  Commit(@publication.PublicationCommitIssue)
}

///|
fn node_values_stored_publication_row(
  physical_read : ClientNodePublicationRead,
  namespace_name : String,
  key : String,
  max_contract_bytes~ : Int32 = 262144,
) -> Result[Bytes?, ClientNodePublicationIssue] {
  let plan = if namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE {
    @publication_host.ReadPublicationIndex(key)
  } else {
    @publication_host.ReadPublicationContract(
      key,
      max_contract_bytes.to_int64(),
      Some(0L),
    )
  }
  @publication_host.read_client_publication_store_body(
    target => {
      physical_read.point(
        target.key.namespace_name,
        target.key.key,
        target.max_body_bytes,
      )
    },
    plan,
    ReadRefused(PointChanged),
  )
}

///|
/// Borrow the complete stored chain inside the authenticated original
/// Publication Read. The Host owns current Account and both physical scopes.
#export_name("clientWithNodeValuesStoredPublication")
pub fn client_with_node_values_stored_publication(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  physical_read : ClientNodePublicationRead,
  current : () -> Bool,
  max_results : Int32,
  max_capture_bytes : Int32,
  reserve : (Int32) -> Bool,
  reserve_capture : (Int32) -> Bool,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Int32, ClientNodeValuesStoredPublicationIssue] {
  let (snapshot, _, _) = saved.originals()
  guard current() &&
    saved.publication_binding() is Some(binding) &&
    client_node_publication_observes_same_store(
      store, installation, namespace_id, binding, observed_authority_cid, coordinates,
    ) &&
    @publication_host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) else {
    return Err(OriginalChanged)
  }
  let scope = @publication_host.client_request_authority_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  let fence = match
    @publication_host.local_sdk_delivery_deletion_fence_for_saved(
      snapshot, namespace_id, scope, definition_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(OriginalChanged)
  }
  with_node_values_stored_publication_original(
    request,
    definition,
    binding,
    fence,
    installation,
    store,
    namespace_id,
    observed_authority_cid,
    coordinates,
    physical_read,
    current,
    Some((max_results, max_capture_bytes, reserve, reserve_capture)),
    consume,
  )
}

///|
/// Observe terminal publication for the exact internally admitted Run,
/// including a Run whose outer Submission is still Preparing.
#export_name("clientObserveNodeValuesRequestCancellationPublication")
pub fn client_observe_node_values_request_cancellation_publication(
  run : @publication_host.ClientRequestCancellationRun,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  physical_read : ClientNodePublicationRead,
  current : () -> Bool,
) -> Result[Bool, ClientNodeValuesStoredPublicationIssue] {
  let (request, definition, retained_binding) = @publication_host.client_request_cancellation_run_publication_originals(
    run,
  )
  guard current() &&
    retained_binding is Some(binding) &&
    client_node_publication_observes_same_store(
      store, installation, namespace_id, binding, observed_authority_cid, coordinates,
    ) &&
    @publication_host.local_sdk_delivery_deletion_fence_for_request_cancellation(
      run, namespace_id,
    )
    is Ok(fence) else {
    return Err(OriginalChanged)
  }
  with_node_values_stored_publication_original(
    request,
    definition,
    binding,
    fence,
    installation,
    store,
    namespace_id,
    observed_authority_cid,
    coordinates,
    physical_read,
    current,
    None,
    (_, _, _) => true,
  ).map(disposition => disposition != 0)
}

///|
fn with_node_values_stored_publication_original(
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  fence : @publication_host.LocalSDKDeliveryDeletionFence,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  physical_read : ClientNodePublicationRead,
  current : () -> Bool,
  funding : (Int32, Int32, (Int32) -> Bool, (Int32) -> Bool)?,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Int32, ClientNodeValuesStoredPublicationIssue] {
  let scope = @publication_host.client_request_authority_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  let check = () => if current() { Ok(()) } else { Err(PublisherChanged) }
  match
    fence.observe(
      (key, limit) => {
        physical_read.point(key.namespace_name, key.key, limit.to_int64())
      },
      check,
    ) {
    Ok(@publication_host.LocalSDKDeliveryDeletionObservation::Absent) => ()
    Ok(_) => return Ok(2)
    Err(@publication_host.LocalSDKDeliveryDeletionIssue::Store(cause)) =>
      return Err(Storage(cause))
    Err(_) => return Err(OriginalChanged)
  }
  let fund_inventory = funding.map(original_funding => {
    let (default_results, _, reserve, _) = original_funding
    let lend = fn(
      original : @publication.PublicationContract,
      extent : (Int64, Int64, Int64),
    ) -> Result[Bool, ClientNodePublicationIssue] {
      guard current() &&
        client_node_local_publication_store_matches_run(
          store,
          installation,
          original,
          @publication.publication_contract_identity(original),
          binding,
          observed_authority_cid,
          coordinates,
        ) else {
        return Err(PublisherChanged)
      }
      guard @execution.preparation_representation_cost({
          record_headers: extent.0,
          reference_slots: extent.1,
          scalar_words: extent.2,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        })
        is Some(bytes) &&
        bytes > 0L &&
        bytes <= 2147483647L else {
        return Ok(false)
      }
      Ok(reserve(bytes.to_int()))
    }
    (default_results, lend)
  })
  let capture_read = match funding {
    None => physical_read
    Some((_, maximum, _, reserve_capture)) =>
      {
        ..physical_read,
        fund: bytes => {
          guard current() &&
            bytes <= maximum.to_int64() &&
            @execution.json_source_preflight_capacity(bytes.to_int())
            is Some(preflight) else {
            return false
          }
          let peak = @execution.execution_capacity_execution_bytes(preflight) +
            bytes
          peak > 0L && peak <= 2147483647L && reserve_capture(peak.to_int())
        },
      }
  }
  let fund_capture = funding.map(original_funding => {
    let (_, maximum, _, reserve_capture) = original_funding
    let lend = (
      extent : @publication.EffectPreviewIdentityConstructionInventory,
    ) => {
      guard current() &&
        @execution.preparation_representation_cost({
          record_headers: extent.record_headers,
          reference_slots: extent.reference_slots,
          scalar_words: extent.scalar_words,
          owned_utf16_units: extent.owned_utf16_units,
          owned_wire_bytes: extent.owned_wire_bytes,
        })
        is Some(bytes) &&
        bytes > 0L &&
        bytes <= 2147483647L else {
        return false
      }
      reserve_capture(bytes.to_int())
    }
    (maximum, lend)
  })
  let read_capture = match (physical_read.selected, fund_capture) {
    (None, Some((maximum, fund))) =>
      Some(cid => {
        let window = 32768
        guard current() else { return Err(@publication.Read(PublisherChanged)) }
        let original = match
          physical_read.loan.observe_body(
            @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
            cid,
            maximum.to_int64(),
            window,
          ) {
          Ok(Some(original)) => original
          Ok(None) => return Err(@publication.Missing(cid))
          Err(issue) => return Err(@publication.Read(ReadRefused(issue)))
        }
        let stamped = match physical_read.capture {
          None => None
          Some(cache) => {
            let mark = match physical_read.loan.mark() {
              Ok(mark) => mark
              Err(issue) => return Err(@publication.Read(ReadRefused(issue)))
            }
            if cache.retained is Some((before, retained_cid, proof)) &&
              cid == retained_cid &&
              before.same_original(mark) {
              return Ok(proof)
            }
            cache.retained = None
            Some((cache, mark))
          }
        }
        @publication.admit_stored_capture_windows(
          cid,
          original.extent(),
          window,
          maximum,
          256,
          64,
          (offset, size) => {
            original
            .read_window(offset, size)
            .map_err(issue => ReadRefused(issue))
          },
          fund,
        ).map(proof => {
          if stamped is Some((cache, mark)) {
            (cache.retain)(proof)
            cache.pending = Some((mark, cid, proof))
          }
          proof
        })
      })
    _ => None
  }
  let selected = @publication.read_stored_effect_free_publication(
    namespace_id,
    scope,
    definition_cid,
    (namespace_name, key) => {
      node_values_stored_publication_row(physical_read, namespace_name, key)
    },
    check,
    256,
    8388608,
    262144,
    65536,
    64,
    131072,
    read_captured_run=Some((key, remaining) => {
      node_values_stored_publication_row(
        capture_read,
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        key,
        max_contract_bytes=remaining,
      )
    }),
    fund_capture~,
    read_capture~,
    fund_inventory~,
  )
  let owner = match selected {
    Ok(Some(owner)) => owner
    Ok(None) => return Ok(0)
    Err(issue) => return Err(Stored(issue))
  }
  let result = consume_node_values_stored_publication(
    owner, definition, installation, store, binding, observed_authority_cid, coordinates,
    current, consume,
  )
  owner.cancel()
  result.map(_ => 1)
}

///|
fn consume_node_values_stored_publication(
  owner : @publication.PublicationCommitPreparation,
  definition : @publication.PublicationContract,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  binding : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  current : () -> Bool,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Bool, ClientNodeValuesStoredPublicationIssue] {
  match finish_node_values_stored_work(steps => owner.advance(steps)) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let view = match owner.finish_view() {
    Ok(view) => view
    Err(issue) => return Err(Commit(issue))
  }
  let result = match
    (
      owner.view_contract(view, 0),
      owner.view_contract(view, 5),
      owner.view_contract(view, 6),
      owner.view_contract(view, 7),
    ) {
    (Ok(stored_definition), Ok(request), Ok(attempt), Ok(index)) if @publication.publication_contract_json(
        stored_definition,
      ) ==
      @publication.publication_contract_json(definition) &&
      @publication.project_public_index_read(index) is Ok(projected) &&
      client_node_local_publication_store_matches_run(
        store,
        installation,
        request,
        projected.publication_request_cid,
        binding,
        observed_authority_cid,
        coordinates,
      ) =>
      observe_node_values_stored_publication(
        owner, view, request, attempt, index, current, consume,
      )
    _ => Err(OriginalChanged)
  }
  let release = owner.release_view(view)
  match result {
    Err(issue) => Err(issue)
    Ok(found) => release.map(_ => found).map_err(issue => Commit(issue))
  }
}

///|
fn finish_node_values_stored_work(
  advance : (Int32) -> Result[
    (Bool, Int32),
    @publication.PublicationCommitIssue,
  ],
) -> Result[Unit, ClientNodeValuesStoredPublicationIssue] {
  for _ in 0..<250000 {
    match advance(256) {
      Ok((true, _)) => return Ok(())
      Ok((false, _)) => continue
      Err(issue) => return Err(Commit(issue))
    }
  }
  Err(OriginalChanged)
}

///|
fn observe_node_values_stored_publication(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  current : () -> Bool,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Bool, ClientNodeValuesStoredPublicationIssue] {
  match owner.begin_observed_commit(view, request, attempt, index) {
    Err(issue) => return Err(Commit(issue))
    Ok(_) => ()
  }
  let result = finish_node_values_stored_work(steps => {
    owner.advance_observed_commit(view, steps)
  }).bind(_ => {
    match owner.finish_observed_commit(view) {
      Err(issue) => Err(Commit(issue))
      Ok(original) if current() && consume(owner, view, original) && current() =>
        Ok(true)
      Ok(_) => Err(OriginalChanged)
    }
  })
  let release = owner.release_observed_commit(view)
  match result {
    Err(issue) => Err(issue)
    Ok(found) => release.map(_ => found).map_err(issue => Commit(issue))
  }
}

///|
/// Select metadata for the existing Manifest grant path inside the same
/// committed AQLP read. No payload is opened and no grant is issued here.
pub fn client_read_node_values_result_description_originals(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  max_results : Int32,
  read : ClientNodePublicationRead,
  current : () -> Bool,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
    Array[@publication.PublicationContract],
    @publication.PublicationContract,
    String,
  ),
  ClientNodeValuesStoredPublicationIssue,
] {
  guard current() else { return Err(OriginalChanged) }
  guard owner.observed_result_read_materials(view, result_name, max_results)
    is Ok(original) &&
    @publication.project_public_index_read(original.index) is Ok(index) else {
    return Err(OriginalChanged)
  }
  let bindings = []
  for position in 0..<index.durable_result_binding_cids.length() {
    match owner.view_binding(view, position) {
      Err(issue) => return Err(Commit(issue))
      Ok(binding) => bindings.push(binding)
    }
  }
  let schema_cid = original.read.result_schema_cid
  let schema = match
    @publication_host.read_client_publication_store_wire(
      target => {
        read
        .point(target.key.namespace_name, target.key.key, target.max_body_bytes)
        .map_err(issue => Storage(issue))
      },
      @publication_host.ReadPublicationSchema(schema_cid, 65536L, Some(0L)),
      OriginalChanged,
    ) {
    Err(issue) => return Err(issue)
    Ok(Some(wire)) => wire
    Ok(None) => return Err(OriginalChanged)
  }
  guard current() else { return Err(OriginalChanged) }
  Ok(
    (
      original.index,
      original.manifest,
      original.retention,
      bindings,
      original.definition,
      schema,
    ),
  )
}

///|
/// Admit the protected installed SDK purpose against the actual current Account
/// and the same committed publication and Run. The Named request path still
/// evaluates its independent result-specific authority before this Read.
#export_name("clientAuthorizeNodeValuesInstalledResult")
pub fn client_authorize_node_values_installed_result(
  selected : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  account : AuthorizationAccount,
  result_name : String,
) -> Bool {
  guard account.state is @authorization.Admitted(current) else { return false }
  let (selection, policy, adoption) = @publication_host.client_local_node_values_installed_read_originals(
    selected,
  )
  guard @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      selection,
    ) &&
    @publication.local_sdk_result_read_selection_accepts_name(
      selection, result_name,
    ) else {
    return false
  }
  let (snapshot, finite, _) = saved.originals()
  let (principal, connection, _) = @publication_host.client_local_node_values_installed_control(
    selected,
  )
  guard @client_local_run.prepare_local_saved_sdk_read_source(
      snapshot,
      finite,
      (
        @publication.captured_effect_dependency_body_cid(policy),
        @publication.captured_effect_dependency_body_json(policy),
      ),
      current,
      principal,
      connection,
      adoption,
      owner,
      view,
      selection~,
    )
    is Ok(source) else {
    return false
  }
  @client_local_run.validate_local_sdk_read_source_current(
    source, current, result_name,
  )
  is Ok(_)
}

///|
#export_name("clientReadNodeValuesResultDescriptionOriginals")
pub fn client_read_node_values_result_description_originals__js(
  js_arg_0 : @publication.PublicationCommitPreparation,
  js_arg_1 : @publication.PublicationCommitReadView,
  js_arg_2 : String,
  js_arg_3 : Int32,
  js_arg_4 : ClientNodePublicationRead,
  js_arg_5 : () -> Bool,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
    FixedArray[@publication.PublicationContract],
    @publication.PublicationContract,
    String,
  ),
  ClientNodeValuesStoredPublicationIssue,
] {
  let js_boundary_export_result = client_read_node_values_result_description_originals(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(
        {
          let (
            js_boundary_field_2,
            js_boundary_field_3,
            js_boundary_field_4,
            js_boundary_field_5,
            js_boundary_field_6,
            js_boundary_field_7,
          ) = js_boundary_success_0
          (
            js_boundary_field_2,
            js_boundary_field_3,
            js_boundary_field_4,
            FixedArray::from_array(js_boundary_field_5[:]),
            js_boundary_field_6,
            js_boundary_field_7,
          )
        },
      )
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
