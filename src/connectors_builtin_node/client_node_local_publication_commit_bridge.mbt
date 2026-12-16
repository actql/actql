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
  PublisherRefused(@publication.PublicationPublisherIssue)
  HostFailure(@node_journal.HostError)
  SqliteFailure(@node_sqlite.SqliteError)
}

///|
pub struct ClientNodeValuesPublication {
  accepted : @publication_host.ClientLocalNodeValuesPublicationOriginal
  prepare_terminal : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
  ) -> Result[
    @publication_host.ClientJournalPhysicalWritePlan?,
    ClientNodePublicationWriteIssue,
  ]
}

///|
priv struct NodeCommittedPublication {
  scope : @publication.PublicIndexRead
  key : String
  head : Bytes
  identity : String
  contract : Bytes
  payloads : FixedArray[NodePublicationSeal]
  captured_retention : @publication_host.ClientJournalPhysicalMutation?
}

///|
struct NodeValuesPublicationCommit {
  mut state : NodeValuesPublicationCommitState
}

///|
priv enum NodeValuesPublicationCommitState {
  Unentered
  Entered
  Uncertain(
    NodeCommittedPublication,
    @publication.CommittedPublicationConfirmation,
    @publication_host.ClientJournalPhysicalWritePlan?,
  )
  Refused(NodeCommittedPublication, ClientNodePublicationWriteIssue)
  Confirmed(NodeCommittedPublication)
  Failed(@node_journal.HostError)
}

///|
#export_name("clientCreateNodeValuesPublicationCommit")
pub fn client_create_node_values_publication_commit() -> NodeValuesPublicationCommit {
  { state: Unentered, }
}

///|
#export_name("clientNodeValuesPublicationCommitStarted")
pub fn client_node_values_publication_commit_started(
  commit : NodeValuesPublicationCommit,
) -> Bool {
  !(commit.state is Unentered)
}

///|
#export_name("clientBeginNodeValuesPublicationCommit")
pub fn client_begin_node_values_publication_commit(
  commit : NodeValuesPublicationCommit,
  current : () -> Unit,
) -> Unit {
  if !(commit.state is Unentered) {
    @node_journal.abort_write(node_publication_commit_already_attempted())
    return
  }
  current()
  commit.state = Entered
}

///|
#export_name("clientFailNodeValuesPublicationCommit")
pub fn client_fail_node_values_publication_commit(
  commit : NodeValuesPublicationCommit,
  cause : @node_journal.HostError,
) -> Unit {
  match commit.state {
    Uncertain(_, _, _) | Refused(_, _) => ()
    _ => commit.state = Failed(cause)
  }
}

