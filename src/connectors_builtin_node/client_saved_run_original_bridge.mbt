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
) -> Result[
  (String, String, String, (String, String, String, String?, String?)?)?,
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
  Ok(
    Some(
      (
        @publication.publication_contract_json(run.definition),
        @publication_host.client_request_program_cid(run.request),
        @publication_host.client_request_parameters_cid(run.request),
        detail,
      ),
    ),
  )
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
