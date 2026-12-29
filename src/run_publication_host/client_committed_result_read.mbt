///|
/// Per-Result metadata framing for ordinary availability and delivery.
pub const CLIENT_RESULT_METADATA_BYTES : Int32 = 65536

///|
/// The Run state envelope already admits this shared manifest. Other records
/// stay on the Result request's original bound and the Store caps every row.
pub fn[E] client_saved_manifest_read(
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  limits : @publication.CommittedPublicationLimits,
  changed : E,
) -> @publication.StoredManifestRead[E]? {
  if limits.wire_bytes != CLIENT_RESULT_METADATA_BYTES {
    return None
  }
  Some({
    wire_bytes: CLIENT_RUN_STATE_ORIGINAL_BYTES,
    read: (namespace_name, key) => {
      read_client_publication_store_row(
        read,
        {
          key: { namespace_name, key, },
          max_body_bytes: CLIENT_RUN_STATE_ORIGINAL_BYTES.to_int64(),
        },
        Some(0L),
        changed,
      ).map(row => row.map(row => row.body))
    },
  })
}

///|
/// The selected Result and its exact head from a single original Read.
pub struct ClientCommittedResultRead {
  selected : AdmittedCommittedResult
  data_policy_original : @publication.CapturedEffectDependencyBody?
  request : @publication.PublicationRequestContext
  head : ClientJournalPhysicalExactRow
  record : ClientJournalPhysicalExactRow
  deletion : LocalSDKDeliveryDeletionFence
  publication_attempt_cid : String
}

///|
pub(all) enum ClientCommittedResultReadShape {
  ReadResultWithSchema(String)
  LookupResultAttempt(() -> String)
}

///|
/// Read from the admitted Store of the saved Run. The selected path uses the
/// records produced by the original publication commit. Full audit remains a
/// separate operation on the original graph.
pub fn[E] read_client_committed_result_in_original(
  store : ClientLocalPublicationStoreOriginal,
  deletion : LocalSDKDeliveryDeletionFence,
  result_name : String,
  limits : @publication.CommittedPublicationLimits,
  policy : ClientLocalRunPolicyOriginal,
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  bind_original : (@publication.PublicationContract) -> Result[
    CommittedReadContext,
    E,
  ],
  invalid : (@publication.CommittedPublicationIssue) -> E,
  missing_head : () -> E,
  missing_result : E,
  shape : ClientCommittedResultReadShape,
  captured_retention_key~ : ClientJournalPhysicalKey? = None,
  select_policy? : (String) -> Result[
    @publication.CapturedEffectDependencyBody,
    E,
  ],
) -> Result[ClientCommittedResultRead, E] {
  let changed = invalid(CommittedPublicationOriginal)
  let manifest_read = client_saved_manifest_read(read, limits, changed)
  fn point(namespace_name : String, key : String) {
    read_client_publication_store_row(
      read,
      {
        key: { namespace_name, key, },
        max_body_bytes: limits.wire_bytes.to_int64(),
      },
      Some(0L),
      changed,
    )
  }
  fn body(namespace_name, key) {
    point(namespace_name, key).map(row => row.map(row => row.body))
  }
  fn stored_issue(issue) {
    @publication.map_stored_committed_result_issue(issue, invalid)
  }
  let head_namespace = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let head_row = match point(head_namespace, deletion.target().key) {
    Ok(Some(row)) => row
    Ok(None) => return Err(missing_head())
    Err(issue) => return Err(issue)
  }
  @publication.decode_committed_publication_head(
    head_row.body,
    limits,
    effect_audit=true,
  )
  .map_err(invalid)
  .bind(head => {
    @publication.read_committed_publication_request(head, body, limits)
    .map_err(stored_issue)
    .bind(bind_original)
    .bind(context => {
      if !physical_equal(context.store, store) {
        return Err(changed)
      }
      if !head.has_results() {
        let observed_at = match shape {
          ReadResultWithSchema(at) => at
          LookupResultAttempt(now) => now()
        }
        return head
          .check_retained_metadata(
            context.request,
            context.identity,
            policy.retention,
            observed_at,
          )
          .map_err(invalid)
          .bind(_ => Err(missing_result))
      }
      let retained = match
        read_client_captured_result_retention(
          captured_retention_key,
          read,
          invalid(CommittedPublicationRetention),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      @publication.committed_result_record_key(
        head.index_cid(),
        result_name,
        limits,
      )
      .map_err(invalid)
      .bind(result_key => {
        let record_namespace = @publication.COMMITTED_RESULT_RECORD_NAMESPACE
        let record = match point(record_namespace, result_key) {
          Ok(Some(row)) => row
          Err(issue) => return Err(issue)
          Ok(None) => {
            let retention = match retained {
              None => policy.retention
              Some(cid) =>
                match
                  @publication.read_committed_publication_contract(
                    "result_retention_policy", cid, body, limits,
                  ) {
                  Ok(original) => original
                  Err(issue) => return Err(stored_issue(issue))
                }
            }
            let observed_at = match shape {
              ReadResultWithSchema(at) => at
              LookupResultAttempt(now) => now()
            }
            return head
              .check_retained_metadata(
                context.request,
                context.identity,
                retention,
                observed_at,
              )
              .map_err(invalid)
              .bind(_ => {
                @publication.confirm_undeclared_committed_result(
                  head,
                  result_name,
                  body,
                  limits,
                  manifest_read~,
                )
                .map_err(stored_issue)
                .bind(_ => Err(missing_result))
              })
          }
        }
        @publication.select_stored_committed_result(
          head,
          context.request,
          context.identity,
          result_name,
          record.body,
          body,
          schema_cid => {
            match shape {
              LookupResultAttempt(_) => Ok(None)
              ReadResultWithSchema(_) =>
                body(
                  @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
                  schema_cid,
                ).bind(schema => {
                  match schema {
                    None => Err(changed)
                    Some(_) => Ok(schema)
                  }
                })
            }
          },
          limits,
          invalid,
          manifest_read~,
        ).bind(selected => {
          let data_policy_original = match select_policy {
            None => None
            Some(select) =>
              match select(selected.material().effective_data_policy_cid) {
                Ok(original) => Some(original)
                Err(issue) => return Err(issue)
              }
          }
          let data_policy_cid = data_policy_original.map(original => {
            @publication.captured_effect_dependency_body_cid(original)
          })
          let same_retention = match retained {
            Some(cid) =>
              selected.material().effective_retention_policy_cid == cid
            None =>
              selected.matches_retention(
                policy.retention,
                limits,
                data_policy_cid?,
              )
          }
          if !same_retention {
            return Err(invalid(CommittedPublicationRetention))
          }
          Ok({
            selected: { selected, },
            data_policy_original,
            request: context.request,
            head: { namespace_name: head_namespace, row: head_row, },
            record: { namespace_name: record_namespace, row: record, },
            deletion,
            publication_attempt_cid: head.attempt_cid(),
          })
        })
      })
    })
  })
}
