///|
pub enum ClientNodeSavedRunIssue {
  SavedRunNotCurrent
  SavedRunMissing
  SavedRunCustodyLost
  SavedRunPointReadFailed(@node_sqlite.SqlitePointIssue)
}

///|
type NodeSavedRunSelection = (
  @publication_host.ClientLocalSavedRunOriginal,
  @publication_host.ClientSavedSubmissionSnapshot,
  @publication.PublicationContract,
  Int64,
)

///|
/// The dispatch owner already holds a live original Run. Each managed task
/// uses that owner's Journal Write and the existing exact COMMIT recovery.
#export_name("clientInstallNodeExecutionDecisionRecorder")
pub fn client_install_node_execution_decision_recorder(
  run : @strategy.CapturedDAG,
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope : String,
  definition_cid : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_task_materials : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  let original : Ref[
    (
      @publication_host.ClientRetainedRunJournalRow,
      Array[Array[@publication_host.ClientAttemptOriginalStep]],
    )?,
  ] = Ref(None)
  @strategy.install_managed_strategy_recorder(run, (run, task, decision) => {
    let outcome = journal.commit_run_write(
      rows => {
        let read = client_bind_node_publication_read(
          rows.record_reader(),
          fund_body,
          None,
        )
        let (parent, by_task) = match original.val {
          Some((parent, by_task)) => {
            guard refresh_node_execution_decision_parent(read, parent, fund_run)
              is Some(current) else {
              @node_journal.abort_write(
                node_publication_coded_error("RunExecutionDecisionUnavailable"),
              )
              return None
            }
            (current, by_task)
          }
          None => {
            guard client_read_journal_saved_run_original(
                namespace_id,
                authority_scope,
                definition_cid,
                policy,
                read,
                fund_submission,
                fund_run,
                fund_task_materials,
                fund_nested,
                () => true,
                None,
              )
              is Ok((saved, _, _, _)) &&
              saved.execution_decision_parent() is Some(parent) else {
              @node_journal.abort_write(
                node_publication_coded_error("RunExecutionDecisionUnavailable"),
              )
              return None
            }
            let (_, _, observation) = saved.originals()
            let view = match observation.plan() {
              None => None
              Some(plan) => {
                let units = plan.view.length()
                guard fund_nested(
                    units,
                    Int32::min(max_nodes, units),
                    max_depth,
                  ) &&
                  @publication.parse_interactive_run_control_shape(
                    "plan_view",
                    plan.view,
                    max_bytes,
                    max_nodes,
                    max_depth,
                  )
                  is Ok(value) else {
                  @node_journal.abort_write(
                    node_publication_coded_error(
                      "RunExecutionDecisionUnavailable",
                    ),
                  )
                  return None
                }
                Some(value)
              }
            }
            guard @publication_host.client_managed_execution_attempt_steps(
                @strategy.captured_dag_graph(run),
                view,
                (tasks, steps) => {
                  @publication_host.client_managed_execution_attempt_step_inventory(
                    tasks, steps,
                  )
                  .map(fund_body)
                  .unwrap_or(false)
                },
              )
              is Ok(by_task) else {
              @node_journal.abort_write(
                node_publication_coded_error("RunExecutionDecisionUnavailable"),
              )
              return None
            }
            (parent, by_task)
          }
        }
        original.val = Some((parent, by_task))
        guard by_task.get(task) is Some(ids) else {
          @node_journal.abort_write(
            node_publication_coded_error("RunExecutionDecisionUnavailable"),
          )
          return None
        }
        guard @publication_host.client_managed_execution_attempt_wire(
            task,
            1,
            decision,
            ids[:],
            max_bytes,
            max_nodes,
            max_depth,
            fund_output=Some(fund_nested),
          )
          is Ok(wire) &&
          @publication_host.prepare_client_run_execution_decision_write(
            parent,
            wire,
            max_bytes,
            max_nodes,
            max_depth,
            fund_record=Some(fund_body),
          )
          is Ok(plan) else {
          @node_journal.abort_write(
            node_publication_coded_error("RunExecutionDecisionUnavailable"),
          )
          return None
        }
        Some(plan)
      },
      assert_current,
    )
    match outcome {
      Committed(_) => Ok(())
      _ => Err(@strategy.managed_strategy_recording_refused())
    }
  })
  is Ok(_)
}

