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
  sample_time : () -> String?,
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
        let description_issue = (
          issue : @local_run.LocalSavedResultDescriptionIssue,
        ) => {
          match issue {
            DescriptionTooLarge => {
              failure.val = "ResultDescriptionTooLarge"
              @host.SavedResultUnavailable
            }
            DescriptionGrantDenied => @host.SavedResultAccessDenied
            DescriptionUnavailable | DescriptionInvalidClock =>
              @host.SavedResultUnavailable
          }
        }
        let (wire, grant) = match
          @local_run.prepare_local_saved_result_description(
            original,
            request.format,
            at,
            request.limits,
            reply_limits,
            expires_at => {
              if self.account_purpose is ConfiguredHttpsResultDescription(_) {
                @local_run.sdk_manifest_read_terms(
                  request.principal_id,
                  request.purpose,
                  request.attempt_id,
                  expires_at,
                  10000000L,
                ).map_err(description_issue)
              } else {
                self
                .local_manifest_read_terms(
                  record.request,
                  original,
                  target,
                  at,
                  expires_at,
                )
                .map_err(denied)
              }
            },
            description_issue,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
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
        .map(plan => (wire, original, target, clock_cid, plan, grant, grant_use))
        .map_err(issue => {
          SavedResultStorageFailure(SavedResultNativeStore(issue))
        })
      },
      describe=true,
    )
    .bind(value => value)
  let (wire, original, target, clock_cid, clock, grant, grant_use) = match
    prepared {
    Ok(value) => value
    Err(SavedResultAccessDenied) => return Err("ResultAccessDenied")
    Err(
      SavedResultStorageFailure(
        SavedResultNativeStore(MalformedClock | ClockRegression),
      ),
    ) => return Err("ClientHostFailure")
    Err(_) => return Err(failure.val)
  }
  let selected = original.selected.selected()
  let latest = Ref(at)
  // Synchronous checks use the admitted selection and grant. Only the
  // original accepted time participates in the clock and Manifest-use write.
  let time_current = fn() -> Result[Unit, NativeClientRunJournalIssue] {
    guard sample_time() is Some(now) && now >= latest.val else {
      return Err(PublicationObservation(ClockRegression))
    }
    guard selected.metadata_retained_at(now) else {
      return Err(PublicationObservation(StateCollision))
    }
    guard @publication.manifest_read_grant_valid_at(grant, now) else {
      return Err(AuthorizationDenied)
    }
    latest.val = now
    Ok(())
  }
  let stored = capture.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    capture
    .current_original_adoption_material(host, queries)
    .bind(material => {
      match time_current() {
        Ok(_) => ()
        Err(issue) => return Err(Journal(issue))
      }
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
              describe=true,
            )
            .map_err(_ => NativeClientRunJournalIssue::AuthorizationDenied)
          })
          .bind(_ => time_current())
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
    Err(Journal(PublicationObservation(ClockRegression))) =>
      Err("InvalidResultAccessClock")
    Err(_) => Err("ResultDescriptionUnavailable")
  }
}

///|
fn NativeLocalReadPolicyBinding::local_manifest_read_terms(
  self : Self,
  request : @host.ClientRequestIdentity,
  original : @host.ClientCommittedResultRead,
  target : @result_access.NativeResultAccessRequest,
  at : String,
  expires_at : String,
) -> Result[@publication.PublicationReadGrantTerms, NativeLocalReadBindingIssue] {
  guard original.data_policy_original is Some(policy) else {
    return Err(MaterialUnavailable)
  }
  let selected = original.selected.selected()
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
  self
  .retain_result_policy_original(request, facts, policy)
  .bind(_ => {
    self.read_admission_preimages(
      request,
      facts,
      material.effective_data_policy_cid,
      expires_at~,
    )
  })
  .map(terms => {
    principal_id: target.principal_id,
    purpose: target.purpose,
    data_ceiling_cid: terms.ceiling.cid,
    max_bytes: self.selection.max_bytes,
    max_uses: 1,
    expires_at,
    authorization_context_cid: terms.authorization.cid,
  })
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
  prepare_saved_result_description_write_plan(
    clock,
    [original.head, original.record],
    grant_use,
    target => self.physical_header(target),
    exact => self.match_journal_plan_guards(exact) is Ok(_),
  ).bind(plan => {
    self
    .stage_journal_write_plan(plan)
    .map_err(failure => {
      match failure {
        JournalStageConflict(cause) | JournalStageFailed(cause) => cause
      }
    })
  })
}

///|
fn prepare_saved_result_description_write_plan(
  clock : @host.ClientJournalPhysicalWritePlan,
  result_guards : FixedArray[@host.ClientJournalPhysicalExactRow],
  grant_use : @host.ClientManifestReadUse,
  observe : (@host.ClientJournalPhysicalReadTarget) -> Result[
    @host.ClientJournalPhysicalHeader?,
    @sqlite.NativeSqliteIssue,
  ],
  matches : (FixedArray[@host.ClientJournalPhysicalExactRow]) -> Bool,
) -> Result[@host.ClientJournalPhysicalWritePlan, NativeClientRunJournalIssue] {
  let issue : Ref[NativeClientRunJournalIssue?] = Ref(None)
  let changes = Array(capacity=2)
  let staged = grant_use.stage(
    target => {
      match observe(target) {
        Ok(value) => value
        Err(cause) => {
          issue.val = Some(Physical(cause))
          None
        }
      }
    },
    matches,
    change => changes.push(change),
  )
  if issue.val is Some(issue) {
    return Err(issue)
  }
  if staged is Err(_) {
    return Err(CustodyLost)
  }
  Ok({
    guards: FixedArray::from_array(
      clock.guards.iter().concat(result_guards.iter()).collect(),
    ),
    mutations: FixedArray::from_array(
      clock.mutations.iter().concat(changes.iter()).collect(),
    ),
    exact_replacement: None,
  })
}
