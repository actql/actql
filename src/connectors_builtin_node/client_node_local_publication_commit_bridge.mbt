///|
#external
pub type NodePublicationStore

///|
#external
pub type NodePublicationSeal

///|
#external
pub type NodePublicationCommitReply

///|
pub enum ClientNodePublicationWriteIssue {
  OriginalChanged
  IndexConflict
  MalformedClock
  ClockRegression
  ClockReadRefused(@node_sqlite.SqlitePointIssue)
  RecordWriteRefused
  CommitPlanFailure(@publication.PublicationCommitIssue)
  HostFailure(@node_journal.HostError)
  SqliteFailure(@node_sqlite.SqliteError)
}

///|
struct NodeCommittedPublication {
  scope : @publication.PublicIndexRead
  key : String
  head : Bytes
  identity : String
  contract : Bytes
  payloads : FixedArray[NodePublicationSeal]
  captured_retention : @publication_host.ClientJournalPhysicalMutation?
}

///|
priv struct NodePublicationReservation {
  bytes : Int64
  objects : Int64
}

///|
fn node_local_commit_originals_match(
  preparation : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  payloads : FixedArray[NodePublicationSeal],
) -> Bool {
  for ordinal, payload in payloads {
    guard preparation.view_binding(view, ordinal) is Ok(original) &&
      physical_equal(original, payload.binding()) else {
      return false
    }
  }
  preparation.view_binding(view, payloads.length()) is Err(_)
}

///|
fn NodeCommittedPublication::verify_payloads(
  self : Self,
  rows : @node_journal.ReadRows,
  loan : @node_sqlite.SqliteRecordLoan,
  current : () -> Unit,
) -> Result[Unit, ClientNodePublicationWriteIssue] {
  current()
  if !loan.matches("metadata_deletion_fences", self.key, None) {
    return Err(OriginalChanged)
  }
  for payload in self.payloads {
    if !payload.with_point((namespace_name, key, revision, body, size) => {
        let reservation = node_read_publication_reservation(
          rows,
          namespace_name,
          key,
          None,
          (bytes, objects) => Some({ bytes, objects, }),
        )
        reservation is Some({ bytes, objects, }) &&
        bytes == size &&
        objects == 1L &&
        loan.matches(namespace_name, key, Some({ revision, body, }))
      }) {
      return Err(OriginalChanged)
    }
    payload.require_current()
  }
  Ok(())
}

///|
fn NodeCommittedPublication::inspect(
  self : Self,
  store : NodePublicationStore,
  current : () -> Unit,
  confirm : (@node_sqlite.SqliteRecordLoan) -> Result[
    Unit,
    ClientNodePublicationWriteIssue,
  ],
) -> Result[Unit, ClientNodePublicationWriteIssue] {
  @node_journal.attempt(() => {
    store.read((original, loan) => {
      if self
        .verify_payloads(original, loan, current)
        .bind(_ => {
          match self.captured_retention {
            None => Ok(())
            Some(reference) =>
              exact_publication_row(
                loan,
                reference.target.namespace_name,
                reference.target.key,
                reference.body,
              )
          }
        })
        .bind(_ => confirm(loan))
        is Err(issue) {
        @node_journal.abort_write(client_node_publication_write_error(issue))
        return
      }
      current()
    })
  }).map_err(cause => HostFailure(cause))
}

///|
fn node_committed_publication_issue(
  issue : @publication.CommittedPublicationIssue,
) -> ClientNodePublicationWriteIssue {
  let cause : @publication.PublicationCommitIssue = match issue {
    CommittedPublicationValidation(cause) => cause
    CommittedPublicationBounds | CommittedPublicationWire => CommitEncoding
    CommittedPublicationOriginal =>
      CommitReferenceMismatch("store.original_commit")
    CommittedPublicationRetention | CommittedPublicationDelivery(_) =>
      CommitInventoryMismatch
  }
  CommitPlanFailure(cause)
}