///|
// The exact Write guard still compares the accepted Run revision and body.
// Only a changed revision needs a new body and a fresh control-state decode.
fn refresh_node_execution_decision_parent(
  read : ClientNodePublicationRead,
  original : @publication_host.ClientRetainedRunJournalRow,
  fund : ClientNodeJournalDecodeFunding,
) -> @publication_host.ClientRetainedRunJournalRow? {
  let before = @publication_host.client_retained_run_journal_row(original)
  guard read.loan.observe("client_runs", before.key) is Ok(Some(header)) else {
    return None
  }
  if header.revision == before.revision {
    if header.body_bytes == before.body.length().to_int64() {
      return Some(original)
    }
    return None
  }
  guard read.point(
      "client_runs",
      before.key,
      @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Ok(Some(row)) else {
    return None
  }
  match
    @publication_host.refresh_client_run_execution_decision_parent(
      original,
      row,
      stage => client_fund_node_run_journal_decode(stage, fund),
    ) {
    Ok(current) => Some(current)
    Err(_) => None
  }
}

///|
/// Borrow the selected original through one current and funded Journal Read.
/// Common owns the identity, companion rows and retained policy.
#export_name("clientReadJournalSavedRunOriginal")
pub fn client_read_journal_saved_run_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  selected_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  physical_read : ClientNodePublicationRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_task_materials : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  observe_run_rows : ((Int32) -> Unit)?,
) -> Result[NodeSavedRunSelection, ClientNodeSavedRunIssue] {
  guard current() else { return Err(SavedRunNotCurrent) }
  let installed = selected_policy.saved_policy()
  let run_observation = observe_run_rows.map(observe => (observe, Ref(0)))
  fn read(namespace_name, key) {
    guard @publication_host.client_saved_run_reference_point_extent(
        namespace_name,
        @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      )
      is Some(extent) else {
      return Err(SavedRunCustodyLost)
    }
    match physical_read.point(namespace_name, key, extent) {
      Ok(row) => {
        if run_observation is Some((_, returned)) &&
          namespace_name == "client_runs" &&
          row is Some(_) {
          returned.val += 1
        }
        Ok(row)
      }
      Err(ReadRefused(issue)) => Err(SavedRunPointReadFailed(issue))
      Err(
        PublisherChanged
        | WriteRefused
        | DeliveryRecordWriteRefused
        | EvidenceReservationRefused,
      ) => Err(SavedRunCustodyLost)
    }
  }
  let original = @publication_host.read_client_saved_run_reference_for_original(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    (reference, row, intent) => {
      @publication_host.inspect_client_local_saved_run_reference(
        reference,
        row,
        intent,
        installed,
        read,
        stage => client_fund_node_run_journal_decode(stage, fund_run),
        SavedRunCustodyLost,
        fund_nested=Some((bytes, nodes, depth) => {
          if fund_nested(bytes, nodes, depth) {
            Ok(())
          } else {
            Err(SavedRunCustodyLost)
          }
        }),
      )
    },
    SavedRunCustodyLost,
    before_construction=Some(stage => {
      client_fund_node_submitted_journal_decode(stage, fund_submission)
    }),
    fund_task_read=Some(peak => {
      if fund_task_materials(peak) {
        Ok(())
      } else {
        Err(SavedRunCustodyLost)
      }
    }),
    missing_locator=Some(SavedRunMissing),
  )
  if original is Err(SavedRunPointReadFailed(_) as issue) {
    return Err(issue)
  }
  guard current() else { return Err(SavedRunNotCurrent) }
  original.map(saved => {
    if run_observation is Some((observe, returned)) && returned.val > 0 {
      observe(returned.val)
    }
    let (snapshot, _, _) = saved.originals()
    let (row, run) = saved.run()
    (saved, snapshot, run.definition, row.revision)
  })
}

