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
  rows : @node_journal.WriteRows,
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
extern "js" fn node_manifest_write_rows(
  rows : @node_journal.WriteRows,
) -> @node_journal.ReadRows = "(rows) => rows"

///|
type NodeManifestRead = ((@node_journal.ReadRows) -> Bool) -> Bool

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
fn observe_node_manifest_use(
  plan : @publication_host.ClientManifestReadUse,
  read : NodeManifestRead,
) -> Result[Bool, @node_journal.HostError] {
  @node_journal.attempt(() => {
    read(rows => plan.observed(exact => node_manifest_match_exact(rows, exact)))
  })
}

///|
#export_name("clientConsumeNodeManifestRead")
pub fn client_consume_node_manifest_read(
  selected : ClientNodeStoredPublicationObservation,
  name : String,
  cid : String,
  grant_wire : String,
  attempt_id : String,
  maximum_uses : Double,
  fund : (Int64) -> Bool,
  write : (
    (@node_journal.WriteRows) -> Unit,
    (@node_sqlite.NodeSqliteWriteOutcome, () -> Unit) -> Unit,
  ) -> Unit,
  read : NodeManifestRead,
) -> Result[Unit, @node_journal.HostError] {
  guard maximum_uses >= 1.0 &&
    maximum_uses <= 9007199254740991.0 &&
    maximum_uses.to_int64().to_double() == maximum_uses else {
    return Err(node_manifest_issue(InvalidManifestReadGrant))
  }
  @publication_host.prepare_client_manifest_read_use(
    name,
    cid,
    grant_wire,
    attempt_id,
    maximum_uses.to_int64(),
    fund,
  )
  .map_err(node_manifest_issue)
  .bind(plan => {
    let mut physical = None
    @node_journal.attempt(() => {
      write(
        rows => {
          let stage = plan.stage(
            target => {
              let (kind, key) = match target {
                ReadKey(key) => ("key", key)
                ReadAfter(key) => ("after", key)
              }
              node_manifest_observe(rows, kind, key.namespace_name, key.key, (
                key,
                revision,
                body_bytes,
              ) => { key, revision, body_bytes, })
            },
            exact => {
              node_manifest_match_exact(node_manifest_write_rows(rows), exact)
            },
            mutation => {
              rows.insert(
                mutation.target.namespace_name,
                mutation.target.key,
                mutation.body,
              )
            },
          )
          if stage is Err(issue) {
            @node_journal.abort_write(node_manifest_issue(issue))
          }
        },
        (outcome, return_original) => {
          if outcome is @node_sqlite.ScopeCommitted {
            return_original()
          }
          physical = Some(outcome)
        },
      )
    }).bind(_ => {
      match physical.unwrap() {
        @node_sqlite.ScopeCommitted => ()
        @node_sqlite.ScopeWriteRefused(cause) =>
          return Err(node_publication_sqlite_cause(cause))
        @node_sqlite.ScopeCommitUnknown(cause) =>
          if !(observe_node_manifest_use(plan, read) is Ok(true)) {
            return Err(node_publication_sqlite_cause(cause))
          }
      }
      selected.manifest_use = Some(plan)
      Ok(())
    })
  })
}

///|
#export_name("clientConfirmNodeManifestRead")
pub fn client_confirm_node_manifest_read(
  selected : ClientNodeStoredPublicationObservation,
  read : NodeManifestRead,
) -> Result[Bool, @node_journal.HostError] {
  match selected.manifest_use {
    Some(plan) => observe_node_manifest_use(plan, read)
    None => Ok(false)
  }
}
