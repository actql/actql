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
) -> Bool {
  @strategy.install_managed_strategy_recorder(run, (run, task, decision) => {
    let journal = self.host.journal
    let staged : Ref[@host.ClientJournalPhysicalWritePlan?] = Ref(None)
    let committed = self.in_original_read(
      (operations, current) => {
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
                guard record.physical_start_claimed &&
                  !record.cancellation_requested() &&
                  record.checkpoint is None &&
                  @publication.publication_contract_identity(record.definition) ==
                  @publication.publication_contract_identity(definition) else {
                  return Err(CustodyLost)
                }
                plan_view = record.observation_original
                  .bind(value => value.observation.plan())
                  .map(value => value.view)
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
            let parent = match observed {
              Ok(Some(value)) => value
              Err(Observation(issue)) => return Err(issue)
              _ => return Err(CustodyLost)
            }
            let bytes = @host.CLIENT_RUN_JOURNAL_BODY_BYTES
            guard operations.reads.before_metadata_construction is Some(fund) else {
              return Err(CustodyLost)
            }
            let view = match plan_view {
              None => None
              Some(wire) => {
                guard @scalar.admit_utf8_length(wire, bytes) is Ok(length) &&
                  @execution.execution_capacity_inventory_add(
                    0L,
                    ValueNodeSlots,
                    length.to_int64(),
                    1,
                  )
                  is Some(parsed) else {
                  return Err(CapacityExceeded)
                }
                match fund(parsed, parsed, 0L) {
                  Ok(_) => ()
                  Err(issue) => return Err(issue)
                }
                guard @publication.parse_interactive_run_control_shape(
                    "plan_view", wire, length, length, length,
                  )
                  is Ok(original) else {
                  return Err(CustodyLost)
                }
                Some(original)
              }
            }
            guard @host.client_managed_execution_attempt_wire(
                run, task, 1, decision, view, bytes, bytes, bytes,
              )
              is Ok(wire) &&
              @host.prepare_client_run_execution_decision_write(
                parent, wire, bytes, bytes, bytes,
              )
              is Ok(plan) else {
              return Err(Encoding)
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