///|
#export_name("clientNodeSavedRunReadError")
pub fn client_node_saved_run_read_error(
  issue : ClientNodeSavedRunIssue,
) -> @node_journal.HostError {
  match issue {
    SavedRunPointReadFailed(cause) => node_publication_point_error(cause)
    SavedRunNotCurrent | SavedRunMissing | SavedRunCustodyLost =>
      node_saved_run_host_error(issue)
  }
}

///|
#export_name("clientNodeSavedRunStatusReadError")
pub fn client_node_saved_run_status_read_error(
  issue : ClientNodeSavedRunIssue,
) -> @node_journal.HostError {
  match issue {
    SavedRunNotCurrent | SavedRunMissing =>
      node_publication_coded_error("RunStateAccessDenied")
    SavedRunCustodyLost | SavedRunPointReadFailed(_) =>
      client_node_saved_run_read_error(issue)
  }
}

///|
extern "js" fn node_saved_run_host_error(
  issue : ClientNodeSavedRunIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
extern "js" fn node_saved_attach_lookup_unknown(
  cause : @node_journal.HostError,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('ClientRequestLookupUnknown', {cause}), {code: 'ClientRequestLookupUnknown'})"

///|
#export_name("clientNodeSavedRunLookupUnknown")
pub fn client_node_saved_run_lookup_unknown(
  cause : @node_journal.HostError,
) -> @node_journal.HostError {
  node_saved_attach_lookup_unknown(cause)
}

///|
#export_name("clientProjectNodeSavedRunAttachment")
pub fn client_project_node_saved_run_attachment(
  observed : Result[NodeSavedRunSelection, ClientNodeSavedRunIssue],
) -> Result[
  (@publication.PublicationContract, Double, Bool)?,
  @node_journal.HostError,
] {
  match observed {
    Err(SavedRunNotCurrent | SavedRunMissing) => Ok(None)
    Err(SavedRunCustodyLost) =>
      Err(node_publication_coded_error("ClientRequestJournalCorrupt"))
    Err(SavedRunPointReadFailed(_) as issue) =>
      Err(
        node_saved_attach_lookup_unknown(
          client_node_saved_run_read_error(issue),
        ),
      )
    Ok((saved, _, definition, revision)) if revision <= 9007199254740991L =>
      Ok(Some((definition, revision.to_double(), saved.can_attach())))
    Ok(_) => Err(node_publication_coded_error("ClientRequestJournalCorrupt"))
  }
}

///|
/// Status can observe an authenticated Effect Run before it has a Checkpoint.
/// Attachment and publication still require their own saved originals.
#export_name("clientJournalSavedRunSupported")
pub fn client_journal_saved_run_supported(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> Bool {
  saved.check_projection() is Ok(_) ||
  saved.support() is Some(@publication_host.SavedEffectOwnerRequired)
}

///|
/// Project metadata from the same authenticated Saved original.
#export_name("clientJournalSavedRunMetadata")
pub fn client_journal_saved_run_metadata(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  effect_read : ClientNodePublicationRead?,
) -> Result[
  (String, String, String, String, (String, String)?, Bool)?,
  @node_journal.HostError,
] {
  let (_, run) = saved.run()
  let (_, _, observation) = saved.originals()
  let plan = match effect_read {
    Some(read) if run.effect_material_originals is Some(_) =>
      match read_node_effect_run_explanation(run, read) {
        Ok(Some(value)) => Some((value.compiled_plan, value.plan))
        Ok(None) => return Ok(None)
        Err(issue) => return Err(issue)
      }
    _ => {
      guard saved.check_projection() is Ok(_) else { return Ok(None) }
      observation
      .plan()
      .map(plan => {
        (@publication.publication_contract_json(plan.plan), plan.view)
      })
    }
  }
  Ok(
    Some(
      (
        @publication.publication_contract_json(run.definition),
        @publication_host.client_request_program_cid(run.request),
        @publication.run_evidence_value_json(observation.prepared()),
        @publication.run_evidence_value_json(observation.authorization()),
        plan,
        run.debug_park is Some(_),
      ),
    ),
  )
}

///|
fn read_node_effect_run_explanation(
  run : @publication_host.ClientRunJournalEncoding,
  read : ClientNodePublicationRead,
) -> Result[
  @publication_host.ClientEffectRunExplanationWires?,
  @node_journal.HostError,
] {
  let key = @publication_host.client_effect_run_explanation_point(run.request)
  match
    read.point(
      key.namespace_name,
      key.key,
      @publication_host.CLIENT_EFFECT_RUN_EXPLANATION_RECORD_BYTES.to_int64(),
    ) {
    Ok(None) => Ok(None)
    Ok(Some(row)) =>
      @publication_host.read_client_effect_run_explanation_record(
        row,
        run.request,
        run.definition,
      )
      .map(value => Some(value))
      .map_err(_ => {
        node_publication_coded_error("RunExplanationEncodingRejected")
      })
    Err(ReadRefused(issue)) => Err(node_publication_point_error(issue))
    Err(_) =>
      Err(node_publication_coded_error("RunExplanationEncodingRejected"))
  }
}

///|
/// Select the same saved Run for both readers. Source-free Values retain
/// Facts only. The Context view does not project Facts as Context.
#export_name("clientProjectJournalSavedRunExplanation")
pub fn client_project_journal_saved_run_explanation(
  observed : Result[NodeSavedRunSelection, ClientNodeSavedRunIssue],
  read : ClientNodePublicationRead,
  include_context : Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    String,
    String,
    String,
    (String, String, String, String?, String?)?,
    (@client_local_host.ClientRequestExplanationDecisions, String)?,
  )?,
  @node_journal.HostError,
] {
  let saved = match observed {
    Ok((saved, _, _, _)) => saved
    Err(SavedRunMissing | SavedRunNotCurrent) => return Ok(None)
    Err(issue) => return Err(client_node_saved_run_read_error(issue))
  }
  let (_, run) = saved.run()
  let (_, _, observation) = saved.originals()
  let detail = if run.effect_material_originals is Some(_) {
    match read_node_effect_run_explanation(run, read) {
      Ok(value) =>
        value.map(value => {
          (
            value.compiled_plan,
            value.plan,
            value.facts,
            if include_context {
              Some(value.context)
            } else {
              None
            },
            if include_context {
              Some(value.invocation_template)
            } else {
              None
            },
          )
        })
      Err(issue) => return Err(issue)
    }
  } else if include_context {
    None
  } else {
    let point = @publication_host.client_local_run_explanation_facts_point(
      @publication_host.client_request_scope_cid(run.request),
    )
    match
      read.point(
        point.namespace_name,
        point.key,
        @publication_host.client_local_run_explanation_facts_limit.to_int64(),
      ) {
      Ok(None) => None
      Ok(Some(row)) => {
        guard row.revision == 0L && observation.plan() is Some(plan) else {
          return Err(
            node_publication_coded_error("RunExplanationEncodingRejected"),
          )
        }
        let facts = @utf8.decode(row.body) catch {
          _ =>
            return Err(
              node_publication_coded_error("RunExplanationEncodingRejected"),
            )
        }
        Some(
          (
            @publication.publication_contract_json(plan.plan),
            plan.view,
            facts,
            None,
            None,
          ),
        )
      }
      Err(ReadRefused(issue)) => return Err(node_publication_point_error(issue))
      Err(_) =>
        return Err(
          node_publication_coded_error("RunExplanationEncodingRejected"),
        )
    }
  }
  let attempts = if include_context {
    None
  } else {
    match
      read_node_saved_run_execution_attempts(
        run, read, max_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  Ok(
    Some(
      (
        @publication.publication_contract_json(run.definition),
        @publication_host.client_request_program_cid(run.request),
        @publication_host.client_request_parameters_cid(run.request),
        detail,
        attempts,
      ),
    ),
  )
}

///|
fn read_node_saved_run_execution_attempts(
  run : @publication_host.ClientRunJournalEncoding,
  read : ClientNodePublicationRead,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@client_local_host.ClientRequestExplanationDecisions, String)?,
  @node_journal.HostError,
] {
  let invalid = () => {
    node_publication_coded_error("RunExplanationEncodingRejected")
  }
  let prefix = @publication_host.client_request_scope_cid(run.request)
  let attempts = match
    @publication_host.read_client_run_execution_attempts(
      run.request,
      run.definition,
      max_bytes,
      max_nodes,
      max_depth,
      (table, after) => {
        let keys = read.loan.keys_between(
          table,
          after,
          prefix + ";",
          1,
          // The exact key consists of the scope and two signed-32 coordinates.
          prefix.length() + 2 * (1 + 10),
        )
        guard keys.get(0) is Some(key) else { return Ok(None) }
        match read.loan.observe(table, key) {
          Ok(Some(header)) =>
            Ok(
              Some({
                key,
                revision: header.revision,
                body_bytes: header.body_bytes,
              }),
            )
          Ok(None) => Err(invalid())
          Err(issue) => Err(node_publication_point_error(issue))
        }
      },
      (point, bytes) => {
        guard @execution.execution_capacity_inventory_add(
            0L,
            ValueNodeSlots,
            bytes,
            1,
          )
          is Some(parsed) &&
          (read.fund)(parsed) else {
          return Err(invalid())
        }
        read
        .point(point.namespace_name, point.key, bytes)
        .map_err(issue => {
          match issue {
            ReadRefused(value) => node_publication_point_error(value)
            _ => invalid()
          }
        })
      },
    ) {
    Ok(value) => value
    Err(Observation(issue)) => return Err(issue)
    Err(InvalidDecision(CapacityExceeded)) =>
      return Err(node_publication_coded_error("RunExplanationReadLimit"))
    Err(InvalidDecision(_)) => return Err(invalid())
  }
  @publication_host.client_run_execution_attempts_wire(
    attempts,
    max_bytes,
    max_nodes,
    max_depth,
    fund_output=Some((bytes, _, _) => (read.fund)(bytes.to_int64())),
  )
  .map(wire => {
    wire.map(value => {
      (@client_local_host.client_request_explanation_decisions(attempts), value)
    })
  })
  .map_err(_ => invalid())
}

///|
fn client_fund_node_run_journal_decode(
  stage : @publication_host.ClientRunJournalConstruction,
  fund : ClientNodeJournalDecodeFunding,
  require_retained_identity~ : Bool = false,
) -> Result[Unit, @publication_host.ClientJournalDecodingIssue] {
  let prefix = if require_retained_identity { "retained-identity-" } else { "" }
  let funded = match stage {
    @publication_host.RunJournalParse(bytes) =>
      fund(prefix + "parse", bytes, 0.0, 0.0, 0, 0)
    @publication_host.RunJournalCanonical(bytes, retained, nodes, depth) =>
      client_fund_node_journal_decode(
        prefix + "canonical",
        bytes,
        retained,
        nodes,
        depth,
        fund,
      )
    @publication_host.RunJournalDefinition(
      bytes,
      definition,
      longest,
      nodes,
      depth,
    ) =>
      // This phase uses the existing low/high words for the two Definition
      // widths. The receiving shared owner prices the resulting geometry.
      fund(
        "definition",
        bytes,
        definition.to_double(),
        longest.to_double(),
        nodes,
        depth,
      )
    @publication_host.RunJournalRetained(bytes, retained, nodes, depth) =>
      client_fund_node_journal_decode(
        prefix + "retained",
        bytes,
        retained,
        nodes,
        depth,
        fund,
      )
  }
  if funded {
    Ok(())
  } else {
    Err(@publication_host.CustodyLost)
  }
}
