///|
/// Describe the original Result without opening its payload. The read and
/// the acknowledged Manifest grant use share the same adopted Journal.
pub fn NativeLocalReadPolicyBinding::describe_saved_result_in_original_read(
  self : Self,
  run : NativeClientOriginalRunSelection,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientSavedResultReadRequest,
  at : String,
  reply_limits : @publication.CommittedPublicationLimits,
) -> Result[String, String] {
  guard self.capture is Some(capture) else {
    return Err("ResultDescriptionUnavailable")
  }
  let failure = Ref("ResultDescriptionUnavailable")
  let prepared = self
    .with_saved_result_original_in_original_read(
      run,
      store,
      namespace_id,
      request,
      at,
      (cause : NativeSavedResultCause) => cause,
      (_, record, original, target, read, denied) => {
        let selected = original.selected.selected()
        guard selected.retention_clock_contract_cid() is Ok(clock_cid) else {
          return Err(SavedResultUnavailable)
        }
        let funded = (bytes : Int64) => {
          capture.fund_saved_result_read_metadata(bytes, bytes)
        }
        if !funded(reply_limits.wire_bytes.to_int64()) {
          return Err(SavedResultUnavailable)
        }
        let prepared = if self.account_purpose
          is ConfiguredHttpsResultDescription(_) {
          match
            @local_run.prepare_local_saved_result_description(
              original,
              request.principal_id,
              request.purpose,
              request.attempt_id,
              request.format,
              at,
              10000000L,
              request.limits,
              reply_limits,
            ) {
            Ok(value) => value
            Err(@local_run.DescriptionTooLarge) => {
              failure.val = "ResultDescriptionTooLarge"
              return Err(SavedResultUnavailable)
            }
            Err(@local_run.DescriptionGrantDenied) =>
              return Err(SavedResultAccessDenied)
            Err(_) => return Err(SavedResultUnavailable)
          }
        } else {
          guard selected.metadata_retained_at(at) &&
            original.data_policy_original is Some(policy) else {
            return Err(SavedResultUnavailable)
          }
          let material = selected.material()
          let (index, manifest) = selected.publication_identities()
          let facts : @result_access.NativeResultReadFacts = {
            request: target,
            public_index_entry_cid: index,
            result_manifest_cid: manifest,
            result_artifact_cid: material.result_artifact_cid,
            result_definition_cid: material.result_definition_cid,
            material_generation_cid: material.material_generation_cid,
            observed_at: at,
          }
          let policy_cid = material.effective_data_policy_cid
          let terms = match
            self
            .retain_result_policy_original(record.request, facts, policy)
            .bind(_ => {
              self.read_admission_preimages(record.request, facts, policy_cid)
            }) {
            Ok(value) => value
            Err(issue) => return Err(denied(issue))
          }
          let (wire, bytes) = match
            selected.describe_reply(
              original.request,
              request.format,
              request.limits,
              reply_limits,
            ) {
            Ok(value) => value
            Err(@publication.DeliveryIssuanceEncoding) => {
              failure.val = "ResultDescriptionTooLarge"
              return Err(SavedResultUnavailable)
            }
            Err(_) => return Err(SavedResultUnavailable)
          }
          guard selected.issue_manifest_grant(
              {
                principal_id: request.principal_id,
                purpose: request.purpose,
                data_ceiling_cid: terms.ceiling.cid,
                max_bytes: self.selection.max_bytes,
                max_uses: 1,
                expires_at: self.expires_at,
                authorization_context_cid: terms.authorization.cid,
              },
              request.limits,
            )
            is Ok(grant) &&
            @publication.manifest_read_grant_allows_bytes(
              grant,
              bytes.to_int64(),
            ) else {
            return Err(SavedResultAccessDenied)
          }
          (wire, grant)
        }
        let (wire, grant) = prepared
        guard @host.prepare_client_manifest_read_use(
            @publication.publication_contract_name(grant),
            @publication.publication_contract_identity(grant),
            @publication.publication_contract_json(grant),
            request.attempt_id,
            1L,
            funded,
          )
          is Ok(grant_use) else {
          return Err(SavedResultAccessDenied)
        }
        prepare_native_saved_result_clock(
          clock_cid,
          at,
          read,
          clock_owner=Some(store.publication_clocks()),
        )
        .map(plan => (wire, original, target, clock_cid, plan, grant_use))
        .map_err(issue => {
          SavedResultStorageFailure(SavedResultNativeStore(issue))
        })
      },
    )
    .bind(value => value)
  let (wire, original, target, clock_cid, clock, grant_use) = match prepared {
    Ok(value) => value
    Err(SavedResultAccessDenied) => return Err("ResultAccessDenied")
    Err(_) => return Err(failure.val)
  }
  let stored = capture.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    capture
    .current_original_adoption_material(host, queries)
    .bind(material => {
      host.journal
      .transaction_with_reads(
        () => {
          queries
          .stage_saved_result_description(original, clock, grant_use)
          .bind(_ => {
            self
            .require_request_in_snapshot(
              run.request,
              target,
              at,
              material,
              reads,
            )
            .map_err(_ => NativeClientRunJournalIssue::AuthorizationDenied)
          })
        },
        reads=Some(reads),
      )
      .map_err(issue => Journal(issue))
    })
  })
  match stored {
    Ok(_) => {
      store.publication_clocks().confirm(clock_cid, at)
      Ok(wire)
    }
    Err(Journal(AuthorizationDenied)) => Err("ResultAccessDenied")
    Err(_) => Err("ResultDescriptionUnavailable")
  }
}

///|
fn NativeLocalJournalReadQueries::stage_saved_result_description(
  self : Self,
  original : @host.ClientCommittedResultRead,
  clock : @host.ClientJournalPhysicalWritePlan,
  grant_use : @host.ClientManifestReadUse,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.physical_header(ReadKey(original.deletion.target())) is Ok(None) else {
    return Err(CustodyLost)
  }
  let issue : Ref[NativeClientRunJournalIssue?] = Ref(None)
  let changes = Array(capacity=2)
  let staged = grant_use.stage(
    target => {
      match self.physical_header(target) {
        Ok(value) => value
        Err(cause) => {
          issue.val = Some(Physical(cause))
          None
        }
      }
    },
    exact => self.match_journal_plan_guards(exact) is Ok(_),
    change => changes.push(change),
  )
  if issue.val is Some(issue) {
    return Err(issue)
  }
  if staged is Err(_) {
    return Err(CustodyLost)
  }
  let plan : @host.ClientJournalPhysicalWritePlan = {
    guards: FixedArray::from_array(
      clock.guards
      .iter()
      .concat([original.head, original.record].iter())
      .collect(),
    ),
    mutations: FixedArray::from_array(
      clock.mutations.iter().concat(changes.iter()).collect(),
    ),
    exact_replacement: None,
  }
  self
  .stage_journal_write_plan(plan)
  .map_err(issue => {
    match issue {
      JournalStageConflict(cause) | JournalStageFailed(cause) => cause
    }
  })
}
