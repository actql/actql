///|
/// The selected Result and its exact head from a single original Read.
pub struct ClientCommittedResultRead {
  selected : AdmittedCommittedResult
  request : @publication.PublicationRequestContext
  head : ClientJournalPhysicalExactRow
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
  head_key : String,
  result_name : String,
  limits : @publication.CommittedPublicationLimits,
  saved : ClientLocalSavedRunOriginal,
  read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  bind_original : (@publication.CommittedPublicationHead, Bytes, String) -> Result[
    (
      CommittedReadContext,
      @publication.AdmittedCommittedPublication,
      ClientJournalPhysicalRow?,
    ),
    E,
  ],
  invalid : (@publication.CommittedPublicationIssue) -> E,
  missing_head : E,
  missing_result : E,
  shape : ClientCommittedResultReadShape,
) -> Result[ClientCommittedResultRead, E] {
  let changed = invalid(CommittedPublicationOriginal)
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
  fn required_point(namespace_name : String, key : String, missing : E) {
    point(namespace_name, key).bind(row => {
      match row {
        None => Err(missing)
        Some(row) => Ok(row)
      }
    })
  }
  let head_namespace = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  required_point(head_namespace, head_key, missing_head).bind(head_row => {
    @publication.decode_committed_publication_head(head_row.body, limits)
    .map_err(invalid)
    .bind(head => {
      @publication.committed_result_record_key(
        head.index_cid(),
        result_name,
        limits,
      )
      .map_err(invalid)
      .bind(result_key => {
        bind_original(head, head_row.body, result_key).map(original => {
          (result_key, original)
        })
      })
      .bind(bound => {
        let (result_key, (context, admitted, observed)) = bound
        if !physical_equal(context.store, store) || !admitted.matches_head(head) {
          return Err(changed)
        }
        let record = match observed {
          Some(row) if row.key == result_key && row.revision == 0L =>
            Ok(observed)
          Some(_) => Err(changed)
          None =>
            point(@publication.COMMITTED_RESULT_RECORD_NAMESPACE, result_key)
        }
        record
        .bind(row => {
          match row {
            Some(row) =>
              @publication.decode_committed_result_record(row.body, limits).map_err(
                invalid,
              )
            None => {
              let observed_at = match shape {
                ReadResultWithSchema(observed_at) => observed_at
                LookupResultAttempt(now) => now()
              }
              head
              .check_retained_metadata(
                context.request,
                context.identity,
                saved.policy.retention,
                observed_at,
              )
              .map_err(invalid)
              .bind(_ => {
                @publication.confirm_undeclared_committed_result(
                  head,
                  result_name,
                  (namespace_name, key) => {
                    point(namespace_name, key).map(row => {
                      row.map(row => row.body)
                    })
                  },
                  limits,
                )
                .map_err(issue => {
                  match issue {
                    Read(cause) => cause
                    Bounds => invalid(CommittedPublicationBounds)
                    Contract(_) => invalid(CommittedPublicationWire)
                    Missing(_) | References => changed
                  }
                })
                .bind(_ => Err(missing_result))
              })
            }
          }
        })
        .bind(record => {
          let schema = match shape {
            LookupResultAttempt(_) => Ok(None)
            ReadResultWithSchema(_) =>
              required_point(
                @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
                record.schema_cid(),
                changed,
              ).map(row => Some(row.body))
          }
          schema
          .bind(schema => {
            admitted
            .select(
              context.request,
              context.identity,
              result_name,
              record,
              schema,
              limits,
            )
            .map_err(invalid)
          })
          .bind(selected => {
            if !selected.matches_retention(saved.policy.retention) {
              return Err(invalid(CommittedPublicationRetention))
            }
            Ok({
              selected: { selected, },
              request: context.request,
              head: { namespace_name: head_namespace, row: head_row, },
              publication_attempt_cid: head.attempt_cid(),
            })
          })
        })
      })
    })
  })
}
