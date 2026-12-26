///|
fn NativeLocalStoreOperation::registered_effect_original_access(
  self : Self,
  start : NativeClientWorkFirstStart,
  policy : NativeLocalRunPolicyBinding,
  definition : @publication.PublicationContract,
) -> NativeLocalValuesOriginalAccess? {
  guard self.receiver.originals(self.receiver.library, false) is Ok((host, _)) &&
    physical_equal(host, policy.host) &&
    physical_equal(host.journal, start.journal) &&
    policy.scope == @host.client_request_authority_scope_cid(start.request) &&
    start.definition_cid ==
    @publication.publication_contract_identity(definition) else {
    return None
  }
  Some({
    operation: self,
    host,
    principal: policy.principal,
    connection: policy.connection,
    request: start.request,
    configured_https: policy.https_write.map(write => write.authority),
    source_delegation: None,
    primary: None,
  })
}

///|
fn NativeLocalStoreOperation::install_registered_effect_execution_decision_recorder(
  self : Self,
  start : NativeClientWorkFirstStart,
  policy : NativeLocalRunPolicyBinding,
  store : @publication_store.Store,
  run : @strategy.CapturedDAG,
  definition : @publication.PublicationContract,
  sources : Array[NativeLocalEffectSiteSource],
  owner_current : () -> Bool,
) -> Bool {
  guard self.registered_effect_original_access(start, policy, definition)
    is Some(access) else {
    return false
  }
  access.install_execution_decision_recorder(
    run,
    definition,
    store,
    source=if sources.is_empty() {
      SourceFree
    } else {
      RegisteredEffectSources(sources)
    },
    first_start=Some((start, owner_current)),
  )
}

