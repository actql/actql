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
extern "js" fn node_manifest_json_string(value : String) -> String =
  #|(value) => JSON.stringify(value)

///|
extern "js" fn node_manifest_utf8_extent(value : String) -> Int64 =
  #|(value) => BigInt(Buffer.byteLength(value, 'utf8'))

///|
extern "js" fn node_manifest_error_code(
  cause : @node_journal.HostError,
) -> String? = "(cause) => cause?.code"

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
#export_name("clientConsumeNodeManifestRead")
pub fn client_consume_node_manifest_read(
  selected : ClientNodeStoredPublicationObservation,
  name : String,
  cid : String,
  grant_wire : String,
  attempt_id : String,
  maximum_uses : Double,
  fund : (Int64) -> Bool,
  write : ((@node_journal.WriteRows) -> Unit) -> Unit,
  read : ((@node_journal.ReadRows) -> Bool) -> Bool,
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
    node_manifest_json_string,
    node_manifest_utf8_extent,
    fund,
  )
  .map_err(node_manifest_issue)
  .bind(plan => {
    let result = @node_journal.attempt(() => {
      write(rows => {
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
      })
    })
    if result is Err(primary) {
      if node_manifest_error_code(primary) !=
        Some("LocalSqliteStoreCommitOutcomeUnknown") ||
        !(@node_journal.attempt(() => {
          read(rows => {
            plan.observed(exact => node_manifest_match_exact(rows, exact))
          })
        })
        is Ok(true)) {
        return Err(primary)
      }
    }
    selected.manifest_use = Some(plan)
    Ok(())
  })
}

///|
#export_name("clientConfirmNodeManifestRead")
pub fn client_confirm_node_manifest_read(
  selected : ClientNodeStoredPublicationObservation,
  read : ((@node_journal.ReadRows) -> Bool) -> Bool,
) -> Result[Bool, @node_journal.HostError] {
  match selected.manifest_use {
    Some(plan) =>
      @node_journal.attempt(() => {
        read(rows => {
          plan.observed(exact => node_manifest_match_exact(rows, exact))
        })
      })
    None => Ok(false)
  }
}
