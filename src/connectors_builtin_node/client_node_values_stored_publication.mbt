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
) -> ClientNodePublicationRead {
  { loan, fund, selected, }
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
  points : @publication_host.ClientJournalPointSelection
  unscoped : Bool
  current : () -> Bool
  denied : () -> @node_journal.HostError
  changed : () -> @node_journal.HostError
}

///|
#export_name("clientSelectNodeStoredPublicationObservation")
pub fn client_select_node_stored_publication_observation(
  unscoped : Bool,
  current : () -> Bool,
  denied : () -> @node_journal.HostError,
  changed : () -> @node_journal.HostError,
) -> (
  ClientNodeStoredPublicationObservation,
  @publication_host.ClientJournalPointSelection,
) {
  let points = @publication_host.new_client_journal_point_selection()
  let selected = { points, unscoped, current, denied, changed, }
  (selected, points)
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
  @node_journal.attempt(() => {
    selected.assert_current()
    borrow((loan, consume) => {
      if selected.unscoped {
        selected.assert_current()
      }
      if !client_node_journal_points_match(loan, selected.points) {
        @node_journal.abort_write((selected.changed)())
      }
      consume(() => selected.assert_current())
      if selected.unscoped {
        selected.assert_current()
      }
    })
  })
}

///|
fn client_write_node_publication_clock(
  loan : @node_sqlite.SqliteRecordLoan,
  writer : @node_sqlite.SqliteRecordWriteLoan,
  clock : String,
  now : () -> String,
  fund : (Int64) -> Bool,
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
  OriginalMissing
  MetadataDeleted
  ResultMissing
  PhysicalRead(@node_journal.HostError)
  SavedRun(ClientNodeSavedRunIssue)
  OperationUnavailable
  AccessDenied
  DeliveryAttempt(
    @client_local_run.LocalSDKReadDeliveryObservationIssue[
      ClientNodePublicationIssue,
    ],
  )
  Storage(ClientNodePublicationIssue)
  Stored(@publication.StoredPublicationReadIssue[ClientNodePublicationIssue])
  Commit(@publication.PublicationCommitIssue)
  MalformedCommittedPublication(@publication.CommittedPublicationIssue)
}

