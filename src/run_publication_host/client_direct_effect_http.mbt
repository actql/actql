///|
pub(all) enum ClientDirectEffectHttpIssue[Issue] {
  DirectHttpDispatch(ClientEffectRowDispatchIssue)
  DirectHttpRecord(ClientEffectDispatchWriteIssue[Issue])
  DirectHttpJournal(Issue)
}

///|
pub(all) enum ClientDirectEffectHttpOutcome[Cause] {
  DirectHttpSaved(@effect.EffectLedgerEntry)
  DirectHttpUnsent(Cause)
  DirectHttpUnknown(@http.HttpBodyReadIssue[Cause])
}

///|
pub type ClientDirectEffectHttpRead[Issue] = (String, String, Int64) -> Result[
  ClientJournalPhysicalRow?,
  Issue,
]

///|
pub(all) struct ClientDirectEffectHttpJournal[Issue] {
  // The owner lends a physical sender only from an acknowledged original
  // Write. The sender returns the enclosing Read before entering IO.
  commit_dispatch : async (
    ClientJournalPhysicalWritePlan,
    @effect.EffectLedgerEntry,
  ) -> Result[Unit, Issue] noraise
  with_response_read : async (
    (ClientDirectEffectHttpRead[Issue]) -> Result[
      ClientDirectEffectLedgerPlan?,
      ClientEffectDispatchWriteIssue[Issue],
    ],
  ) -> Result[
    ClientDirectEffectLedgerPlan?,
    ClientEffectDispatchWriteIssue[Issue],
  ] noraise
  commit_observation : async (
    ClientDirectEffectLedgerPlan,
    ClientDirectEffectLedgerPlan,
  ) -> Result[Unit, Issue] noraise
  fund_dispatch : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ]
  fund_observation : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ]
}

///|
pub fn ClientDirectEffectLedgerPlan::matches_first_start(
  self : Self,
  request : ClientRequestIdentity,
  definition_cid : String,
  revision : Int64,
) -> Bool {
  self.run_row.revision == revision &&
  client_request_identity_relation(self.run.request, request) is SameRequest &&
  @publication.publication_contract_identity(self.run.definition) ==
  definition_cid
}

///|
/// The first-start owner supplies its physical operations to the same
/// single-send progression as an approved Effect. A retained row lends no IO.
pub async fn[Issue, Cause] ClientDirectEffectLedgerPlan::drive_http_row(
  self : Self,
  claim : ClientEffectDispatchClaim,
  journal : ClientDirectEffectHttpJournal[Issue],
  send : ClientEffectHttpSend[Cause],
  maximum_response_bytes : Int32,
) -> Result[
  @effect.EffectSendClaim[
    (ClientDirectEffectLedgerPlan, ClientDirectEffectHttpOutcome[Cause]),
    @effect.EffectRowAction,
  ],
  ClientDirectEffectHttpIssue[Issue],
] {
  drive_client_effect_http_once(
    () => {
      match self.prepare_dispatch([claim], journal.fund_dispatch) {
        Ok(AppendEffectDispatchBatch(next, [dispatch], [_])) =>
          (journal.commit_dispatch)(next.write, dispatch)
          .map(_ => @effect.Acquired((next, dispatch)))
          .map_err(issue => DirectHttpJournal(issue))
        Ok(RetainEffectDispatchBatch([action])) => Ok(@effect.Retained(action))
        Err(issue) => Err(DirectHttpDispatch(issue))
        _ => Err(DirectHttpDispatch(InvalidEffectDispatch))
      }
    },
    ticket => ticket.1,
    send,
    maximum_response_bytes,
    DirectHttpDispatch(EffectDispatchCapacity),
    (ticket, received) => {
      let (owner, dispatch) = ticket
      let response = received.response
      record_direct_effect_http_observation(
        owner,
        (journal.with_response_read)(read => {
          owner.prepare_response(
            [dispatch],
            received.use_cid,
            response.status,
            response.body,
            read,
            journal.fund_observation,
          )
        }),
        journal.commit_observation,
      ).map(next => (next, DirectHttpSaved(dispatch)))
    },
    (ticket, cause) => (ticket.0, DirectHttpUnsent(cause)),
    ticket => {
      let (owner, dispatch) = ticket
      record_direct_effect_http_observation(
        owner,
        owner.prepare_unknown([dispatch], journal.fund_observation),
        journal.commit_observation,
      )
    },
    (observed, cause) => (observed, DirectHttpUnknown(cause)),
  )
}

///|
async fn[Issue] record_direct_effect_http_observation(
  owner : ClientDirectEffectLedgerPlan,
  plan : Result[
    ClientDirectEffectLedgerPlan?,
    ClientEffectDispatchWriteIssue[Issue],
  ],
  commit : async (ClientDirectEffectLedgerPlan, ClientDirectEffectLedgerPlan) -> Result[
    Unit,
    Issue,
  ] noraise,
) -> Result[ClientDirectEffectLedgerPlan, ClientDirectEffectHttpIssue[Issue]] noraise {
  match plan {
    Ok(Some(successor)) =>
      commit(owner, successor)
      .map(_ => successor)
      .map_err(issue => DirectHttpJournal(issue))
    Ok(None) => Ok(owner)
    Err(issue) => Err(DirectHttpRecord(issue))
  }
}
