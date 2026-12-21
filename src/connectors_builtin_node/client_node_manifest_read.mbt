///|
#external
priv type NodeManifestExactRow

///|
extern "js" fn node_manifest_exact_row(
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> NodeManifestExactRow = "(namespace, key, revision, body) => ({key: {namespace, key}, revision, body})"

///|
extern "js" fn node_manifest_match(
  rows : @node_journal.ReadRows,
  exact : FixedArray[NodeManifestExactRow],
) -> Bool = "(rows, exact) => rows.matchExact(exact)"

///|
extern "js" fn node_manifest_observe(
  rows : @node_journal.ReadRows,
  kind : String,
  namespace_name : String,
  key : String,
  project : (String, Int64, Int64) -> @publication_host.ClientJournalPhysicalHeader,
) -> @publication_host.ClientJournalPhysicalHeader? =
  #|(rows, kind, namespace, key, project) => {
  #|  const header = rows.observe({kind, key: {namespace, key}});
  #|  if (header !== undefined) return project(header.key, header.revision, header.bodyBytes);
  #|}

///|
fn node_manifest_match_exact(
  rows : @node_journal.ReadRows,
  exact : FixedArray[@publication_host.ClientJournalPhysicalExactRow],
) -> Bool {
  node_manifest_match(
    rows,
    exact.map(row => {
      node_manifest_exact_row(
        row.namespace_name,
        row.row.key,
        row.row.revision,
        row.row.body,
      )
    }),
  )
}

///|
fn node_manifest_selection_current(
  rows : @node_journal.ReadRows,
  original : @publication_host.ClientCommittedResultRead,
) -> Bool {
  let deletion = original.deletion.target()
  node_manifest_observe(rows, "key", deletion.namespace_name, deletion.key, (
    key,
    revision,
    body_bytes,
  ) => { key, revision, body_bytes, })
  is None &&
  node_manifest_match_exact(rows, [original.head, original.record])
}

///|
fn node_manifest_issue(
  issue : @publication_host.ClientManifestReadIssue,
) -> @node_journal.HostError {
  match issue {
    ManifestReadUnfunded => node_publication_capacity_error()
    InvalidManifestReadGrant =>
      node_publication_coded_error("InvalidManifestReadGrant")
    InvalidManifestReadAttempt =>
      node_publication_coded_error("InvalidManifestReadAttempt")
    ManifestReadAttemptConflict =>
      node_publication_coded_error("ManifestReadAttemptConflict")
    InvalidManifestReadStore =>
      node_publication_coded_error("InvalidManifestReadStore")
    ManifestReadGrantUseLimit =>
      node_publication_coded_error("ManifestReadGrantUseLimit")
  }
}

///|
fn write_node_manifest_use(
  journal : @node_journal.Journal,
  clock_stamp : @publication_host.ClientJournalOriginalDataStamp,
  original : @publication_host.ClientCommittedResultRead,
  plan : @publication_host.ClientManifestReadUse,
) -> Result[Unit, @node_journal.HostError] {
  let mut staged = false
  let written = journal.write(
    (rows, write) => {
      if !write.follows(clock_stamp) {
        @node_journal.abort_write(
          node_description_issue(DescriptionUnavailable),
        )
      }
      let read = delivery_read_loan(rows)
      let result = plan.stage(
        target => {
          let (kind, key) = match target {
            ReadKey(key) => ("key", key)
            ReadAfter(key) => ("after", key)
          }
          node_manifest_observe(read, kind, key.namespace_name, key.key, (
            key,
            revision,
            body_bytes,
          ) => { key, revision, body_bytes, })
        },
        exact => node_manifest_match_exact(read, exact),
        mutation => {
          rows.insert(
            mutation.target.namespace_name,
            mutation.target.key,
            mutation.body,
          )
        },
      )
      if result is Err(issue) {
        @node_journal.abort_write(node_manifest_issue(issue))
      }
      staged = true
    },
    () => staged = false,
  )
  match written {
    Ok(_) => Ok(())
    Err(cause) =>
      if staged &&
        journal.recover(cause, rows => {
          node_manifest_selection_current(rows, original) &&
          plan.observed(exact => node_manifest_match_exact(rows, exact))
        })
        is Ok(true) {
        Ok(())
      } else {
        Err(cause)
      }
  }
}

///|
fn node_description_issue(
  issue : @client_local_run.LocalSavedResultDescriptionIssue,
) -> @node_journal.HostError {
  node_publication_coded_error(
    match issue {
      DescriptionUnavailable => "ResultDescriptionUnavailable"
      DescriptionInvalidClock => "InvalidResultAccessClock"
      DescriptionTooLarge => "ResultDescriptionTooLarge"
      DescriptionGrantDenied => "ResultAccessDenied"
    },
  )
}

///|
extern "js" fn node_description_policy(
  policy : ExplorerHostValue,
) -> @publication_host.ClientLocalNodeValuesInstalledPolicy = "policy => policy"

///|
/// One selected metadata read, the trusted clock write, then the existing
/// Manifest grant use. The same journal owns all three scopes.
#export_name("clientReadNodeValuesSdkResultDescription")
pub fn client_read_node_values_sdk_result_description(
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  journal : @node_journal.Journal,
  installed_namespace : String,
  installed_authority : String,
  current_authority : () -> String,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  result_name : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  format : String,
  read_policy : () -> ExplorerHostValue,
  observe_account : () -> AuthorizationAccount,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_construction : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  cancelled : () -> Bool,
  cancel_cause : () -> @node_journal.HostError,
  now : () -> String,
  maximum_bytes : Int64,
  contract_wire_bytes : Int32,
  contract_nodes : Int32,
  contract_depth : Int32,
  reply_wire_bytes : Int32,
  reply_nodes : Int32,
  reply_depth : Int32,
) -> Result[String, @node_journal.HostError] {
  let unavailable = () => {
    @node_journal.type_error("ClientNodeValuesDeliveryOriginalUnavailable")
  }
  guard namespace_id == installed_namespace &&
    current_authority() == installed_authority else {
    return Err(unavailable())
  }
  let offered = read_policy()
  guard !explorer_missing(offered) else { return Err(unavailable()) }
  let policy = node_description_policy(offered)
  let (_, _, named) = @publication_host.client_local_node_values_installed_control(
    policy,
  )
  let before = Ref(None)
  let original = match
    with_node_values_saved_result(
      store,
      journal,
      namespace_id,
      authority_scope_cid,
      definition_cid,
      result_name,
      policy,
      observe_account,
      fund_body,
      fund_submission,
      fund_run,
      fund_construction,
      fund_nested,
      cancelled,
      ReadResultWithSchema(now()),
      (_, original, _) => Ok(original),
      record_stamp=Some(stamp => before.val = Some(stamp)),
    ) {
    Ok(original) => original
    Err(OriginalMissing) =>
      return Err(node_description_issue(DescriptionGrantDenied))
    Err(cause) => return Err(node_committed_result_read_error(cause, named))
  }
  let selected = original.selected.selected()
  guard selected.retention_clock_contract_cid() is Ok(clock) else {
    return Err(node_description_issue(DescriptionInvalidClock))
  }
  guard before.val is Some(before_stamp) else {
    return Err(node_description_issue(DescriptionUnavailable))
  }
  let mut sampled = ""
  let clocks = store.publication_clocks()
  let clock_stamp = match
    journal.write(
      (rows, write) => {
        if cancelled() {
          @node_journal.abort_write(cancel_cause())
        }
        if !write.follows(before_stamp) {
          @node_journal.abort_write(
            node_description_issue(DescriptionUnavailable),
          )
        }
        match
          client_write_node_publication_clock(
            rows.record_reader(),
            rows.record_writer(),
            clock,
            now,
            fund_body,
            clocks,
          ) {
          Ok(at) => sampled = at
          Err(issue) =>
            @node_journal.abort_write(
              client_node_publication_write_error(issue),
            )
        }
      },
      () => (),
    ) {
    Ok(stamp) => {
      clocks.confirm(clock, sampled)
      stamp
    }
    Err(cause) => return Err(cause)
  }
  let at = now()
  if !@publication.trusted_clock_not_before(Some(sampled), at) {
    return Err(node_description_issue(DescriptionInvalidClock))
  }
  let (wire, grant) = match
    @client_local_run.prepare_local_saved_result_description(
      original,
      format,
      at,
      {
        wire_bytes: contract_wire_bytes,
        nodes: contract_nodes,
        depth: contract_depth,
      },
      { wire_bytes: reply_wire_bytes, nodes: reply_nodes, depth: reply_depth, },
      expires_at => {
        @client_local_run.sdk_manifest_read_terms(
          principal, purpose, attempt_id, expires_at, maximum_bytes,
        )
      },
      issue => issue,
    ) {
    Ok(value) => value
    Err(issue) => return Err(node_description_issue(issue))
  }
  if cancelled() {
    return Err(cancel_cause())
  }
  @publication_host.prepare_client_manifest_read_use(
    @publication.publication_contract_name(grant),
    @publication.publication_contract_identity(grant),
    @publication.publication_contract_json(grant),
    attempt_id,
    1L,
    fund_body,
  )
  .map_err(node_manifest_issue)
  .bind(plan => write_node_manifest_use(journal, clock_stamp, original, plan))
  .bind(_ => {
    let returned_at = now()
    if cancelled() {
      Err(cancel_cause())
    } else if !@publication.trusted_clock_not_before(Some(at), returned_at) {
      Err(node_description_issue(DescriptionInvalidClock))
    } else if !selected.metadata_retained_at(returned_at) {
      Err(node_description_issue(DescriptionUnavailable))
    } else if !@publication.manifest_read_grant_valid_at(grant, returned_at) {
      Err(node_description_issue(DescriptionGrantDenied))
    } else {
      Ok(wire)
    }
  })
}