///|
extern "js" fn node_publication_commit_already_attempted() -> @node_journal.HostError = "() => new TypeError('Original Node publication commit already attempted')"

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
fn NodeCommittedPublication::retire_result_staging(
  self : Self,
  write : @node_sqlite.SqliteRecordWriteLoan,
) -> Bool {
  self.payloads
  .iter()
  .all(payload => {
    payload.with_staging((namespace_name, key, revision, body) => {
      guard namespace_name == @payload.PUBLICATION_RESULT_STAGING_NAMESPACE &&
        revision == 0L &&
        @payload.PublicationResultStagingRecord::decode(key, revision, body)
        is Ok(staging) &&
        staging.run == self.scope.run_definition_cid &&
        staging.attempt == self.scope.publication_attempt_cid &&
        staging.index_key == self.key &&
        payload.with_point((_, material, _, _, size) => {
          material == key && size > 0L && size <= staging.max_bytes
        }) else {
        return false
      }
      write.remove_exact(namespace_name, key, { revision, body, })
    })
  })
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
priv struct NodeEffectSourcePublicationInputs {
  definition : @publication.PublicationContract
  authority : String
  sources : FixedArray[@publication.CapturedEffectSourceArtifact]
  max_record_bytes : Int32
  access : ClientNodeEffectJournalAccess
}

///|
fn NodeEffectSourcePublicationInputs::stage(
  self : Self,
  read : @node_sqlite.SqliteRecordLoan,
  write : @node_sqlite.SqliteRecordWriteLoan,
) -> Result[
  FixedArray[@publication_host.ClientJournalPhysicalRow],
  ClientNodePublicationWriteIssue,
] {
  let records = client_bind_node_publication_read(
    read,
    self.access.fund_body,
    None,
  )
  let originals = Array(capacity=self.sources.length())
  let definition = @publication.publication_contract_json(self.definition)
  for source in self.sources {
    let key = @publication.captured_effect_source_holding_cid(source)
    guard @publication.captured_effect_source_payload_facts(
        source,
        self.definition,
      )
      is Some(_) &&
      read_node_effect_source_custody_original(
        records,
        key,
        self.authority,
        self.max_record_bytes,
      )
      is Ok(original) &&
      original.row.revision == 0L &&
      original.custody.run_wire == definition &&
      original.custody.source_wire ==
      @publication.captured_effect_source_artifact_json(source) else {
      return Err(OriginalChanged)
    }
    let row = original.row
    guard write.replace_exact_at(
      NODE_EFFECT_CUSTODY_NAMESPACE,
      row.key,
      { revision: row.revision, body: row.body, },
      NODE_EFFECT_CUSTODY_PUBLISHED,
      row.body,
    ) else {
      return Err(OriginalChanged)
    }
    originals.push(row)
  }
  Ok(FixedArray::from_array(originals))
}

///|
fn node_published_effect_inputs_match(
  loan : @node_sqlite.SqliteRecordLoan,
  originals : FixedArray[@publication_host.ClientJournalPhysicalRow],
) -> Bool {
  originals
  .iter()
  .all(row => {
    loan.matches(
      NODE_EFFECT_CUSTODY_NAMESPACE,
      row.key,
      Some({ revision: NODE_EFFECT_CUSTODY_PUBLISHED, body: row.body, }),
    )
  })
}

///|
fn node_publication_terminal_matches(
  loan : @node_sqlite.SqliteRecordLoan,
  run_write : @publication_host.ClientJournalPhysicalWritePlan?,
) -> Bool {
  guard run_write is Some(completion) else { return true }
  let exact = (namespace_name, key, revision, body) => {
    loan.matches(namespace_name, key, Some({ revision, body, }))
  }
  if completion.mutations.is_empty() && completion.exact_replacement is None {
    !completion.guards.is_empty() &&
    completion.guards.all(original => {
      exact(
        original.namespace_name,
        original.row.key,
        original.row.revision,
        original.row.body,
      )
    })
  } else {
    completion.matches_successor(exact)
  }
}

///|
fn NodeCommittedPublication::apply(
  self : Self,
  plan : @publication.CommittedPublicationPlan,
  store : NodePublicationStore,
  current : () -> Unit,
  publication_account_current~ : () -> Bool = () => true,
  run_write? : @publication_host.ClientJournalPhysicalWritePlan,
  effect_inputs? : NodeEffectSourcePublicationInputs,
  observe_unknown? : () -> Unit,
  observe_refused? : (ClientNodePublicationWriteIssue) -> Unit,
) -> Result[
  @publication.CommittedPublicationAcknowledgement,
  ClientNodePublicationWriteIssue,
] {
  let staged_effect_inputs : Ref[
    FixedArray[@publication_host.ClientJournalPhysicalRow],
  ] = Ref([])
  let physical_outcome : Ref[@node_sqlite.NodeSqliteWriteOutcome?] = Ref(None)
  let result = plan.commit(
    node_committed_publication_issue,
    IndexConflict,
    stage => {
      let written = store.write((original, read, write) => {
        let staged = self
          .verify_payloads(original, read, current)
          .bind(_ => {
            stage(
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
          .bind(_ => {
            match effect_inputs {
              None => Ok(())
              Some(inputs) =>
                inputs
                .stage(read, write)
                .map(originals => staged_effect_inputs.val = originals)
            }
          })
        if staged is Err(issue) {
          @node_journal.abort_write(client_node_publication_write_error(issue))
          return
        }
        if run_write is Some(completion) &&
          !@node_journal.stage_publication_run_write(write, completion) {
          @node_journal.abort_write(
            client_node_publication_write_error(OriginalChanged),
          )
          return
        }
        if !self.retire_result_staging(write) {
          @node_journal.abort_write(
            client_node_publication_write_error(OriginalChanged),
          )
          return
        }
        for payload in self.payloads {
          payload.require_current()
        }
        current()
        // This is the last Account observation before the durable write.
        // The owner rolls back the staged rows if the grant was withdrawn.
        if !publication_account_current() {
          @node_journal.abort_write(
            client_node_publication_write_error(OriginalChanged),
          )
        }
      })
      physical_outcome.val = Some(written)
      node_publication_sqlite_outcome(written, @publication.CommitReported)
    },
    compare => {
      self.inspect(store, current, loan => {
        compare((namespace_name, key, body) => {
          exact_publication_row(loan, namespace_name, key, body)
        }).bind(_ => {
          guard node_published_effect_inputs_match(
              loan,
              staged_effect_inputs.val,
            ) &&
            self.payloads
            .iter()
            .all(payload => {
              payload.with_staging((namespace_name, key, _, _) => {
                loan.matches(namespace_name, key, None)
              })
            }) else {
            return Err(OriginalChanged)
          }
          if node_publication_terminal_matches(loan, run_write) {
            Ok(())
          } else {
            Err(OriginalChanged)
          }
        })
      })
    },
  )
  if result is Err(issue) {
    match physical_outcome.val {
      Some(@node_sqlite.ScopeCommitUnknown(_)) if observe_unknown
        is Some(retain) => retain()
      Some(@node_sqlite.ScopeWriteRefused(_)) if observe_refused is Some(retain) =>
        retain(issue)
      _ => ()
    }
  }
  result
}

///|
/// The checked view and the original Store loans stay live through the
/// write and any same-attempt read-back.
#export_name("clientWithNodeLocalPublicationCommit")
pub fn client_with_node_local_publication_commit(
  commit : NodeValuesPublicationCommit,
  validation : @client_local_host.ClientProgramValidation,
  publication : ClientNodeValuesPublication,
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
  publication_account_current : () -> Bool,
) -> Result[
  Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue],
  @client_local_host.ClientProgramValidationIssue,
] {
  current()
  authorize_commit()
  @client_local_host.with_program_commit_checker(validation, preparation => {
    apply_node_local_publication_commit(
      commit, preparation, publication, original_store, schemas, payloads, max_wire_bytes,
      max_nodes, max_depth, store, current, authorize_return, publication_account_current,
    )
  })
}

///|
#export_name("clientWithNodeRetainedPublicationCommit")
pub fn client_with_node_retained_publication_commit(
  commit : NodeValuesPublicationCommit,
  validation : ClientStorePublicationValidation,
  publication : ClientNodeValuesPublication,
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
  publication_account_current : () -> Bool,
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
    commit, preparation, publication, original_store, schemas, payloads, max_wire_bytes,
    max_nodes, max_depth, store, current, authorize_return, publication_account_current,
  ).map_err(issue => Commit(issue))
}

///|
fn apply_node_local_publication_commit(
  commit : NodeValuesPublicationCommit,
  preparation : @publication.PublicationCommitPreparation,
  publication : ClientNodeValuesPublication,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  payloads : FixedArray[NodePublicationSeal],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  store : NodePublicationStore,
  current : () -> Unit,
  authorize_return : () -> Unit,
  publication_account_current : () -> Bool,
) -> Result[
  Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue],
  @publication.PublicationCommitIssue,
] {
  let view = match preparation.finish_view() {
    Ok(view) => view
    Err(issue) => return Err(issue)
  }
  let accepted = publication.accepted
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
        original_store, accepted, request, limits,
      )
      .bind(context => context.prepare_publication(rows, limits))
      .map_err(node_committed_publication_issue)
      .bind(plan => {
        let captured_retention = match
          accepted.captured_result_retention(rows) {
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
        let expected = match plan.confirmation() {
          Ok(expected) => expected
          Err(issue) => return Err(node_committed_publication_issue(issue))
        }
        (publication.prepare_terminal)(preparation, view)
        .bind(run_write => {
          original.apply(
            plan,
            store,
            current,
            publication_account_current~,
            run_write?,
            observe_unknown=() => {
              commit.state = Uncertain(original, expected, run_write)
            },
            observe_refused=issue => commit.state = Refused(original, issue),
          )
        })
        .bind(acknowledgement => {
          @node_journal.attempt(() => {
            current()
            authorize_return()
            commit.state = Confirmed(original)
            let recovered = acknowledgement is @publication.CommitRecovered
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
pub(all) struct ClientNodeEffectPublicationCapture {
  invocation : @publication.PublicationContract
  definitions : FixedArray[@publication.PublicationContract]
  artifacts : FixedArray[@publication.PublicationContract]
  derivations : FixedArray[@publication.PublicationContract]
  orderings : FixedArray[@publication.PublicationContract]
  retentions : FixedArray[@publication.PublicationContract]
  durable_bindings : FixedArray[@publication.PublicationContract]
  manifest : @publication.PublicationContract
  computation_receipt : @publication.PublicationContract
  captured_run : @publication.PublicationContract
  prepared_capture : @publication.PreparedCapturedEffectRun?
}

///|
pub struct ClientNodeRetainedEffectPublication {
  preparation : @publication.PublicationCommitPreparation
  evidence : @publication.EffectfulFinalRunEvidence
  sources : FixedArray[@publication.CapturedEffectSourceArtifact]
}

///|
#export_name("clientPrepareNodeResumedEffectPublication")
pub fn client_prepare_node_resumed_effect_publication(
  opened : ClientNodeEffectOpenedResume,
  receipts : @publication_host.ClientEffectDispatchReceiptSet,
  capture : ClientNodeEffectPublicationCapture,
  preview : @publication.EffectPreviewIdentity,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  now : Int64,
  limits : @publication.CommittedPublicationLimits,
  max_workspace : Int32,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
) -> Result[
  ClientNodeRetainedEffectPublication,
  ClientNodePublicationWriteIssue,
] {
  prepare_node_retained_effect_publication(
    opened.material.original.definition,
    receipts.outcomes,
    capture,
    preview,
    request,
    attempt,
    now,
    limits,
    max_workspace,
    sources,
  )
}

///|
#export_name("clientPrepareNodeRecordedEffectPublication")
pub fn client_prepare_node_recorded_effect_publication(
  opened : ClientNodeRecordedEffectOriginal,
  receipts : ClientNodeRecordedEffectReceipts,
  capture : ClientNodeEffectPublicationCapture,
  preview : @publication.EffectPreviewIdentity,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  now : Int64,
  limits : @publication.CommittedPublicationLimits,
  max_workspace : Int32,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
) -> Result[
  ClientNodeRetainedEffectPublication,
  ClientNodePublicationWriteIssue,
] {
  prepare_node_retained_effect_publication(
    opened.original.definition,
    receipts.outcomes(),
    capture,
    preview,
    request,
    attempt,
    now,
    limits,
    max_workspace,
    sources,
  )
}

///|
#export_name("clientPrepareNodeDirectEffectPublication")
pub fn client_prepare_node_direct_effect_publication(
  prepared : ClientNodeDirectEffectPrepared,
  receipts : @publication_host.ClientDirectEffectReceipts,
  capture : ClientNodeEffectPublicationCapture,
  preview : @publication.EffectPreviewIdentity,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  now : Int64,
  limits : @publication.CommittedPublicationLimits,
  max_workspace : Int32,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
) -> Result[
  ClientNodeRetainedEffectPublication,
  ClientNodePublicationWriteIssue,
] {
  prepare_node_retained_effect_publication(
    prepared.ledger.publication_definition(),
    receipts.outcomes,
    capture,
    preview,
    request,
    attempt,
    now,
    limits,
    max_workspace,
    sources,
  )
}

///|
fn prepare_node_retained_effect_publication(
  definition : @publication.PublicationContract,
  outcomes : @publication.EffectSetApplyReceiptEvidence,
  capture : ClientNodeEffectPublicationCapture,
  preview : @publication.EffectPreviewIdentity,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  now : Int64,
  limits : @publication.CommittedPublicationLimits,
  max_workspace : Int32,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
) -> Result[
  ClientNodeRetainedEffectPublication,
  ClientNodePublicationWriteIssue,
] {
  let { wire_bytes, nodes, depth, } = limits
  let definitions = capture.definitions.iter().collect()
  let artifacts = capture.artifacts.iter().collect()
  let bindings = capture.durable_bindings.iter().collect()
  guard @admitted.epoch_milliseconds_timestamp(now) is Some(at) &&
    @publication.admit_retained_effectful_computation(
      definition,
      capture.invocation,
      definitions,
      artifacts,
      capture.manifest,
      capture.computation_receipt,
      capture.captured_run,
      preview,
      wire_bytes,
      nodes,
      depth,
      prepared=capture.prepared_capture,
    )
    is Ok(computation) &&
    computation.matches_source_holdings(sources) &&
    @publication.issue_retained_effectful_final_run_from_outcomes(
      computation,
      capture.derivations.iter().collect(),
      capture.orderings.iter().collect(),
      capture.retentions.iter().collect(),
      outcomes,
      wire_bytes,
      nodes,
      depth,
    )
    is Ok(evidence) &&
    @publication.issue_public_index_entry(
      definition,
      capture.invocation,
      capture.manifest,
      @publication.effectful_final_run_evidence_receipt(evidence),
      capture.captured_run,
      bindings,
      request,
      attempt,
      at,
      wire_bytes,
      nodes,
      depth,
    )
    is Ok(index) &&
    @publication.prepare_retained_effectful_publication_commit_check(
      evidence, bindings, request, attempt, index, wire_bytes, nodes, depth, max_workspace,
    )
    is Ok(preparation) else {
    return Err(OriginalChanged)
  }
  Ok({ preparation, evidence, sources, })
}

///|
pub(all) struct ClientNodeEffectResultGeneration {
  binding : @publication.PublicationContract
  row : @publication_host.ClientJournalPhysicalRow
  physical : ClientNodeEffectPayloadGeneration
}

///|
fn read_node_effect_result_generations(
  preparation : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  journal : @node_journal.Journal,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  FixedArray[ClientNodeEffectResultGeneration],
  ClientNodePublicationWriteIssue,
] {
  let selection = match
    (
      preparation.prepared_result_payloads(view),
      preparation.view_contract(view, 6),
    ) {
    (Ok(results), Ok(attempt)) =>
      Ok((results, @publication.publication_contract_identity(attempt)))
    _ => Err(ClientNodePublicationWriteIssue::OriginalChanged)
  }
  guard selection is Ok((results, attempt)) else { return Err(OriginalChanged) }
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let records = client_bind_node_publication_read(
      rows.record_reader(),
      access.fund_body,
      None,
    )
    fn read(namespace_name : String, key : String, bound : Int32) {
      records.point(namespace_name, key, bound.to_int64())
    }
    let generations = Array(capacity=results.length())
    for (material, binding) in results {
      guard @client_local_run.observe_local_sdk_exact_result_payload(
          attempt, material, read,
        )
        is Ok(payload) else {
        return Err(ClientNodePublicationWriteIssue::OriginalChanged)
      }
      generations.push({
        binding,
        row: payload.sealed_row,
        physical: node_effect_payload_generation(
          payload,
          "sha256:" + material.physical_sha256,
        ),
      })
    }
    Ok(FixedArray::from_array(generations))
  })
  .map_err(cause => HostFailure(cause))
  .bind(value => value)
}

///|
pub(all) struct ClientNodeEffectPublisherAccess {
  journal : ClientNodeEffectJournalAccess
  fund_construction : (Int64) -> Bool
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy
  principal : String
  connection : String
  account : () -> AuthorizationAccount
}

///|
#export_name("clientCommitNodeResumedEffectPublication")
pub fn client_commit_node_resumed_effect_publication(
  draft : ClientNodeRetainedEffectPublication,
  opened : ClientNodeEffectOpenedResume,
  receipts : @publication_host.ClientEffectDispatchReceiptSet,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  journal : @node_journal.Journal,
  bind_payload : (ClientNodeEffectResultGeneration) -> NodePublicationSeal,
  clock : () -> Int64,
  limits : @publication.CommittedPublicationLimits,
  store : NodePublicationStore,
  access : ClientNodeEffectPublisherAccess,
) -> Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue] {
  let { intent_id, claim, resume_binding, .. } = opened.input
  commit_node_effect_publication(
    draft,
    opened.material.original.definition,
    @publication_host.ResumedEffect(intent_id, claim, resume_binding),
    receipts,
    original_store,
    schemas,
    journal,
    bind_payload,
    clock,
    limits,
    store,
    access,
  )
}

///|
#export_name("clientCommitNodeRecordedEffectPublication")
pub fn client_commit_node_recorded_effect_publication(
  draft : ClientNodeRetainedEffectPublication,
  opened : ClientNodeRecordedEffectOriginal,
  receipts : ClientNodeRecordedEffectReceipts,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  journal : @node_journal.Journal,
  bind_payload : (ClientNodeEffectResultGeneration) -> NodePublicationSeal,
  clock : () -> Int64,
  limits : @publication.CommittedPublicationLimits,
  store : NodePublicationStore,
  access : ClientNodeEffectPublisherAccess,
) -> Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue] {
  match (opened.owner, receipts) {
    (
      RecordedCheckpointEffect(_, _, checkpoint_cid),
      RecordedCheckpointReceipts(original),
    ) =>
      commit_node_effect_publication(
        draft,
        opened.original.definition,
        @publication_host.CatalogEffectReconciliation(
          checkpoint_cid,
          opened.run,
        ),
        original,
        original_store,
        schemas,
        journal,
        bind_payload,
        clock,
        limits,
        store,
        access,
      )
    (RecordedDirectEffect(ledger, capture), RecordedDirectReceipts(original)) =>
      commit_node_direct_effect_publication(
        draft,
        ledger.publication_ledger(),
        capture,
        original,
        original_store,
        schemas,
        journal,
        bind_payload,
        limits,
        store,
        access,
      )
    _ => Err(OriginalChanged)
  }
}

///|
fn commit_node_effect_publication(
  draft : ClientNodeRetainedEffectPublication,
  definition : @publication.PublicationContract,
  owner : @publication_host.ClientEffectTerminalOwner,
  receipts : @publication_host.ClientEffectDispatchReceiptSet,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  journal : @node_journal.Journal,
  bind_payload : (ClientNodeEffectResultGeneration) -> NodePublicationSeal,
  clock : () -> Int64,
  limits : @publication.CommittedPublicationLimits,
  store : NodePublicationStore,
  access : ClientNodeEffectPublisherAccess,
) -> Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue] {
  commit_node_retained_effect_publication(
    draft,
    definition,
    original_store,
    schemas,
    journal,
    bind_payload,
    limits,
    store,
    access,
    (request, attempt, account) => {
      receipts.install_resumed_effect_publisher(
        access.policy,
        original_store,
        request,
        attempt,
        access.principal,
        access.connection,
        account,
        access.journal.current,
      )
    },
    (rows, fund) => receipts.captured_result_retention(rows, fund),
    request => {
      receipts.committed_publication_context(original_store, request, limits)
    },
    (evidence, preparation, view) => {
      receipts.prepare_published_run_with_owner(
        owner,
        evidence,
        preparation,
        view,
        clock(),
        (bytes, nodes, depth) => access.journal.fund_output(bytes, nodes, depth),
      )
    },
  )
}

///|
#export_name("clientCommitNodeDirectEffectPublication")
pub fn client_commit_node_direct_effect_publication(
  draft : ClientNodeRetainedEffectPublication,
  prepared : ClientNodeDirectEffectPrepared,
  receipts : @publication_host.ClientDirectEffectReceipts,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  bind_payload : (ClientNodeEffectResultGeneration) -> NodePublicationSeal,
  limits : @publication.CommittedPublicationLimits,
  store : NodePublicationStore,
  access : ClientNodeEffectPublisherAccess,
) -> Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue] {
  guard prepared.available else { return Err(OriginalChanged) }
  commit_node_direct_effect_publication(
    draft,
    prepared.ledger,
    prepared.execution,
    receipts,
    original_store,
    schemas,
    prepared.journal,
    bind_payload,
    limits,
    store,
    access,
  )
}

///|
fn commit_node_direct_effect_publication(
  draft : ClientNodeRetainedEffectPublication,
  ledger : @publication_host.ClientDirectEffectLedgerPlan,
  ownership_row : @publication_host.ClientJournalPhysicalExactRow,
  receipts : @publication_host.ClientDirectEffectReceipts,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  journal : @node_journal.Journal,
  bind_payload : (ClientNodeEffectResultGeneration) -> NodePublicationSeal,
  limits : @publication.CommittedPublicationLimits,
  store : NodePublicationStore,
  access : ClientNodeEffectPublisherAccess,
) -> Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue] {
  commit_node_retained_effect_publication(
    draft,
    ledger.publication_definition(),
    original_store,
    schemas,
    journal,
    bind_payload,
    limits,
    store,
    access,
    (request, attempt, account) => {
      ledger.install_publisher(
        access.policy,
        original_store,
        request,
        attempt,
        access.principal,
        access.connection,
        account,
        access.journal.current,
      )
    },
    (rows, fund) => ledger.captured_result_retention(rows, fund),
    request => {
      ledger.committed_publication_context(original_store, request, limits)
    },
    (evidence, _, _) => {
      ledger
      .publication_guards(receipts, evidence)
      .map(plan => {
        ..plan,
        guards: FixedArray::from_array(
          Array::from_iter(plan.guards.iter()) + [ownership_row],
        ),
      })
    },
  )
}

///|
fn commit_node_retained_effect_publication(
  draft : ClientNodeRetainedEffectPublication,
  definition : @publication.PublicationContract,
  original_store : @publication_host.ClientLocalPublicationStoreOriginal,
  schemas : FixedArray[String],
  journal : @node_journal.Journal,
  bind_payload : (ClientNodeEffectResultGeneration) -> NodePublicationSeal,
  limits : @publication.CommittedPublicationLimits,
  store : NodePublicationStore,
  access : ClientNodeEffectPublisherAccess,
  install_publisher : (
    @publication.PublicationContract,
    @publication.PublicationContract,
    () -> @authorization.AdmittedAccountConfiguration?,
  ) -> Result[
    @publication.PublicationPublisherPort,
    @publication.PublicationPublisherIssue,
  ],
  retain_result : (
    @publication.PublicationCommitStoreRows,
    (@publication_host.ClientTaskPolicyConstructionStage) -> Bool,
  ) -> Result[
    @publication_host.ClientJournalPhysicalMutation?,
    @publication.CommittedPublicationIssue,
  ],
  bind_commit : (@publication.PublicationContract) -> Result[
    @publication_host.CommittedReadContext,
    @publication.CommittedPublicationIssue,
  ],
  prepare_run : (
    @publication.EffectfulFinalRunEvidence,
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
  ) -> Result[
    @publication_host.ClientJournalPhysicalWritePlan,
    @publication_host.ClientEffectResolutionOriginalIssue,
  ],
) -> Result[NodePublicationCommitReply, ClientNodePublicationWriteIssue] {
  access.journal.assert_current()
  let { preparation, evidence, sources, } = draft
  match finish_node_values_stored_work(steps => preparation.advance(steps)) {
    Ok(_) => ()
    Err(Commit(issue)) => return Err(CommitPlanFailure(issue))
    Err(_) => {
      preparation.cancel()
      return Err(OriginalChanged)
    }
  }
  let view = match preparation.finish_view() {
    Ok(value) => value
    Err(issue) => return Err(CommitPlanFailure(issue))
  }
  let payloads = match
    read_node_effect_result_generations(
      preparation,
      view,
      journal,
      access.journal,
    ).bind(originals => {
      @node_journal.attempt(() => originals.map(bind_payload)).map_err(cause => {
        HostFailure(cause)
      })
    }) {
    Ok(value) => value
    Err(issue) => {
      let _ = preparation.release_view(view)
      return Err(issue)
    }
  }
  let result = if node_local_commit_originals_match(preparation, view, payloads) &&
    preparation.view_contract(view, 5) is Ok(request) &&
    preparation.view_contract(view, 6) is Ok(attempt) &&
    preparation.view_contract(view, 7) is Ok(index) &&
    @publication.project_publication_index_audit(index) is Ok(scope) &&
    (
      !scope.durable_result_binding_cids.is_empty() ||
      preparation.effect_without_results(view)
    ) {
    install_publisher(request, attempt, () => {
      match (access.account)().state {
        @authorization.Admitted(account) => Some(account)
        _ => None
      }
    })
    .map_err(issue => PublisherRefused(issue))
    .bind(port => {
      let authority = original_store.authority()
      port
      .check(request, attempt, authority, Commit, Some(index))
      .map_err(issue => PublisherRefused(issue))
      .bind(_ => {
        preparation
        .prepare_store_commit_rows_from_fixed_schemas(
          view,
          schemas,
          limits.wire_bytes,
          limits.nodes,
          limits.depth,
        )
        .map_err(issue => CommitPlanFailure(issue))
      })
      .bind(rows => {
        retain_result(rows, stage => {
          match
            @publication_host.client_task_policy_construction_capacity(stage) {
            Some((_, peak)) => (access.fund_construction)(peak)
            None => false
          }
        })
        .bind(retention => {
          bind_commit(request)
          .bind(context => context.prepare_publication(rows, limits))
          .map(plan => (plan, retention))
        })
        .map_err(node_committed_publication_issue)
      })
      .bind(prepared => {
        let (plan, captured_retention) = prepared
        let terminal = match prepare_run(evidence, preparation, view) {
          Ok(value) => value
          Err(_) => return Err(OriginalChanged)
        }
        let (key, head) = plan.head_row()
        let publication : NodeCommittedPublication = {
          scope,
          key,
          head,
          payloads,
          captured_retention,
          identity: @publication.publication_contract_identity(index),
          contract: @utf8.encode(@publication.publication_contract_json(index)),
        }
        publication
        .apply(
          plan,
          store,
          () => access.journal.assert_current(),
          run_write=terminal,
          effect_inputs={
            definition,
            authority,
            sources,
            max_record_bytes: limits.wire_bytes,
            access: access.journal,
          },
        )
        .bind(acknowledgement => {
          let recovered = acknowledgement is @publication.CommitRecovered
          port
          .check(request, attempt, authority, ReturnCommitted, Some(index))
          .map_err(issue => PublisherRefused(issue))
          .map(_ => node_publication_commit_reply(publication, key, recovered))
        })
      })
    })
  } else {
    Err(OriginalChanged)
  }
  let released = preparation.release_view(view)
  result.bind(reply => {
    released.map(_ => reply).map_err(issue => CommitPlanFailure(issue))
  })
}

///|
#export_name("clientConfirmNodeLocalPublication")
pub fn client_confirm_node_local_publication(
  commit : NodeValuesPublicationCommit,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  store : NodePublicationStore,
  current : () -> Unit,
  authorize_return : () -> Unit,
  publication_account_refused : () -> Bool,
) -> Result[NodeValuesPublicationObservation, ClientNodePublicationWriteIssue] {
  let original = match commit.state {
    Unentered => return Ok(node_values_publication_observation_absent())
    Entered =>
      return Err(
        HostFailure(
          node_publication_coded_error("PublicationCommitObservationPending"),
        ),
      )
    Refused(_, _) if publication_account_refused() =>
      return Ok(node_values_publication_observation_absent())
    Failed(cause) =>
      if publication_account_refused() {
        // The Account check refused before the durable write. There is no
        // publication to observe after the staged rows have rolled back.
        return Ok(node_values_publication_observation_absent())
      } else {
        return Err(HostFailure(cause))
      }
    Refused(original, _) | Uncertain(original, _, _) | Confirmed(original) =>
      original
  }
  let scope = original.scope
  if namespace_id != scope.namespace_id ||
    authority_scope_cid != scope.authority_scope_cid ||
    run_definition_cid != scope.run_definition_cid {
    return Err(OriginalChanged)
  }
  current()
  authorize_return()
  if commit.state is Refused(_, failure) {
    // Even a refused Write can have found another publication at this key.
    // Release the unpublished original only after a current Read proves absence.
    return original
      .inspect(store, current, loan => {
        if loan.matches(
            @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
            original.key,
            None,
          ) &&
          original.payloads
          .iter()
          .all(payload => {
            payload.with_staging((namespace_name, key, revision, body) => {
              loan.matches(namespace_name, key, Some({ revision, body, }))
            })
          }) {
          Ok(())
        } else {
          Err(failure)
        }
      })
      .map(_ => node_values_publication_observation_absent())
  }
  if commit.state is Uncertain(_, expected, run_write) {
    return original
      .inspect(store, current, loan => {
        expected
        .compare(node_committed_publication_issue, (namespace_name, key, body) => {
          exact_publication_row(loan, namespace_name, key, body)
        })
        .bind(_ => {
          if node_publication_terminal_matches(loan, run_write) {
            Ok(())
          } else {
            Err(OriginalChanged)
          }
        })
      })
      .map(_ => {
        commit.state = Confirmed(original)
        node_values_publication_observation_present(original.identity)
      })
  }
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
  .map(_ => node_values_publication_observation_present(original.identity))
}

///|
#external
pub type NodeValuesPublicationObservation

///|
extern "js" fn node_values_publication_observation_absent() -> NodeValuesPublicationObservation = "() => undefined"

///|
extern "js" fn node_values_publication_observation_present(
  identity : String,
) -> NodeValuesPublicationObservation = "(identity) => identity"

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
extern "js" fn NodePublicationSeal::with_staging(
  self : Self,
  observe : (String, String, Int64, Bytes) -> Bool,
) -> Bool =
  #|(payload, observe) => {
  #|  const row = payload.staging;
  #|  return row === undefined || observe(row.key.namespace, row.key.key, row.revision, row.body);
  #|}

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
    PublisherRefused(_) =>
      node_publication_coded_error("PublicationAccessDenied")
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
