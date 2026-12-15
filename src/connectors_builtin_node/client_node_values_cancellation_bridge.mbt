///|
/// Mutation DATA for the original cancellation transaction. Only the owning
/// Write and its exact readback can acknowledge a new cancellation.
struct ClientNodeValuesCancellationWrite {
  action : @publication_host.ClientRunCancellationAction
  before : @publication_host.ClientJournalPhysicalRow
  issued_before : @publication_host.ClientJournalPhysicalRow
  writes : Array[@publication_host.ClientJournalPhysicalMutation]
  retire : @publication_host.ClientJournalPhysicalExactRow?
}

///|
/// Cancellation admits the principal installed on the Host for this Scope.
/// The same loan checks connection liveness during observation and the write.
#export_name("clientNodeValuesCancellationAuthority")
pub fn client_node_values_cancellation_authority(
  connection : () -> Bool,
  current : () -> Unit,
) -> () -> Bool {
  let admitted = connection()
  () => {
    if admitted {
      current()
    }
    admitted
  }
}

///|
fn node_values_cancellation_record_bound(table : String) -> Int64? {
  match table {
    "client_cancellations" =>
      Some(@publication_host.CLIENT_CANCELLATION_JOURNAL_BODY_BYTES.to_int64())
    "client_cancel_originals" => Some(64L)
    "client_runs" =>
      Some(@publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64())
    _ =>
      @publication_host.client_request_cancellation_inventory_row_bound(table)
  }
}

///|
fn node_values_cancellation_read(
  physical : ClientNodeSubmissionPhysicalRead,
  max_records : Int32,
  scan : Bool,
) -> (String, String) -> Result[
  @publication_host.ClientJournalPhysicalRow?,
  Int32,
] {
  (table, key) => {
    let bound = match table {
      "client_cancel_custody" | "client_run_custody" =>
        Some(max_records.to_string().length().to_int64())
      _ => node_values_cancellation_record_bound(table)
    }
    guard bound is Some(extent) else { return Err(2) }
    if !scan {
      return client_node_submission_read_point(physical, table, key, extent)
    }
    let limit = @publication_host.client_journal_physical_split_word64(
      extent.reinterpret_as_uint64(),
    )
    physical(
      table,
      key,
      limit.low.to_double(),
      limit.high.to_double(),
      (actual, low, high, body) => {
        guard !actual.is_empty() &&
          actual > key &&
          client_node_submission_nonnegative_word64(low, high) is Some(revision) &&
          body.length().to_int64() <= extent else {
          return Err(2)
        }
        Ok(Some({ key: actual, revision, body, }))
      },
      Ok(None),
      Err(2),
    )
  }
}

///|
fn node_values_cancellation_run(
  row : @publication_host.ClientJournalPhysicalRow,
  fund : ClientNodeJournalDecodeFunding,
) -> Result[@publication_host.ClientRunJournalEncoding, Int32] {
  guard @publication_host.decode_native_client_run_journal_row_with_checkpoint_companion(
      row.body,
      None,
      before_construction=Some(stage => {
        client_fund_node_run_journal_decode(stage, fund)
      }),
    )
    is Ok((run, _, _, _, None)) &&
    @publication_host.client_request_scope_cid(run.request) == row.key else {
    return Err(2)
  }
  Ok(run)
}

///|
fn node_values_cancellation_inventory(
  max_records : Int32,
  original : (
    @publication_host.ClientJournalPhysicalRow,
    @publication_host.ClientRunJournalEncoding,
  ),
  point : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    Int32,
  ],
  scan : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    Int32,
  ],
  fund : ClientNodeJournalDecodeFunding,
) -> Result[(Int32, Int64), Int32] {
  // An exclusive cursor at the empty key must never hide a corrupt sibling.
  for
    table in [
      "client_cancel_custody",
      "client_cancellations",
      "client_cancel_originals",
      "client_run_custody",
      "client_runs",
      @publication_host.CLIENT_REQUEST_CANCELLATION_NAMESPACE,
    ] {
    match point(table, "") {
      Ok(None) => ()
      Ok(Some(_)) => return Err(2)
      Err(issue) => return Err(issue)
    }
  }
  @publication_host.inspect_client_cancellation_journal_inventory(
    max_records,
    scan,
    point,
    row => {
      let admitted = if row.key == original.0.key &&
        row.revision == original.0.revision &&
        row.body == original.0.body {
        Ok(original.1)
      } else {
        node_values_cancellation_run(row, fund)
      }
      admitted.map(run => {
        request: run.request,
        definition: run.definition,
        cancellation_head: run.cancellation_head,
      })
    },
    2,
  )
}

