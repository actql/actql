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
struct NodeCommittedPublication {
  scope : @publication.PublicIndexRead
  key : String
  pointer : Bytes
  identity : String
  contract : Bytes
  payloads : FixedArray[NodePublicationSeal]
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
) -> Unit {
  current()
  if !loan.matches("metadata_deletion_fences", self.key, None) {
    node_publication_commit_error("PublicationStoreOriginalChanged")
  }
  for payload in self.payloads {
    payload.with_point((namespace_name, key, revision, body, size) => {
      if !node_publication_reservation_matches(rows, namespace_name, key, size) ||
        !loan.matches(namespace_name, key, Some({ revision, body, })) {
        node_publication_commit_error("PublicationStoreOriginalChanged")
      }
    })
    payload.require_current()
  }
}

///|
fn NodeCommittedPublication::apply(
  self : Self,
  rows : @publication.PublicationCommitStoreRows,
  store : NodePublicationStore,
  current : () -> Unit,
) -> Result[Bool, @node_journal.HostError] {
  let written = @node_journal.attempt(() => {
    store.write((original, read, write) => {
      self.verify_payloads(original, read, current)
      if !read.matches(
          @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
          self.key,
          None,
        ) {
        node_publication_commit_error("PublicationIndexConflict")
      }
      if rows.visit((namespace_name, key, body, exclusive) => {
          if exclusive || read.matches(namespace_name, key, None) {
            write.stage(namespace_name, key, None, body)
          } else if !read.matches(
              namespace_name,
              key,
              Some({ revision: 0L, body, }),
            ) {
            node_publication_commit_error("PublicationStoreOriginalChanged")
          }
          true
        })
        is Err(issue) {
        node_publication_commit_issue(issue)
      }
      for payload in self.payloads {
        payload.require_current()
      }
      current()
    })
  })
  let outcome : @publication.PublicationPublisherPhysicalCommit[
    Bool,
    @node_journal.HostError,
  ] = match written {
    Ok(_) => Committed(false)
    Err(cause) if node_publication_commit_unknown(cause) => Unknown(cause)
    Err(cause) => Refused(cause)
  }
  @publication.confirm_publication_store_commit(
    outcome,
    confirm_attempt=Some(() => {
      @node_journal.attempt(() => {
        store.read((original, loan) => {
          self.verify_payloads(original, loan, current)
          if rows.visit((namespace_name, key, body, _) => {
              if !loan.matches(
                  namespace_name,
                  key,
                  Some({ revision: 0L, body, }),
                ) {
                node_publication_commit_error("PublicationStoreOriginalChanged")
              }
              true
            })
            is Err(issue) {
            node_publication_commit_issue(issue)
          }
          current()
        })
        true
      })
    }),
  )
}

///|
/// The checked view and the original Store loans stay live through the
/// write and any same-attempt read-back.
#export_name("clientWithNodeLocalPublicationCommit")
pub fn client_with_node_local_publication_commit(
  validation : @client_local_host.ClientProgramValidation,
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
  NodePublicationCommitReply,
  @client_local_host.ClientProgramValidationIssue,
] {
  current()
  authorize_commit()
  let result = @client_local_host.with_program_commit_checker(validation, preparation => {
    let view = match preparation.finish_view() {
      Ok(view) => view
      Err(issue) => return Err(issue)
    }
    let outcome = if node_local_commit_originals_match(
        preparation, view, payloads,
      ) &&
      preparation.view_contract(view, 7) is Ok(index) &&
      @publication.project_public_index_read(index) is Ok(scope) &&
      @publication.publication_store_index_row(
        index, max_wire_bytes, max_nodes, max_depth,
      )
      is Ok((key, pointer)) {
      preparation
      .prepare_store_commit_rows_from_fixed_schemas(
        view, schemas, max_wire_bytes, max_nodes, max_depth,
      )
      .map(rows => {
        let original = {
          scope,
          key,
          pointer,
          payloads,
          identity: @publication.publication_contract_identity(index),
          contract: @utf8.encode(@publication.publication_contract_json(index)),
        }
        original
        .apply(rows, store, current)
        .bind(recovered => {
          @node_journal.attempt(() => {
            current()
            authorize_return()
            node_publication_commit_reply(original, key, recovered)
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
  })
  match result {
    Ok(Ok(reply)) => Ok(reply)
    Ok(Err(cause)) => node_rethrow_publication_commit(cause)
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
) -> String {
  let scope = original.scope
  if namespace_id != scope.namespace_id ||
    authority_scope_cid != scope.authority_scope_cid ||
    run_definition_cid != scope.run_definition_cid {
    node_publication_commit_error("PublicationStoreOriginalChanged")
  }
  current()
  authorize_return()
  store.read((rows, loan) => {
    original.verify_payloads(rows, loan, current)
    if !loan.matches(
        @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
        original.key,
        Some({ revision: 0L, body: original.pointer, }),
      ) ||
      !loan.matches(
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        original.identity,
        Some({ revision: 0L, body: original.contract, }),
      ) {
      node_publication_commit_error("PublicationStoreOriginalChanged")
    }
    current()
  })
  original.identity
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
) -> Unit = "(store, consume) => { store.write(rows => { consume(rows, rows.recordLoan(), rows.recordWriteLoan()); }); }"

///|
extern "js" fn NodePublicationSeal::binding(
  self : Self,
) -> @publication.PublicationContract = "(payload) => payload.binding"

///|
extern "js" fn NodePublicationSeal::with_point(
  self : Self,
  observe : (String, String, Int64, Bytes, Int64) -> Unit,
) -> Unit = "(payload, observe) => { observe(payload.point.namespace, payload.point.key, payload.row.revision, payload.row.body, payload.physical.size); }"

///|
extern "js" fn NodePublicationSeal::require_current(self : Self) -> Unit = "(payload) => { payload.physical.assertCurrent(); }"

///|
extern "js" fn node_publication_reservation_matches(
  rows : @node_journal.ReadRows,
  namespace_name : String,
  key : String,
  bytes : Int64,
) -> Bool =
  #|(rows, namespace, key, bytes) => {
  #|  const reservation = rows.reservation({namespace, key});
  #|  return reservation?.bytes === bytes && reservation.objects === 1n;
  #|}

///|
extern "js" fn node_publication_commit_reply(
  original : NodeCommittedPublication,
  key : String,
  recovered : Bool,
) -> NodePublicationCommitReply = "(original, key, recovered) => ({original, key, recovered})"

///|
extern "js" fn node_publication_commit_unknown(
  cause : @node_journal.HostError,
) -> Bool = "(cause) => cause?.code === 'LocalSqliteStoreCommitOutcomeUnknown'"

///|
extern "js" fn node_publication_commit_error(code : String) -> Unit = "(code) => { throw Object.assign(new Error(code), {code}); }"

///|
extern "js" fn node_publication_commit_issue(
  cause : @publication.PublicationCommitIssue,
) -> Unit = "(cause) => { throw Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'}); }"

///|
extern "js" fn node_rethrow_publication_commit(
  cause : @node_journal.HostError,
) -> Result[
  NodePublicationCommitReply,
  @client_local_host.ClientProgramValidationIssue,
] = "(cause) => { throw cause; }"