///|
/// Uses the same original Read-to-Write exchange as the physical start claim.
/// A failed reply can inspect the exact mutation on the original Store's
/// fenced read. The original owner still decides whether Compute may proceed.
fn NativeLocalValuesOriginalAccess::install_execution_decision_recorder(
  self : Self,
  run : @strategy.CapturedDAG,
  definition : @publication.PublicationContract,
  store : @publication_store.Store,
  source~ : NativeLocalWorkSourceOriginal = SourceFree,
  resumption~ : NativeResumedValuesStart? = None,
  first_start~ : (NativeClientWorkFirstStart, () -> Bool)? = None,
) -> Bool {
  let attempt = match resumption {
    None => 1
    Some(start) =>
      match start.owner {
        CheckpointOwner(claim) => {
          guard claim.lease.execution_attempt() is Some(attempt) else {
            return false
          }
          attempt
        }
        // The original placement and attempt were recorded before the call.
        // Completion has no new physical placement to record.
        SettledOwner(_) => return true
      }
  }
  let original_steps : Ref[Array[Array[@host.ClientAttemptOriginalStep]]?] = Ref(
    None,
  )
  let observed_run : Ref[(@host.ClientRetainedRunJournalRow, String?)?] = Ref(
    None,
  )
  @strategy.install_managed_strategy_recorder(run, (run, task, decision) => {
    let journal = self.host.journal
    let staged : Ref[@host.ClientJournalPhysicalWritePlan?] = Ref(None)
    let committed = self.in_original_read(
      (operations, account_current) => {
        let current = () => {
          account_current() is Ok(_) &&
          first_start.map(start => (start.1)()).unwrap_or(true)
        }
        let reads = Some(operations.reads)
        journal
        .transaction_with_reads(
          () => {
            if !current() {
              return Err(AuthorizationDenied)
            }
            let read = (table, key) => {
              client_journal_read(journal.database, table, key, reads~)
            }
            let mut plan_view = None
            let mut observation = None
            // Match inside SQLite under the same Write fence, without copying
            // the unchanged Run body into the caller's arena again.
            let unchanged = match (resumption, observed_run.val) {
              (None, Some((prior, _))) =>
                match
                  (operations.matches_row)(
                    "client_runs",
                    @host.client_retained_run_journal_row(prior),
                  ) {
                  Ok(matches) => matches
                  Err(issue) => return Err(Physical(issue))
                }
              _ => false
            }
            let parent = if unchanged && observed_run.val is Some((prior, _)) {
              prior
            } else {
              let observed = @host.read_client_retained_run_journal(
                self.request,
                read,
                row => {
                  let record = match
                    journal.admit_retained_record(
                      row.key,
                      { body: row.body, revision: row.revision, },
                      reads~,
                    ) {
                    Ok(value) => value
                    Err(issue) => return Err(issue)
                  }
                  // A resumed placement belongs to the existing claim, not
                  // to a new first-start or to any other checkpoint.
                  let current_start = match resumption {
                    None =>
                      record.checkpoint is None &&
                      first_start
                      .map(start => row.revision >= start.0.observed_revision)
                      .unwrap_or(true)
                    Some(start) =>
                      record.publication_binding == Some(start.binding) &&
                      start.owner.owns_recorded_model_response(
                        record,
                        (start.clock)(),
                      )
                  }
                  guard record.physical_start_claimed &&
                    !record.cancellation_requested() &&
                    current_start &&
                    @publication.publication_contract_identity(
                      record.definition,
                    ) ==
                    @publication.publication_contract_identity(definition) else {
                    return Err(CustodyLost)
                  }
                  if observed_run.val is Some((prior, original)) {
                    let previous = @host.client_retained_run_journal_row(prior)
                    // Recording a task decision does not advance Run control.
                    // The next task can use that same checked claim and row.
                    guard (
                        row.revision > previous.revision ||
                        (
                          row.revision == previous.revision &&
                          row.body == previous.body
                        )
                      ) &&
                      original == record.run_observation_originals else {
                      return Err(CustodyLost)
                    }
                  }
                  observation = record.run_observation_originals
                  if original_steps.val is None {
                    plan_view = record.observation_original
                      .bind(value => value.observation.plan())
                      .map(value => value.view)
                  }
                  Ok({
                    request: record.request,
                    definition: record.definition,
                    checkpoint: None,
                    cancellation_head: record.cancellation_head,
                    task_materials_cid: record.task_materials_cid,
                  })
                },
                NativeClientRunJournalIssue::CustodyLost,
              )
              match observed {
                Ok(Some(value)) => {
                  observed_run.val = Some((value, observation))
                  value
                }
                Err(Observation(issue)) => return Err(issue)
                _ => return Err(CustodyLost)
              }
            }
            let bytes = @host.CLIENT_RUN_JOURNAL_BODY_BYTES
            guard operations.reads.before_metadata_construction is Some(fund) else {
              return Err(CustodyLost)
            }
            if original_steps.val is None {
              let view = match plan_view {
                None => None
                Some(wire) =>
                  match native_cold_run_plan_input("plan_view", wire, fund) {
                    Ok((value, _)) => Some(value)
                    Err(issue) => return Err(issue)
                  }
              }
              guard @host.client_managed_execution_attempt_steps(
                  @strategy.captured_dag_graph(run),
                  view,
                  (tasks, steps) => {
                    guard @host.client_managed_execution_attempt_step_inventory(
                        tasks, steps,
                      )
                      is Some(peak) &&
                      native_static_plan_variable_raw(
                        0L,
                        0L,
                        0L,
                        Int64::max(tasks.to_int64(), 2L * steps.to_int64()),
                        0L,
                        0L,
                      )
                      is Some(raw) else {
                      return false
                    }
                    fund(peak, peak, raw) is Ok(_)
                  },
                )
                is Ok(by_task) else {
                return Err(CapacityExceeded)
              }
              original_steps.val = Some(by_task)
            }
            guard original_steps.val is Some(by_task) &&
              by_task.get(task) is Some(ids) else {
              return Err(CustodyLost)
            }
            let wire = match
              @host.client_managed_execution_attempt_wire(
                task,
                attempt,
                decision,
                ids[:],
                bytes,
                bytes,
                bytes,
                fund_output=Some((length, nodes, depth) => {
                  native_fund_execution_decision_output(
                    length, nodes, depth, fund,
                  )
                  is Ok(_)
                }),
              ) {
              Ok(value) => value
              Err(CapacityExceeded) => return Err(CapacityExceeded)
              Err(_) => return Err(Encoding)
            }
            let plan = match
              @host.prepare_client_run_execution_decision_write(
                parent,
                wire,
                bytes,
                bytes,
                bytes,
                fund_record=Some(length => {
                  native_fund_execution_decision_decode(length, fund) is Ok(_)
                }),
              ) {
              Ok(value) => value
              Err(CapacityExceeded) => return Err(CapacityExceeded)
              Err(_) => return Err(Encoding)
            }
            if !current() {
              return Err(AuthorizationDenied)
            }
            let change = plan.mutations[0]
            match
              (operations.insert)(
                change.target.namespace_name,
                change.target.key,
                change.body,
              ) {
              Ok(0L) => staged.val = Some(plan)
              Ok(_) => return Err(CustodyLost)
              Err(issue) => return Err(Physical(issue))
            }
            if current() {
              Ok(())
            } else {
              Err(AuthorizationDenied)
            }
          },
          reads~,
        )
        .map_err(issue => Journal(issue))
      },
      source~,
    )
    let confirmed = if committed is Ok(_) {
      true
    } else if journal.fenced && staged.val is Some(plan) {
      store.observe_saved_result_commit(journal.database, plan.mutations, rows => {
        plan.matches_successor((table, key, revision, body) => {
          table == plan.mutations[0].target.namespace_name &&
          rows[0] is Some(row) &&
          row.key == key &&
          row.revision == revision &&
          row.body == body
        })
      })
      is Ok(true)
    } else {
      false
    }
    // A positive exact read authenticates the append. A fenced original
    // cannot give this task current execution authority, even after lookup.
    if confirmed && !journal.fenced {
      Ok(())
    } else {
      Err(@strategy.managed_strategy_recording_refused())
    }
  })
  is Ok(_)
}

///|
fn native_fund_execution_decision_output(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  fund : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard native_metadata_string_writer_working(
      bytes,
      bytes.to_int64(),
      nodes,
      depth,
    )
    is Some((retained, execution, raw)) else {
    return Err(CapacityExceeded)
  }
  fund(retained, execution, raw)
}

///|
// The record extent bounds the decoded text, JSON slots, and byte copies.
// Native's allocator also needs the largest single actual storage block.
fn native_fund_execution_decision_decode(
  bytes : Int64,
  fund : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard @execution.execution_capacity_inventory_add(
      0L,
      ValueNodeSlots,
      bytes,
      1,
    )
    is Some(values) &&
    @execution.execution_capacity_inventory_add(
      values,
      CanonicalWireBytes,
      bytes,
      1,
    )
    is Some(peak) &&
    native_static_plan_variable_raw(bytes, bytes, bytes, bytes, bytes, 0L)
    is Some(raw) else {
    return Err(CapacityExceeded)
  }
  fund(peak, peak, raw)
}