///|
fn node_values_cancellation_facts(
  row : @publication_host.ClientJournalPhysicalRow,
  run : @publication_host.ClientRunJournalEncoding,
) -> @publication_host.ClientCancellationRunOperationFacts {
  {
    request: run.request,
    definition: run.definition,
    revision: row.revision,
    publication_binding: run.publication_binding,
    cancellation_requested: run.cancellation_requested(),
  }
}

///|
fn node_values_cancellation_original(
  point : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    Int32,
  ],
  key : String,
) -> Result[@publication_host.ClientCancellationJournalEncoding?, Int32] {
  match point("client_cancellations", key) {
    Ok(None) => Ok(None)
    Ok(Some(row)) =>
      @publication_host.decode_client_cancellation_journal_row(row)
      .map(original => Some(original))
      .map_err(_ => 2)
    Err(issue) => Err(issue)
  }
}

///|
#export_name("clientPrepareNodeValuesCancellation")
pub fn client_prepare_node_values_cancellation(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
  attempt_id : String,
  max_records : Int32,
  terminal : Bool,
  at : String,
  model_stop_confirmed : Bool,
  physical_point : ClientNodeSubmissionPhysicalRead,
  physical_scan : ClientNodeSubmissionPhysicalRead,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[
  (
    String,
    ClientNodeValuesCancellationWrite?,
    Bool,
    Bool,
    ClientNodeCheckpointResumeTarget?,
  ),
  Int32,
] {
  guard current() &&
    (saved.supports_cancellation() || saved.claimed_effect_without_checkpoint()) else {
    return Err(1)
  }
  let (row, run) = saved.run()
  let point = node_values_cancellation_read(physical_point, max_records, false)
  let scan = node_values_cancellation_read(physical_scan, max_records, true)
  let (snapshot, _, _) = saved.originals()
  // A projected pre-start cancellation is the original request, even after
  // status has recorded the cancelled outcome. Published terminal Runs and
  // checkpoint terminals retain their own terminal evidence.
  let cancelled_before_start = run.cancellation_requested() &&
    snapshot.physically_unstarted
  let issued_before : Ref[@publication_host.ClientJournalPhysicalRow?] = Ref(
    None,
  )
  let was_terminal = saved.checkpoint_is_terminal() ||
    (
      !cancelled_before_start &&
      saved.check_projection() is Ok(_) &&
      client_restore_journal_saved_run_state(saved) is Ok(Some(_))
    )
  let plan = @publication_host.prepare_client_cancellation_journal_append(
    run.request,
    namespace_id,
    cancel_id,
    expected_revision,
    max_records,
    run.publication_binding,
    () => {
      node_values_cancellation_inventory(
        max_records,
        (row, run),
        (table, key) => {
          let original = point(table, key)
          if table == "client_cancel_custody" &&
            key == "issued" &&
            original is Ok(Some(marker)) {
            issued_before.val = Some(marker)
          }
          original
        },
        scan,
        fund_run,
      )
    },
    () => Ok(Some(saved)),
    _ => node_values_cancellation_facts(row, run),
    key => node_values_cancellation_original(point, key),
    _ => Ok(terminal || was_terminal),
    current,
  )
  match plan {
    Ok(@publication_host.RetainedCancellation(original)) =>
      match
        @publication_host.client_cancellation_attempt_wire(original, attempt_id) {
        Some(wire) => Ok((wire, None, false, false, None))
        None => Err(2)
      }
    Ok(@publication_host.AppendCancellation(append)) => {
      let original = @publication_host.client_cancellation_append_record(append)
      guard @publication_host.client_cancel_paused_checkpoint(
          saved,
          original.action,
          () => {
            @publication_host.client_cancellation_intent_cid(original.identity)
          },
          at,
          () => model_stop_confirmed,
        )
        is Ok(paused) else {
        return Err(2)
      }
      guard @publication_host.client_cancellation_attempt_wire(
          original, attempt_id,
        )
        is Some(wire) &&
        @publication_host.client_cancellation_append_saved_physical_mutations(
          append,
          (bytes, nodes, depth) => {
            if fund_encode(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
          checkpoint=paused.map(pair => pair.0),
        )
        is Ok(writes) &&
        issued_before.val is Some(issued_before) &&
        current() else {
        return Err(2)
      }
      let accepted = original.action == @publication_host.AcceptCancellation
      let pending_effect = node_cancellation_pending_effect(
        namespace_id,
        @publication_host.client_request_authority_scope_cid(run.request),
        @publication_host.client_cancellation_pending_effect_target(
          saved,
          original.action,
        ),
      )
      Ok(
        (
          wire,
          Some({
            action: original.action,
            before: row,
            issued_before,
            writes,
            retire: paused.bind(pair => pair.1),
          }),
          accepted,
          paused.map_or(false, value => value.2),
          pending_effect,
        ),
      )
    }
    Err(issue) => {
      guard @publication_host.prepare_client_cancellation_identity(
          namespace_id,
          @publication_host.client_request_authority_scope_cid(run.request),
          cancel_id,
          run.definition,
          expected_revision,
        )
        is Ok(identity) &&
        @publication_host.client_cancellation_rejection_wire(
          identity, attempt_id, issue,
        )
        is Some(wire) else {
        return Err(2)
      }
      Ok((wire, None, false, false, None))
    }
  }
}

///|
#export_name("clientVisitNodeValuesCancellationStorage")
pub fn client_visit_node_values_cancellation_storage(
  value : ClientNodeValuesCancellationWrite,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
  retire : (String, String, Double, Double, Bytes) -> Bool,
) -> Bool {
  client_visit_node_submission_exact_rows(
    [{ namespace_name: "client_runs", row: value.before, }],
    guard_row,
  ) &&
  value.writes.all(write => {
    client_visit_node_submission_mutation(
      write.target.namespace_name,
      write.target.key,
      write.expected_revision,
      write.body,
      mutation,
    )
  }) &&
  (match value.retire {
    Some(original) =>
      client_visit_node_submission_exact_rows([original], retire)
    None => true
  })
}

///|
/// Identify the outcome from the exact staged records on the original Journal
/// after a missing COMMIT response. A confirmed rollback reopens the loan
/// without acknowledging a cancellation or sending a stop.
#export_name("clientRecoverNodeValuesCancellation")
pub fn client_recover_node_values_cancellation(
  value : ClientNodeValuesCancellationWrite,
  exact : (String, String, Double, Double, Bytes) -> Bool,
  absent : (String, String) -> Bool,
  current : () -> Bool,
  committed : () -> Unit,
) -> Bool {
  guard current() else { return false }
  if client_node_values_cancellation_successor_matches(value, exact, absent) {
    guard current() else { return false }
    committed()
    return true
  }
  let previous : Array[@publication_host.ClientJournalPhysicalExactRow] = [
    { namespace_name: "client_runs", row: value.before, },
    { namespace_name: "client_cancel_custody", row: value.issued_before, },
  ]
  if value.retire is Some(original) {
    previous.push(original)
  }
  client_visit_node_submission_exact_rows(previous, exact) &&
  value.writes.all(write => {
    match write.expected_revision {
      None => absent(write.target.namespace_name, write.target.key)
      Some(revision) =>
        previous.any(original => {
          original.namespace_name == write.target.namespace_name &&
          original.row.key == write.target.key &&
          original.row.revision == revision
        })
    }
  }) &&
  current()
}

///|
fn client_node_values_cancellation_successor_matches(
  value : ClientNodeValuesCancellationWrite,
  exact : (String, String, Double, Double, Bytes) -> Bool,
  absent : (String, String) -> Bool,
) -> Bool {
  if value.action != @publication_host.AcceptCancellation &&
    !client_visit_node_submission_exact_rows(
      [{ namespace_name: "client_runs", row: value.before, }],
      exact,
    ) {
    return false
  }
  value.writes.all(write => {
    let revision = match write.expected_revision {
      None => 0L
      Some(before) => {
        if before < 0L || before == 9223372036854775807L {
          return false
        }
        before + 1L
      }
    }
    let words = @publication_host.client_journal_physical_split_word64(
      revision.reinterpret_as_uint64(),
    )
    exact(
      write.target.namespace_name,
      write.target.key,
      words.low.to_double(),
      words.high.to_double(),
      write.body,
    )
  }) &&
  (match value.retire {
    Some(original) => absent(original.namespace_name, original.row.key)
    None => true
  })
}

///|
#export_name("clientObserveNodeValuesCancellation")
pub fn client_observe_node_values_cancellation(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
  max_records : Int32,
  physical_point : ClientNodeSubmissionPhysicalRead,
  physical_scan : ClientNodeSubmissionPhysicalRead,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[String, @node_journal.HostError] {
  // A direct publication can already have issued a cancellation receipt.
  // This lookup authenticates the original receipt and cannot append one.
  guard current() &&
    (saved.supports_cancellation() || saved.claimed_effect_without_checkpoint()) else {
    return Err(node_publication_coded_error("ClientCancellationUnavailable"))
  }
  let (row, run) = saved.run()
  let point = node_values_cancellation_read(physical_point, max_records, false)
  let scan = node_values_cancellation_read(physical_scan, max_records, true)
  match
    @publication_host.lookup_client_cancellation_journal_original(
      run.request,
      namespace_id,
      cancel_id,
      expected_revision,
      () => {
        node_values_cancellation_inventory(
          max_records,
          (row, run),
          point,
          scan,
          fund_run,
        )
      },
      () => Ok(Some(row)),
      _ => node_values_cancellation_facts(row, run),
      key => node_values_cancellation_original(point, key),
      current,
    ) {
    Ok(@publication_host.OriginalCancellation(actual)) => {
      guard @publication_host.client_cancellation_lookup_wire(actual)
        is Some(wire) &&
        current() else {
        return Err(
          node_publication_coded_error("ClientCancellationUnavailable"),
        )
      }
      Ok(wire)
    }
    Ok(@publication_host.UnresolvedCancellationHistory) =>
      Ok(
        @publication_host.client_cancellation_unknown_lookup_wire(
          namespace_id,
          @publication_host.client_request_authority_scope_cid(run.request),
          @publication.publication_contract_identity(run.definition),
          cancel_id,
          expected_revision,
        ),
      )
    Err(@publication_host.Operation(@publication_host.ChangedIntent)) =>
      Err(node_publication_coded_error("ClientCancellationIntentConflict"))
    _ => Err(node_publication_coded_error("ClientCancellationUnavailable"))
  }
}

///|
fn node_request_cancellation_target(
  namespace_id : String,
  scope : String,
  request_id : String,
  read : (String, String, Int64) -> ClientNodeSubmissionPhysicalRowReply,
  authenticate : (String, Bytes) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[@publication_host.ClientRequestCancellationTarget?, String] {
  @publication_host.read_client_request_cancellation_target(
    namespace_id,
    scope,
    request_id,
    read,
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    bytes => fund_encode(bytes, 1, 0),
    reference => {
      client_authenticate_node_submission_epoch(
        @publication_host.client_submission_reference_record_epoch(reference),
        scope,
        authenticate,
      )
      is Ok(_)
    },
    current,
  ).map_err(issue => {
    match issue {
      @publication_host.ClientRequestCancellationTargetIssue::Unauthorized =>
        "ClientRequestCancellationDenied"
      _ => "ClientRequestCancellationUnavailable"
    }
  })
}

///|
fn node_cancellation_pending_effect(
  namespace_id : String,
  authority_scope_cid : String,
  pending : (String, String, String, String)?,
) -> ClientNodeCheckpointResumeTarget? {
  pending.map(target => {
    let (checkpoint_id, checkpoint_cid, run_definition_cid, store_binding) = target
    {
      scope: { namespace_id, authority_scope_cid, store_binding, },
      checkpoint_id,
      checkpoint_cid,
      run_definition_cid,
    }
  })
}

///|
#export_name("clientPrepareNodeRequestCancellation")
pub fn client_prepare_node_request_cancellation(
  namespace_id : String,
  scope : String,
  request_id : String,
  physical_read : ClientNodeSubmissionPhysicalRead,
  authenticate : (String, Bytes) -> Bool,
  terminal : (@publication_host.ClientRequestCancellationRun) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  retained : ClientNodeValuesRetainedRead,
  at : String,
  model_stop_confirmed : (String) -> Bool,
) -> Result[
  (
    @publication_host.ClientRequestCancellationJournalWrite,
    String,
    (String, Double)?,
    Bool,
    ClientNodeCheckpointResumeTarget?,
  ),
  String,
] {
  let read = (table, key, extent) => {
    client_node_submission_read_point(physical_read, table, key, extent)
  }
  let target = match
    node_request_cancellation_target(
      namespace_id, scope, request_id, read, authenticate, fund_submission, fund_encode,
      current,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err("ClientRequestNotFound")
    Err(issue) => return Err(issue)
  }
  @publication_host.prepare_client_request_cancellation_journal_write(
    target,
    read,
    run => Ok(terminal(run)),
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    (bytes, nodes, depth) => {
      if fund_encode(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
    current,
    retained.policy,
    (bytes, nodes, depth) => {
      if (retained.fund_nested)(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(2)
      }
    },
    bytes => if (retained.fund_tasks)(bytes) { Ok(()) } else { Err(2) },
    at,
    model_stop_confirmed,
  )
  .map_err(issue => {
    match issue {
      @publication_host.ClientRequestCancellationTransferIssue::Unauthorized =>
        "ClientRequestCancellationDenied"
      _ => "ClientRequestCancellationUnavailable"
    }
  })
  .map(plan => {
    let (action, run) = @publication_host.client_request_cancellation_journal_write_outcome(
      plan,
    )
    let kind = match action {
      @publication_host.AcceptCancellation => "accepted"
      @publication_host.AlreadyRequested => "already_requested"
      @publication_host.AlreadyTerminal => "already_terminal"
    }
    let (_, closed_waiting_checkpoint, pending) = @publication_host.client_request_cancellation_journal_write_completion(
      plan,
    )
    (
      plan,
      kind,
      run.map(value => (value.0, value.1.to_double())),
      closed_waiting_checkpoint,
      node_cancellation_pending_effect(namespace_id, scope, pending),
    )
  })
}

///|
#export_name("clientVisitNodeRequestCancellationStorage")
pub fn client_visit_node_request_cancellation_storage(
  plan : @publication_host.ClientRequestCancellationJournalWrite,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
  retire : (String, String, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (guards, writes) = @publication_host.client_request_cancellation_journal_write_rows(
    plan,
  )
  if !client_visit_node_submission_exact_rows(guards, guard_row) {
    return false
  }
  for write in writes {
    if !client_visit_node_submission_mutation(
        write.target.namespace_name,
        write.target.key,
        write.expected_revision,
        write.body,
        mutation,
      ) {
      return false
    }
  }
  let (pending_index, _, _) = @publication_host.client_request_cancellation_journal_write_completion(
    plan,
  )
  match pending_index {
    Some(original) =>
      client_visit_node_submission_exact_rows([original], retire)
    None => true
  }
}

///|
#export_name("clientConfirmNodeRequestCancellation")
pub fn client_confirm_node_request_cancellation(
  plan : @publication_host.ClientRequestCancellationJournalWrite,
  namespace_id : String,
  scope : String,
  request_id : String,
  physical_read : ClientNodeSubmissionPhysicalRead,
  authenticate : (String, Bytes) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Bool {
  let read = (table, key, extent) => {
    client_node_submission_read_point(physical_read, table, key, extent)
  }
  guard node_request_cancellation_target(
      namespace_id, scope, request_id, read, authenticate, fund_submission, fund_encode,
      current,
    )
    is Ok(Some(target)) else {
    return false
  }
  @publication_host.confirm_client_request_cancellation_journal_write(
    plan, target, read, 2,
  )
  is Ok(_) &&
  current()
}
