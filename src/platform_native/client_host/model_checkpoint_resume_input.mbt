///|
/// The owned result returned after the original Read, before the separately
/// acknowledged resume Write. Only the claim acknowledgement admits Entry.
priv struct NativeModelCheckpointResumeInput {
  request : @host.ClientRequestIdentity
  grant : @checkpoint.ModelInvocationGrant
  input : @host.ClientModelResumeInputOriginal
  source_captures : Array[Bytes]
  inventory : NativeModelRecoveryInventory
}

///|
/// Reuse the Store receiver borrowed by the authenticated Checkpoint selector.
/// Its fixed input and attempt census both belong to that same Read.
fn read_native_model_checkpoint_resume_input(
  original : @host.ClientClosedModelCheckpointOriginal,
  checkpoint_cid : String,
  definition_cid : String,
  compiled : @host.ClientCompiledRun,
  store : @publication_store.Store,
  queries : NativeLocalJournalReadQueries,
  crypto : @crypto.Library,
  read_key : () -> Result[Bytes, NativeClientRunJournalIssue],
  at : String,
  maximum : Int64,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_physical : (Int64) -> Bool,
) -> Result[NativeModelCheckpointResumeInput, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  let operations = queries.operation_access()
  original
  .read_approved_input(
    checkpoint_cid,
    definition_cid,
    at,
    (artifact, limits) => {
      // Reading epoch custody uses the Journal. Acquire the key before
      // lending the publication Store, then return the Store before census.
      read_key().bind(key => {
        with_saved_model_read(store, operations.publication_read, read => {
          read_native_model_checkpoint_holding(
            read, artifact, limits, crypto, key, at, current, fund, fund_physical,
          )
        })
      })
    },
    CustodyLost,
    issue => {
      match issue {
        @checkpoint.DecisionOutsideWindow =>
          NativeClientRunJournalIssue::Checkpoint(Expired)
        _ => CustodyLost
      }
    },
  )
  .bind(pair => {
    let (grant, (input, source_captures)) = pair
    guard current() &&
      original.model_recovery_authority_cid(grant, compiled) is Ok(authority) else {
      return Err(CustodyLost)
    }
    read_native_model_recovery_inventory(
      input.scope,
      authority,
      queries,
      operations,
      maximum,
      fund,
    ).bind(inventory => {
      if current() {
        Ok({
          request: original.request,
          grant,
          input,
          source_captures,
          inventory,
        })
      } else {
        Err(AuthorizationDenied)
      }
    })
  })
}

///|
fn read_native_model_checkpoint_holding(
  read : @publication_store.NativePublicationRead,
  artifact : @checkpoint.SealedCheckpoint,
  limits : @checkpoint.WireLimits,
  crypto : @crypto.Library,
  key : Bytes,
  at : String,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_physical : (Int64) -> Bool,
) -> Result[
  (
    @checkpoint.ModelCheckpointBinding,
    (@host.ClientModelResumeInputOriginal, Array[Bytes]),
  ),
  NativeClientRunJournalIssue,
] {
  read
  .read_model_waiting_holdings(artifact, crypto, key, fund_physical)
  .map_err(issue => PublicationObservation(issue))
  .bind(pair => {
    let (continuation, review) = pair
    let mut failed = None
    match
      @host.read_client_model_resume_input(
        artifact,
        continuation,
        review,
        limits,
        at,
        current,
        fund,
        (receipt, _) => {
          match
            read.read_model_captured_input(receipt, crypto, key, fund_physical) {
            Ok(bytes) => Ok(bytes)
            Err(issue) => {
              failed = Some(issue)
              Err(@host.InvalidMaterial)
            }
          }
        },
      ) {
      Ok((binding, input, source_original)) => {
        let mut retained = 0L
        let source_captures = []
        for occurrence in 0..<source_original.source_captures().length() {
          match
            read.read_model_waiting_source_capture(
              source_original,
              occurrence,
              crypto,
              key,
              bytes => fund_physical(retained + bytes),
            ) {
            Ok(body) => {
              retained += body.length().to_int64()
              source_captures.push(body)
            }
            Err(issue) => return Err(PublicationObservation(issue))
          }
        }
        Ok((binding, (input, source_captures)))
      }
      Err(_) =>
        Err(
          failed
          .map(issue => PublicationObservation(issue))
          .unwrap_or(CustodyLost),
        )
    }
  })
}
