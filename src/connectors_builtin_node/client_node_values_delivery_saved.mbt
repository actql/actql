///|
fn[T] with_node_values_saved_result(
  reader : ClientNodeCommittedResultReader,
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  result_name : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  observe_account : () -> AuthorizationAccount,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_construction : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  cancelled : () -> Bool,
  shape : @publication_host.ClientCommittedResultReadShape,
  consume : (
    @publication_host.ClientLocalSavedRunOriginal,
    @publication_host.ClientCommittedResultRead,
    ClientNodePublicationRead,
  ) -> Result[T, ClientNodeValuesStoredPublicationIssue],
) -> Result[
  @publication_host.ClientJournalReadReply[
    T,
    @publication_host.ClientJournalOriginalDataStamp,
  ],
  ClientNodeValuesStoredPublicationIssue,
] {
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 262144,
    nodes: 65536,
    depth: 64,
  }
  let (_, _, named) = @publication_host.client_local_node_values_installed_control(
    policy,
  )
  let mut task_materials_peak = 0L
  reader.read(
    journal,
    namespace_id,
    result_name,
    limits,
    fund_body,
    cancelled,
    shape,
    read => {
      client_read_journal_saved_run_original(
        namespace_id,
        authority_scope_cid,
        definition_cid,
        policy,
        read,
        fund_submission,
        fund_run,
        peak => {
          if peak <= task_materials_peak {
            return true
          }
          if !fund_construction(peak - task_materials_peak) {
            return false
          }
          task_materials_peak = peak
          true
        },
        fund_nested,
        () => !cancelled(),
      )
      .map(result => result.0)
      .map_err(cause => SavedRun(cause))
    },
    (saved, original) => {
      if !named {
        guard observe_account().state is @authorization.Admitted(account) &&
          @publication_host.client_local_node_values_authorize_committed_result(
            policy, saved, original, account, result_name,
          ) else {
          return Err(AccessDenied)
        }
      }
      Ok(())
    },
    consume,
  )
}

///|
#export_name("clientReadNodeValuesSdkDeliveryAttempt")
pub fn client_read_node_values_sdk_delivery_attempt(
  reader : ClientNodeCommittedResultReader,
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  result_name : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  observe_account : () -> AuthorizationAccount,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_construction : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  cancelled : () -> Bool,
  now : () -> String,
) -> Result[String, @node_journal.HostError] {
  let (_, _, named) = @publication_host.client_local_node_values_installed_control(
    policy,
  )
  with_node_values_saved_result(
    reader,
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
    LookupResultAttempt(now),
    (saved, original, read) => {
      @client_local_run.read_local_node_values_sdk_delivery_attempt(
        saved,
        original,
        result_name,
        principal,
        purpose,
        attempt_id,
        (namespace_name, key, extent) => {
          read.point(namespace_name, key, extent.to_int64())
        },
      ).map_err(cause => DeliveryAttempt(cause))
    },
  )
  .map(reply => reply.original)
  .map_err(cause => node_committed_result_read_error(cause, named))
}

///|
fn node_committed_result_read_error(
  cause : ClientNodeValuesStoredPublicationIssue,
  named : Bool,
) -> @node_journal.HostError {
  match cause {
    PhysicalRead(error) => error
    SavedRun(issue) => client_node_saved_run_read_error(issue)
    OriginalMissing | MetadataDeleted =>
      node_publication_coded_error("ResultUnavailable")
    OperationUnavailable =>
      node_publication_coded_error("ClientOperationUnavailable")
    AccessDenied => node_publication_coded_error("ResultAccessDenied")
    ResultMissing if !named =>
      node_publication_coded_error("ResultAccessDenied")
    OriginalChanged
    | ResultMissing
    | DeliveryAttempt(_)
    | Storage(_)
    | Stored(_)
    | Commit(_)
    | MalformedCommittedPublication(_) => node_selected_publication_error(cause)
  }
}