///|
fn node_values_stored_publication_row(
  physical_read : ClientNodePublicationRead,
  namespace_name : String,
  key : String,
  max_contract_bytes~ : Int32 = 262144,
) -> Result[Bytes?, ClientNodePublicationIssue] {
  let plan = if namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE {
    @publication_host.ReadPublicationHead(key, max_contract_bytes.to_int64())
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
struct ClientNodeCommittedResultReader {
  store : @publication_host.ClientLocalPublicationStoreOriginal
  mut admitted : @publication_host.ClientJournalSelectedFact[
    String,
    @publication.AdmittedCommittedPublication,
  ]?
}

///|
#export_name("clientBindNodeCommittedResultReader")
pub fn client_bind_node_committed_result_reader(
  store : @publication_host.ClientLocalPublicationStoreOriginal,
) -> ClientNodeCommittedResultReader {
  { store, admitted: None, }
}

///|
fn node_committed_result_limits() -> @publication.CommittedPublicationLimits {
  { wire_bytes: 262144, nodes: 65536, depth: 64, }
}

///|
fn ClientNodeCommittedResultReader::selected_in_original(
  self : Self,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  namespace_id : String,
  result_name : String,
  physical_read : ClientNodePublicationRead,
  limits : @publication.CommittedPublicationLimits,
  cancelled : () -> Bool,
  shape : @publication_host.ClientCommittedResultReadShape,
  stamp : @publication_host.ClientJournalOriginalDataStamp,
  fund_construction : (Int64) -> Bool,
  retain : (String, @publication.AdmittedCommittedPublication) -> Unit,
  authorize : (
    @publication_host.ClientLocalSavedRunOriginal,
    @publication_host.CommittedReadContext,
  ) -> Result[Unit, ClientNodeValuesStoredPublicationIssue],
) -> Result[
  @publication_host.ClientCommittedResultRead,
  ClientNodeValuesStoredPublicationIssue,
] {
  let (snapshot, _, _) = saved.originals()
  guard saved.support() is None else { return Err(OperationUnavailable) }
  let (_, run) = saved.run()
  let scope = @publication_host.client_request_authority_scope_cid(run.request)
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard @publication_host.local_sdk_delivery_deletion_fence_for_saved(
      snapshot, namespace_id, scope, definition_cid,
    )
    is Ok(fence) else {
    return Err(OriginalChanged)
  }
  match
    fence.observe(
      (key, maximum) => {
        physical_read.point(key.namespace_name, key.key, maximum.to_int64())
      },
      () => if cancelled() { Err(PublisherChanged) } else { Ok(()) },
    ) {
    Ok(@publication_host.LocalSDKDeliveryDeletionObservation::Absent) => ()
    Ok(_) => return Err(MetadataDeleted)
    Err(@publication_host.LocalSDKDeliveryDeletionIssue::Store(cause)) =>
      return Err(Storage(cause))
    Err(_) => return Err(OriginalChanged)
  }
  guard @publication.publication_index_scope_storage_key(
      namespace_id,
      scope,
      definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(key) else {
    return Err(OriginalChanged)
  }
  @publication_host.read_client_committed_result_in_original(
    self.store,
    key,
    result_name,
    limits,
    saved,
    target => {
      physical_read
      .point(target.key.namespace_name, target.key.key, target.max_body_bytes)
      .map_err(cause => Storage(cause))
    },
    (head, head_body, result_key) => {
      @publication.read_committed_publication_request(
        head,
        (namespace_name, key) => {
          node_values_stored_publication_row(physical_read, namespace_name, key)
        },
        limits,
      )
      .map_err(cause => Stored(cause))
      .bind(original => {
        saved
        .committed_read_context(self.store, original, limits)
        .map_err(cause => MalformedCommittedPublication(cause))
        .bind(context => {
          authorize(saved, context).bind(_ => {
            if self.admitted.bind(fact => fact.read(key, stamp))
              is Some(admitted) {
              return Ok((context, admitted, None))
            }
            admit_node_values_publication(
              key, result_key, head, head_body, context, original, physical_read,
              cancelled, fund_construction, limits,
            ).map(reply => {
              let (admitted, row) = reply
              retain(key, admitted)
              (context, admitted, row)
            })
          })
        })
      })
    },
    cause => MalformedCommittedPublication(cause),
    OriginalMissing,
    ResultMissing,
    shape,
  )
}

///|
pub fn[T] ClientNodeCommittedResultReader::read(
  self : Self,
  journal : @node_journal.Journal,
  namespace_id : String,
  result_name : String,
  limits : @publication.CommittedPublicationLimits,
  fund_body : (Int64) -> Bool,
  fund_construction : (Int64) -> Bool,
  cancelled : () -> Bool,
  shape : @publication_host.ClientCommittedResultReadShape,
  read_saved : (ClientNodePublicationRead) -> Result[
    @publication_host.ClientLocalSavedRunOriginal,
    ClientNodeValuesStoredPublicationIssue,
  ],
  authorize : (
    @publication_host.ClientLocalSavedRunOriginal,
    @publication_host.CommittedReadContext,
  ) -> Result[Unit, ClientNodeValuesStoredPublicationIssue],
  consume : (
    @publication_host.ClientLocalSavedRunOriginal,
    @publication_host.ClientCommittedResultRead,
    ClientNodePublicationRead,
  ) -> Result[T, ClientNodeValuesStoredPublicationIssue],
) -> Result[
  @publication_host.ClientJournalReadReply[
    T,
    @publication_host.ClientJournalOriginalDataStamp,
  ],
  ClientNodeValuesStoredPublicationIssue,
] {
  let admitted = Ref(None)
  journal
  .read((rows, stamp) => {
    let physical = client_bind_node_publication_read(
      node_publication_journal_loan(rows),
      fund_body,
      None,
    )
    let value = read_saved(physical).bind(saved => {
      self
      .selected_in_original(
        saved,
        namespace_id,
        result_name,
        physical,
        limits,
        cancelled,
        shape,
        stamp,
        fund_construction,
        (key, proof) => admitted.val = Some((key, proof)),
        authorize,
      )
      .bind(original => consume(saved, original, physical))
    })
    (stamp, value)
  })
  .map_err(cause => PhysicalRead(cause))
  .bind(reply => {
    let (stamp, value) = reply
    if admitted.val is Some((key, proof)) {
      self.admitted = Some(
        @publication_host.retain_client_journal_selection(key, stamp, proof),
      )
    }
    value.map(original => { original, stamp: Some(stamp), })
  })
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
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 262144,
    nodes: 65536,
    depth: 64,
  }
  guard @publication.publication_index_scope_storage_key(
      namespace_id,
      scope,
      definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(key) else {
    return Err(OriginalChanged)
  }
  let read = (namespace_name, key) => {
    node_values_stored_publication_row(physical_read, namespace_name, key)
  }
  let head_body = match
    read(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, key) {
    Ok(Some(body)) => body
    Ok(None) => return Ok(0)
    Err(issue) => return Err(Storage(issue))
  }
  guard @publication.decode_committed_publication_head(head_body, limits)
    is Ok(head) else {
    return Err(OriginalChanged)
  }
  let saved_request = match
    @publication.read_committed_publication_request(head, read, limits) {
    Ok(value) => value
    Err(Read(issue)) => return Err(Storage(issue))
    Err(issue) => return Err(Stored(issue))
  }
  guard @publication.project_publication_request_context(saved_request)
    is Ok(context) &&
    context.namespace_id == namespace_id &&
    context.authority_scope_cid == scope &&
    context.run_definition_cid == definition_cid &&
    client_node_local_publication_store_matches_run(
      store,
      installation,
      saved_request,
      head.request_cid(),
      binding,
      observed_authority_cid,
      coordinates,
    ) else {
    return Err(OriginalChanged)
  }
  let owner = match
    open_node_values_publication_audit(
      head,
      head_body.length(),
      context,
      saved_request,
      physical_read,
      current,
      funding,
      limits,
    ) {
    Ok(owner) => owner
    Err(issue) => return Err(issue)
  }
  let result = consume_node_values_stored_publication(
    owner, definition, installation, store, binding, observed_authority_cid, coordinates,
    current, consume,
  )
  owner.cancel()
  result.map(_ => 1)
}

///|
fn open_node_values_publication_audit(
  head : @publication.CommittedPublicationHead,
  head_bytes : Int32,
  context : @publication.PublicationRequestContext,
  original_request : @publication.PublicationContract,
  physical_read : ClientNodePublicationRead,
  current : () -> Bool,
  funding : (Int32, Int32, (Int32) -> Bool, (Int32) -> Bool)?,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  @publication.PublicationCommitPreparation,
  ClientNodeValuesStoredPublicationIssue,
] {
  let fund_inventory = funding.map(original_funding => {
    let (default_results, _, reserve, _) = original_funding
    let lend = fn(
      original : @publication.PublicationContract,
      extent : (Int64, Int64, Int64),
    ) -> Result[Bool, ClientNodePublicationIssue] {
      guard current() &&
        @publication.publication_contract_identity(original) ==
        context.publication_request_cid else {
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
  @publication.read_committed_publication(
    head,
    head_bytes,
    context,
    (namespace_name, key) => {
      node_values_stored_publication_row(physical_read, namespace_name, key)
    },
    () => if current() { Ok(()) } else { Err(PublisherChanged) },
    256,
    8388608,
    limits,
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
    fund_inventory~,
    original_request=Some(original_request),
  ).map_err(issue => Stored(issue))
}

///|
fn admit_node_values_publication(
  key : String,
  result_key : String,
  head : @publication.CommittedPublicationHead,
  head_body : Bytes,
  context : @publication_host.CommittedReadContext,
  request : @publication.PublicationContract,
  physical : ClientNodePublicationRead,
  cancelled : () -> Bool,
  fund_construction : (Int64) -> Bool,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  (
    @publication.AdmittedCommittedPublication,
    @publication_host.ClientJournalPhysicalRow?,
  ),
  ClientNodeValuesStoredPublicationIssue,
] {
  let fund = (bytes : Int32) => fund_construction(bytes.to_int64())
  open_node_values_publication_audit(
    head,
    head_body.length(),
    context.publication_request(),
    request,
    physical,
    () => !cancelled(),
    Some((8, 8388608, fund, fund)),
    limits,
  ).bind(owner => {
    finish_node_values_stored_work(steps => owner.advance(steps)).bind(_ => {
      owner
      .finish_view()
      .map_err(issue => ClientNodeValuesStoredPublicationIssue::Commit(issue))
      .bind(view => {
        let record = Ref(None)
        let admitted = context.admit_stored_publication(
          owner,
          view,
          limits,
          issue => MalformedCommittedPublication(issue),
          (namespace_name, target, maximum) => {
            if namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE &&
              target == key {
              Ok(Some(head_body))
            } else {
              physical
              .point(namespace_name, target, maximum)
              .map_err(issue => Storage(issue))
              .bind(row => {
                match row {
                  Some(row) if row.revision == 0L => {
                    if target == result_key {
                      record.val = Some(row)
                    }
                    Ok(Some(row.body))
                  }
                  Some(_) => Err(OriginalChanged)
                  None => Ok(None)
                }
              })
            }
          },
        )
        let release = owner.release_view(view)
        admitted.bind(proof => {
          release.map(_ => (proof, record.val)).map_err(issue => Commit(issue))
        })
      })
    })
  })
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