///|
fn exact_publication_row(
  read : @node_sqlite.SqliteRecordLoan,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Result[Unit, ClientNodePublicationWriteIssue] {
  if read.matches(namespace_name, key, Some({ revision: 0L, body, })) {
    Ok(())
  } else {
    Err(OriginalChanged)
  }
}

///|
fn[T] node_publication_sqlite_outcome(
  written : @node_sqlite.NodeSqliteWriteOutcome,
  value : T,
) -> @publication.PublicationPublisherPhysicalCommit[
  T,
  ClientNodePublicationWriteIssue,
] {
  match written {
    @node_sqlite.ScopeCommitted => @publication.Committed(value)
    @node_sqlite.ScopeCommitUnknown(cause) =>
      @publication.Unknown(SqliteFailure(cause))
    @node_sqlite.ScopeWriteRefused(cause) =>
      @publication.Refused(SqliteFailure(cause))
  }
}

///|
fn NodeCommittedPublication::apply(
  self : Self,
  plan : @publication.CommittedPublicationPlan,
  store : NodePublicationStore,
  current : () -> Unit,
) -> Result[Bool, ClientNodePublicationWriteIssue] {
  let written = store.write((original, read, write) => {
    let staged = self
      .verify_payloads(original, read, current)
      .bind(_ => {
        plan.apply(
          node_committed_publication_issue,
          IndexConflict,
          (namespace_name, key, body) => {
            Ok(write.insert_if_absent(namespace_name, key, body))
          },
          (namespace_name, key, body) => {
            exact_publication_row(read, namespace_name, key, body)
          },
        )
      })
      .bind(_ => {
        match self.captured_retention {
          None => Ok(())
          Some(reference) if write.insert_if_absent(
              reference.target.namespace_name,
              reference.target.key,
              reference.body,
            ) => Ok(())
          Some(_) => Err(OriginalChanged)
        }
      })
    if staged is Err(issue) {
      @node_journal.abort_write(client_node_publication_write_error(issue))
      return
    }
    for payload in self.payloads {
      payload.require_current()
    }
    current()
  })
  @publication.confirm_publication_store_commit(
    node_publication_sqlite_outcome(written, false),
    confirm_attempt=Some(() => {
      self
      .inspect(store, current, loan => {
        plan.visit_store_rows(node_committed_publication_issue, (
          namespace_name,
          key,
          body,
        ) => exact_publication_row(loan, namespace_name, key, body))
      })
      .map(_ => true)
    }),
  )
}

///|
/// The checked view and the original Store loans stay live through the
/// write and any same-attempt read-back.
#export_name("clientWithNodeLocalPublicationCommit")
pub fn client_with_node_local_publication_commit(
  validation : @client_local_host.ClientProgramValidation,
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  payloads : FixedArray[NodePublicationSeal],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  store : NodePublicationStore,
  current : () -> Unit,
  authorize_commit : () -> Unit,
  authorize_return : () -> Unit,
) -> Result[
  Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue],
  @client_local_host.ClientProgramValidationIssue,
] {
  current()
  authorize_commit()
  @client_local_host.with_program_commit_checker(validation, preparation => {
    apply_node_local_publication_commit(
      preparation, first, original_store, schemas, payloads, max_wire_bytes, max_nodes,
      max_depth, store, current, authorize_return,
    )
  })
}

///|
#export_name("clientWithNodeSerializedPublicationCommit")
pub fn client_with_node_serialized_publication_commit(
  validation : ClientStorePublicationValidation,
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  payloads : FixedArray[NodePublicationSeal],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  store : NodePublicationStore,
  current : () -> Unit,
  authorize_commit : () -> Unit,
  authorize_return : () -> Unit,
) -> Result[
  Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue],
  ClientStorePublicationValidationIssue,
] {
  guard validation.state is Some(Commit(preparation)) else {
    return Err(InvalidOriginal)
  }
  current()
  authorize_commit()
  apply_node_local_publication_commit(
    preparation, first, original_store, schemas, payloads, max_wire_bytes, max_nodes,
    max_depth, store, current, authorize_return,
  ).map_err(issue => Commit(issue))
}

///|
fn apply_node_local_publication_commit(
  preparation : @publication.PublicationCommitPreparation,
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  payloads : FixedArray[NodePublicationSeal],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  store : NodePublicationStore,
  current : () -> Unit,
  authorize_return : () -> Unit,
) -> Result[
  Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue],
  @publication.PublicationCommitIssue,
] {
  let view = match preparation.finish_view() {
    Ok(view) => view
    Err(issue) => return Err(issue)
  }
  let outcome = if node_local_commit_originals_match(
      preparation, view, payloads,
    ) &&
    preparation.view_contract(view, 5) is Ok(request) &&
    preparation.view_contract(view, 7) is Ok(index) &&
    @publication.project_public_index_read(index) is Ok(scope) {
    preparation
    .prepare_store_commit_rows_from_fixed_schemas(
      view, schemas, max_wire_bytes, max_nodes, max_depth,
    )
    .map(rows => {
      let limits : @publication.CommittedPublicationLimits = {
        wire_bytes: max_wire_bytes,
        nodes: max_nodes,
        depth: max_depth,
      }
      @publication_host.bind_client_committed_node_write_context(
        original_store, first, request, limits,
      )
      .bind(context => context.prepare_publication(rows, limits))
      .map_err(node_committed_publication_issue)
      .bind(plan => {
        let captured_retention = match first.captured_result_retention(rows) {
          Ok(value) => value
          Err(issue) => return Err(node_committed_publication_issue(issue))
        }
        let (key, head) = plan.head_row()
        let original = {
          scope,
          key,
          head,
          payloads,
          captured_retention,
          identity: @publication.publication_contract_identity(index),
          contract: @utf8.encode(@publication.publication_contract_json(index)),
        }
        original
        .apply(plan, store, current)
        .bind(recovered => {
          @node_journal.attempt(() => {
            current()
            authorize_return()
            node_publication_commit_reply(original, key, recovered)
          }).map_err(cause => HostFailure(cause))
        })
      })
    })
  } else {
    Err(@publication.CommitReferenceMismatch("store.original_commit"))
  }
  let release = preparation.release_view(view)
  match outcome {
    Ok(Ok(reply)) => release.map(_ => Ok(reply))
    Ok(Err(cause)) => Ok(Err(cause))
    Err(issue) => Err(issue)
  }
}

