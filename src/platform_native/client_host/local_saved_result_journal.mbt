///|
/// The write reply keeps its own physical connection and original plan.
struct NativeSavedResultWriteAttempt {
  database : @sqlite.Database
  changes : FixedArray[@host.ClientJournalPhysicalMutation]
  confirm_clock : (() -> Unit)?
  confirmed_store : @sqlite.NativeStoreOperationOriginal?
  mut observed : Bool
}

///|
fn native_saved_result_commit_observation(
  issue : NativeClientRunJournalIssue,
) -> @sqlite.NativeSqliteTransactionObservation? {
  match issue {
    JournalStepFailed(
      SqlStep(@sqlite.Commit, observation)
      | ScopeStep(@sqlite.Commit, _, Some(observation))
      | CommitSuccessorObserved(observation),
      _,
    ) => Some(observation)
    _ => None
  }
}

///|
// The opening Read's clock point belongs to the START transaction.
fn plan_native_saved_result_write_clock(
  plan : @host.ClientJournalPhysicalWritePlan,
  delivery_clock : (@host.ClientJournalPhysicalWritePlan, () -> Unit)?,
) -> (@host.ClientJournalPhysicalWritePlan, (() -> Unit)?) {
  match delivery_clock {
    Some((clock, confirm)) if plan.mutations
      .iter()
      .any(mutation => {
        mutation.target.namespace_name ==
        @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE
      }) =>
      (
        @host.ClientJournalPhysicalWritePlan::{
          guards: FixedArray::from_array(
            plan.guards.iter().concat(clock.guards.iter()).collect(),
          ),
          mutations: FixedArray::from_array(
            clock.mutations.iter().concat(plan.mutations.iter()).collect(),
          ),
          exact_replacement: plan.exact_replacement,
        },
        Some(confirm),
      )
    _ => (plan, None)
  }
}