///|
extern "js" fn node_selected_publication_error(
  cause : ClientNodeValuesStoredPublicationIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
type NodeSavedResultIssue = @publication_host.ClientSavedResultReadIssue[
  @node_journal.HostError,
]

///|
priv struct NodeSavedResultEvidence {
  request : @publication_host.ClientRequestIdentity
  payload : Result[
    @client_local_run.LocalSDKObservedPayload[Unit],
    @node_journal.HostError,
  ]?
  schema : String
}

///|
type NodeSavedResultJournal = @publication_host.ClientSavedResultJournal[
  @publication_host.ClientJournalOriginalDataStamp,
  NodeSavedResultEvidence,
  @node_journal.HostError,
  @node_journal.HostError,
]

///|
fn bind_node_saved_result_journal(
  journal : @node_journal.Journal,
  read : @publication_host.ClientJournalOperationRead[
    @publication_host.ClientSavedResultReadPlan[
      @publication_host.ClientJournalOriginalDataStamp,
    ],
    @publication_host.ClientSavedResultOriginal[NodeSavedResultEvidence],
    @publication_host.ClientJournalOriginalDataStamp,
    NodeSavedResultIssue,
  ],
  fund_body : (Int64) -> Bool,
  maximum_reservations : Int64,
) -> NodeSavedResultJournal {
  let bound : NodeSavedResultJournal = journal.bind(
    (rows, _, plan) => {
      guard plan is @publication_host.ObserveSavedResultWrite(_, mutations) else {
        return Err(SavedResultOriginalMismatch)
      }
      let physical = client_bind_node_publication_read(
        node_publication_journal_loan(rows),
        fund_body,
        None,
      )
      let values = FixedArray::make(mutations.length(), None)
      for i, mutation in mutations {
        let { namespace_name, key, } = mutation.target
        match
          physical.point(namespace_name, key, mutation.body.length().to_int64()) {
          Ok(row) => values[i] = row
          Err(cause) =>
            return Err(
              SavedResultStorageFailure(
                node_selected_publication_error(Storage(cause)),
              ),
            )
        }
      }
      Ok(SavedResultWriteOriginal(values))
    },
    (original, rows, plan, stage) => {
      let bytes = plan.mutations.fold(init=0L, (total, mutation) => {
        total + mutation.body.length().to_int64()
      })
      if !fund_body(bytes) {
        @node_journal.abort_write(node_publication_capacity_error())
      }
      for mutation in plan.mutations {
        if mutation.target.namespace_name ==
          @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE {
          let reservation = @publication_host.prepare_client_publication_read_evidence_reservation(
            @publication_host.client_request_scope_cid(original.request),
            maximum_reservations,
            mutation.body.length().to_int64(),
            (scope, limit) => {
              @node_journal.attempt(() => {
                read_node_delivery_evidence_usage(
                  rows,
                  scope,
                  limit.rows,
                  limit.body_bytes,
                  (rows, body_bytes) => { rows, body_bytes, },
                )
              })
            },
          )
          match reservation {
            Ok(Some(reservation)) if reserve_node_delivery_evidence(
                rows, reservation,
              ) => ()
            Err(cause) => @node_journal.abort_write(cause)
            _ =>
              @node_journal.abort_write(
                node_publication_coded_error(
                  "ClientNodeDeliveryStorageOriginalChanged",
                ),
              )
          }
          break
        }
      }
      stage()
    },
    () => (),
    cause => @node_journal.JournalFailed(SavedResultStorageFailure(cause)),
  )
  { ..bound, read_original: read, }
}

///|
async fn drive_node_values_saved_result(
  reader : ClientNodeCommittedResultReader,
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  request : @publication_host.ClientSavedResultReadRequest,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  observe_account : () -> AuthorizationAccount,
  max_bytes : Int64,
  maximum_reservations : Int64,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_construction : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  material : @publication_host.ClientSavedResultMaterialPort[
    NodeSavedResultEvidence,
    @node_journal.HostError,
  ],
  sink : @publication_host.ClientSavedResultSink[@node_journal.HostError],
  clock : @publication_host.ClientSavedResultClock[@node_journal.HostError],
  cancelled : () -> Bool,
) -> Result[
  @publication.ResultDeliveryCompletion[@publication.PublicationContract],
  NodeSavedResultIssue,
] {
  let (_, _, named) = @publication_host.client_local_node_values_installed_control(
    policy,
  )
  let journal = bind_node_saved_result_journal(
    journal,
    plan => {
      guard plan is @publication_host.ReadSavedResult(request, at) else {
        return Err(SavedResultOriginalMismatch)
      }
      with_node_values_saved_result(
        reader,
        journal,
        namespace_id,
        authority_scope_cid,
        definition_cid,
        request.result_name,
        policy,
        observe_account,
        fund_body,
        fund_submission,
        fund_run,
        fund_construction,
        fund_nested,
        cancelled,
        ReadResultWithSchema(at),
        (saved, original, read) => {
          let (snapshot, _, _) = saved.originals()
          guard @publication_host.client_saved_submission_run_identity(snapshot)
            is Some((accepted, _)) else {
            return Ok(Err(@publication_host.SavedResultOriginalMismatch))
          }
          let prepared = @client_local_run.prepare_local_node_values_saved_result_read(
            saved,
            original,
            request,
            at,
            max_bytes,
            (namespace_name, key, extent) => {
              read.point(namespace_name, key, extent.to_int64())
            },
          ).map_err(issue => {
            match issue {
              Store(Preparation(Expired)) =>
                @publication_host.SavedResultUnavailable
              _ =>
                @publication_host.SavedResultStorageFailure(
                  node_selected_publication_error(DeliveryAttempt(issue)),
                )
            }
          })
          Ok(
            prepared.bind(prepared => {
              guard prepared.selected.material_schema() is Some(schema) else {
                return Err(@publication_host.SavedResultOriginalMismatch)
              }
              let payload = if prepared.attempt
                is @publication_host.FreshSavedResult {
                Some(
                  @client_local_run.observe_local_sdk_committed_payload(
                    original,
                    (namespace_name, key, extent) => {
                      read.point(namespace_name, key, extent.to_int64())
                    },
                  ).map_err(cause => node_committed_payload_error(cause)),
                )
              } else {
                None
              }
              let evidence = { request: accepted, payload, schema, }
              @publication_host.prepare_client_saved_result_read(
                request,
                at,
                prepared,
                evidence,
                target => {
                  read
                  .point(
                    target.key.namespace_name,
                    target.key.key,
                    target.max_body_bytes,
                  )
                  .map_err(cause => {
                    node_selected_publication_error(Storage(cause))
                  })
                },
              ).map(original => {
                @publication_host.SavedResultReadOriginal(original)
              })
            }),
          )
        },
      )
      .map_err(cause => {
        match cause {
          AccessDenied => @publication_host.SavedResultAccessDenied
          ResultMissing if !named => @publication_host.SavedResultAccessDenied
          OriginalMissing | MetadataDeleted =>
            @publication_host.SavedResultUnavailable
          _ =>
            @publication_host.SavedResultStorageFailure(
              node_committed_result_read_error(cause, named),
            )
        }
      })
      .bind(reply => {
        reply.original.map(original => { original, stamp: reply.stamp, })
      })
    },
    fund_body,
    maximum_reservations,
  )
  @publication_host.client_read_saved_result(
    request, journal, material, sink, clock, cancelled,
  )
}

///|
extern "js" fn node_committed_payload_error(
  cause : @client_local_run.LocalSDKPayloadOriginalIssue[
    ClientNodePublicationIssue,
  ],
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"