///|
#export_name("clientConfirmNodeLocalPublication")
pub fn client_confirm_node_local_publication(
  original : NodeCommittedPublication,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  store : NodePublicationStore,
  current : () -> Unit,
  authorize_return : () -> Unit,
) -> Result[String, ClientNodePublicationWriteIssue] {
  let scope = original.scope
  if namespace_id != scope.namespace_id ||
    authority_scope_cid != scope.authority_scope_cid ||
    run_definition_cid != scope.run_definition_cid {
    return Err(OriginalChanged)
  }
  current()
  authorize_return()
  original
  .inspect(store, current, loan => {
    exact_publication_row(
      loan,
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      original.key,
      original.head,
    ).bind(_ => {
      exact_publication_row(
        loan,
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        original.identity,
        original.contract,
      )
    })
  })
  .map(_ => original.identity)
}

///|
extern "js" fn NodePublicationStore::read(
  self : Self,
  consume : (@node_journal.ReadRows, @node_sqlite.SqliteRecordLoan) -> Unit,
) -> Unit = "(store, consume) => { store.read(rows => { consume(rows, rows.recordLoan()); }); }"

///|
extern "js" fn NodePublicationStore::write(
  self : Self,
  consume : (
    @node_journal.ReadRows,
    @node_sqlite.SqliteRecordLoan,
    @node_sqlite.SqliteRecordWriteLoan,
  ) -> Unit,
) -> @node_sqlite.NodeSqliteWriteOutcome = "(store, consume) => store.writeObserved(rows => { consume(rows, rows.recordLoan(), rows.recordWriteLoan()); })"

///|
extern "js" fn NodePublicationSeal::binding(
  self : Self,
) -> @publication.PublicationContract = "(payload) => payload.binding"

///|
extern "js" fn NodePublicationSeal::with_point(
  self : Self,
  observe : (String, String, Int64, Bytes, Int64) -> Bool,
) -> Bool = "(payload, observe) => observe(payload.point.namespace, payload.point.key, payload.row.revision, payload.row.body, payload.physical.size)"

///|
extern "js" fn NodePublicationSeal::require_current(self : Self) -> Unit = "(payload) => { payload.physical.assertCurrent(); }"

///|
extern "js" fn node_read_publication_reservation(
  rows : @node_journal.ReadRows,
  namespace_name : String,
  key : String,
  absent : NodePublicationReservation?,
  present : (Int64, Int64) -> NodePublicationReservation?,
) -> NodePublicationReservation? =
  #|(rows, namespace, key, absent, present) => {
  #|  const reservation = rows.reservation({namespace, key});
  #|  return reservation === undefined ? absent : present(reservation.bytes, reservation.objects);
  #|}

///|
extern "js" fn node_publication_commit_reply(
  original : NodeCommittedPublication,
  key : String,
  recovered : Bool,
) -> NodePublicationCommitReply = "(original, key, recovered) => ({original, key, recovered})"

///|
/// Project an operation failure once at the Node boundary. A physical
/// rollback carries the same original exception as a returned failure.
#export_name("clientNodePublicationWriteError")
pub fn client_node_publication_write_error(
  issue : ClientNodePublicationWriteIssue,
) -> @node_journal.HostError {
  match issue {
    OriginalChanged =>
      node_publication_coded_error("PublicationStoreOriginalChanged")
    IndexConflict => node_publication_coded_error("PublicationIndexConflict")
    MalformedClock =>
      node_publication_coded_error("ERR_ENCODING_INVALID_ENCODED_DATA")
    ClockRegression => node_publication_coded_error("InvalidResultAccessClock")
    ClockReadRefused(cause) => node_publication_point_error(cause)
    RecordWriteRefused =>
      node_publication_plain_error("LocalSqliteRecordWriteNotApplied")
    CommitPlanFailure(cause) => node_publication_plan_error(cause)
    HostFailure(cause) => cause
    SqliteFailure(cause) => node_publication_sqlite_cause(cause)
  }
}

///|
fn node_publication_point_error(
  issue : @node_sqlite.SqlitePointIssue,
) -> @node_journal.HostError {
  match issue {
    PointHeaderInvalid =>
      node_publication_plain_error("LocalSqliteRecordHeaderUnavailable")
    PointChanged => node_publication_plain_error("LocalSqliteRecordChanged")
    PointUnfunded => node_publication_capacity_error()
  }
}

///|
extern "js" fn node_publication_plain_error(
  message : String,
) -> @node_journal.HostError = "(message) => new Error(message)"

///|
extern "js" fn node_publication_coded_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn node_publication_capacity_error() -> @node_journal.HostError = "() => new RangeError('DeliveryStorageReadCapacityExceeded')"

///|
extern "js" fn node_publication_plan_error(
  cause : @publication.PublicationCommitIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
extern "js" fn node_publication_sqlite_cause(
  cause : @node_sqlite.SqliteError,
) -> @node_journal.HostError = "(failure) => failure.cause"