///|
/// Reuse the Native Journal's exact guards, conditional writes and return
/// classification. Only a physically issued COMMIT can lend its attempt.
pub fn[Mark, Issue, Cause] compare_exchange_native_saved_result_plan(
  with_read : (
    (NativeLocalJournalCapture) -> Result[
      NativeJournalCommitReceipt,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[NativeJournalCommitReceipt, Issue],
  plan : @host.ClientJournalPhysicalWritePlan,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  commit_issue : (NativeClientRunJournalIssue) -> Issue,
  commit_cause : (NativeClientRunJournalIssue) -> Cause,
  return_cause : (Issue) -> Cause?,
  delivery_reservation~ : (String, @host.ClientJournalPhysicalCapacity)? = None,
  delivery_clock~ : (@host.ClientJournalPhysicalWritePlan, () -> Unit)? = None,
  delivery_deletion~ : @host.LocalSDKDeliveryDeletionFence? = None,
) -> @host.ClientJournalCommitObservation[
  Mark,
  NativeSavedResultWriteAttempt,
  Cause,
  Issue,
] {
  let original_database : Ref[@sqlite.Database?] = Ref(None)
  let original_store : Ref[@sqlite.NativeStoreOperationOriginal?] = Ref(None)
  let commit_failure : Ref[NativeClientRunJournalIssue?] = Ref(None)
  let (write_plan, confirm_clock) = plan_native_saved_result_write_clock(
    plan, delivery_clock,
  )
  let outcome = compare_exchange_native_journal_plan(
    write => {
      with_read(capture => {
        if capture.opening is JournalAcquired(host) {
          original_database.val = Some(host.database)
          original_store.val = capture.original_resources.bind(resources => {
            resources
            .bound_journal_route(host.database)
            .bind(route => route.bridge)
          })
        }
        write(capture)
      })
    },
    write_plan,
    current,
    issue => {
      // The Journal preserves the physical COMMIT failure even when returning
      // the enclosing Read fails. Keep that same observation with this plan.
      commit_failure.val = Some(issue)
      commit_cause(issue)
    },
    return_cause,
    delivery_reservation~,
    delivery_deletion~,
  )
  match outcome {
    @host.Committed(_) => {
      if confirm_clock is Some(confirm) {
        confirm()
      }
      Committed(None)
    }
    @host.Conflict(issue) => Conflict(issue)
    @host.DefinitelyNotCommitted(issue) => DefinitelyNotCommitted(issue)
    @host.Unavailable(issue) => Unavailable(issue)
    @host.OutcomeUnknown(confirmed, cause) => {
      guard original_database.val is Some(database) &&
        commit_failure.val is Some(issue) &&
        native_saved_result_commit_observation(issue) is Some(observation) else {
        return OutcomeUnknown(None, cause)
      }
      if observation.result is Err({ reply: @sqlite.SqlNotIssued, .. }) {
        DefinitelyNotCommitted(commit_issue(issue))
      } else {
        OutcomeUnknown(
          Some({
            database,
            changes: plan.mutations,
            confirm_clock,
            confirmed_store: confirmed.bind(_ => original_store.val),
            observed: false,
          }),
          cause,
        )
      }
    }
  }
}

///|
pub fn[Mark, Evidence, Cause] read_native_saved_result_attempt(
  store : @publication_store.Store,
  attempt : NativeSavedResultWriteAttempt,
  plan : @host.ClientSavedResultReadPlan[Mark],
  confirm : (
    @host.ClientJournalReadReply[
      @host.ClientSavedResultOriginal[Evidence],
      Mark,
    ],
  ) -> Bool,
  storage_cause : (@publication_store.NativePublicationStoreIssue) -> Cause,
) -> Result[Bool, @host.ClientSavedResultReadIssue[Cause]] {
  guard plan is @host.ObserveSavedResultWrite(_, changes) &&
    physical_equal(attempt.changes, changes) &&
    !attempt.observed else {
    return Err(SavedResultAttemptUnresolved)
  }
  // Fence reentry during observation. A returned comparison is conclusive;
  // a failed physical lookup still belongs to this same terminal attempt.
  attempt.observed = true
  let observed = if attempt.confirmed_store is Some(original) {
    if !store.matches_original_operation(original) {
      attempt.observed = false
      return Err(
        SavedResultStorageFailure(
          storage_cause(@publication_store.StateCollision),
        ),
      )
    }
    // The same Journal Read already matched each key, revision and byte of
    // the full Write plan, including the optional delivery clock.
    let rows = changes.map(change => {
      Some(@host.ClientJournalPhysicalRow::{
        key: change.target.key,
        revision: change.successor_revision(),
        body: change.body,
      })
    })
    Ok(confirm({ original: SavedResultWriteOriginal(rows), stamp: None, }))
  } else {
    store.observe_saved_result_commit(attempt.database, changes, rows => {
      confirm({ original: SavedResultWriteOriginal(rows), stamp: None, })
    })
  }
  if observed is Err(_) {
    attempt.observed = false
  }
  if observed is Ok(true) && attempt.confirm_clock is Some(confirm) {
    confirm()
  }
  observed.map_err(cause => SavedResultStorageFailure(storage_cause(cause)))
}

///|
pub(all) enum NativeSavedResultCause {
  SavedResultNativeStore(@publication_store.NativePublicationStoreIssue)
  SavedResultNativeJournal(NativeClientRunJournalIssue)
  SavedResultNativeBinding(NativeLocalReadBindingIssue)
  SavedResultHttpsDelivery(
    @local_run.LocalSDKReadDeliveryObservationIssue[
      @publication_store.NativePublicationStoreIssue,
    ],
  )
}

///|
/// The selected body and its schema came from the opening Read. Core lends
/// this evidence only after START returns, and retains no SQL callback.
struct NativeSavedResultEvidence {
  capture : NativeLocalJournalCapture
  selected : @publication.CommittedResultRead
  schema : String
  max_bytes : Int64
  request_scope : String
  evidence_capacity : @host.ClientJournalPhysicalCapacity
  clock : (String, String, @host.ClientJournalPhysicalWritePlan)?
  deletion : @host.LocalSDKDeliveryDeletionFence
}

///|
pub type NativeSavedResultReadReply = @host.ClientJournalReadReply[
  @host.ClientSavedResultOriginal[NativeSavedResultEvidence],
  @host.ClientJournalOriginalDataStamp,
]

///|
/// Assemble Core's ports around the CLI's original synchronous Read and Write
/// loans. Each callback must return its original before the next Core step.
pub fn[Cause] bind_native_saved_result_ports(
  store : @publication_store.Store,
  request : @host.ClientSavedResultReadRequest,
  max_row_bytes : Int32,
  read : (String) -> Result[
    NativeSavedResultReadReply,
    @host.ClientSavedResultReadIssue[Cause],
  ],
  write : (
    (NativeLocalJournalCapture) -> Result[
      NativeJournalCommitReceipt,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[
    NativeJournalCommitReceipt,
    @host.ClientSavedResultReadIssue[Cause],
  ],
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  cause : (NativeSavedResultCause) -> Cause,
  material_nodes~ : Int32? = None,
) -> (
  @host.ClientSavedResultJournal[
    @host.ClientJournalOriginalDataStamp,
    NativeSavedResultEvidence,
    NativeSavedResultWriteAttempt,
    Cause,
  ],
  @host.ClientSavedResultMaterialPort[NativeSavedResultEvidence, Cause],
) {
  let storage = issue => cause(SavedResultNativeStore(issue))
  let commit = issue => cause(SavedResultNativeJournal(issue))
  (
    {
      read_original: plan => {
        match plan {
          @host.ReadSavedResult(at) => read(at)
          @host.ObserveSavedResultWrite(_, _) =>
            Err(SavedResultOriginalMismatch)
        }
      },
      compare_exchange: (plan, evidence) => {
        compare_exchange_native_saved_result_plan(
          write,
          plan,
          current,
          issue => @host.SavedResultStorageFailure(commit(issue)),
          commit,
          issue => {
            match issue {
              @host.SavedResultStorageFailure(cause) => Some(cause)
              _ => None
            }
          },
          delivery_reservation=Some(
            (evidence.request_scope, evidence.evidence_capacity),
          ),
          delivery_clock=evidence.clock.map(clock => {
            let (key, at, plan) = clock
            (plan, () => store.publication_clocks().confirm(key, at))
          }),
          delivery_deletion=Some(evidence.deletion),
        )
      },
      read_attempt: (attempt, plan, confirm) => {
        read_native_saved_result_attempt(store, attempt, plan, confirm, storage)
      },
    },
    {
      open: (selected, format, evidence) => {
        guard physical_equal(selected, evidence.selected) &&
          format == request.format else {
          return Err(storage(@publication_store.StateCollision))
        }
        evidence
        .with_material_read(store, cause, () => {
          store.open_saved_result_material(
            selected,
            format,
            evidence.schema,
            request.chunk_bytes,
            max_row_bytes,
            {
              ..request.limits,
              nodes: material_nodes.unwrap_or(request.limits.nodes),
            },
            Int64::min(
              evidence.max_bytes,
              request.max_output_bytes.unwrap_or(evidence.max_bytes),
            ),
          )
        })
        .map(lease => @host.ClientSavedResultMaterialLease::{
          read: (offset, maximum) => {
            evidence.with_material_read(store, cause, reading_chunk=true, () => {
              (lease.read)(offset, maximum)
            })
          },
          release: () => {
            evidence.with_material_read(
              store,
              cause,
              lease.release,
              returning=true,
            )
          },
        })
      },
    },
  )
}

///|
/// The admitted material already carries its grant and Result. Enter only its
/// actual Host Read so Store can borrow it synchronously. Release before the
/// next sink wait, without rerunning the Journal's authorization or selection.
fn[T, Cause] NativeSavedResultEvidence::with_material_read(
  self : Self,
  store : @publication_store.Store,
  cause : (NativeSavedResultCause) -> Cause,
  reading_chunk~ : Bool = false,
  returning~ : Bool = false,
  material : () -> Result[T, @publication_store.NativePublicationStoreIssue],
) -> Result[T, Cause] {
  let capture = self.capture
  let adoption = issue => cause(SavedResultNativeBinding(Adoption(issue)))
  let storage = issue => cause(SavedResultNativeStore(issue))
  guard !capture.closing &&
    capture.read_operation_issue is None &&
    capture.opening is JournalAcquired(host) &&
    capture.original_resources is Some(original) &&
    original.bound_journal_route(host.database) is Some(route) &&
    physical_equal(route.receiver.capture, capture) &&
    route.bridge is Some(bridge) &&
    store.matches_original_operation(bridge) &&
    capture.read_operation.try_enter() is Some(entered) else {
    return Err(adoption(OriginalResourceScopePending))
  }
  if returning && route.receiver.primary is Some(_) {
    // The failed Read can only return its outstanding Store flight and Reader.
    // The Store owns both cleanup acknowledgements on this exact route.
    return store
      .reconcile_original_return()
      .bind(_ => material())
      .map_err(storage)
  }
  capture.read_operation = entered
  let result = original.stage(@arena.HostRead, () => {
    route.receiver.reading_saved_result_chunk = reading_chunk
    defer {
      route.receiver.reading_saved_result_chunk = false
    }
    Ok(material())
  })
  capture.read_operation = @host.client_journal_read_operation_idle()
  result.map_err(adoption).bind(result => result.map_err(storage))
}
