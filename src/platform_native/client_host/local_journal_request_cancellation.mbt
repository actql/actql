///|
/// Select the original Request under Cancel authority. The first Run Write
/// and both forms of cancellation use this installation's Journal.
pub fn NativeLocalJournalCapture::cancel_installed_request_in_original_read(
  self : Self,
  request_id : String,
  https_subject : (String, () -> Bytes?)?,
  retain_review? : (
    NativeCancelledEffectReview,
    @local.ClientLocalRunInstallationData,
  ) -> Unit,
) -> Result[String?, NativeLocalAdoptionIssue] {
  let authority = match https_subject {
    None => None
    Some((principal, current_account)) => {
      guard current_account() is Some(account) &&
        self.admit_configured_https_operation_in_original_read(
          principal,
          account,
          CancelConfiguredHttps(current_account),
          "run",
          "cancel",
        )
        is Ok(original) else {
        return Err(Journal(AuthorizationDenied))
      }
      Some(original)
    }
  }
  let selected = match authority {
    None => self.bind_adopted_sdk_run_policy_in_original_read()
    Some(original) =>
      self.bind_configured_https_policy_in_original_read(original)
  }
  selected.bind(policy => {
    guard policy.sdk_publication_store() is Some(store) else {
      return Err(CustodyLost)
    }
    let namespace_id = store.namespace_id
    let scope = policy.scope
    self.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => {
      let retirement = Ref(None)
      let current = () => {
        match authority {
          Some(original) => self.configured_https_cancellation_current(original)
          None =>
            self.original_run_operation_allowed(
              host,
              material,
              policy.principal,
              policy.connection,
              scope,
              "cancel",
            )
            is Ok(true)
        }
      }
      host.journal
      .record_original_request_cancellation(
        host.epoch,
        namespace_id,
        scope,
        policy.principal,
        request_id,
        current,
        reference => {
          self
          .combined_cancellation_publication(
            reference,
            store.store_authority_cid,
            namespace_id,
            store.store_record_bytes,
          )
          .map_err(issue => {
            match issue {
              Journal(original) => original
              _ => CustodyLost
            }
          })
        },
        operations,
        return_refused_write=self.return_refused_cancellation_write(),
        retirement~,
      )
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .map(result => {
        if retain_review is Some(retain) && retirement.val is Some(review) {
          retain(review, store)
        }
        result.map(pair => {
          let (action, run) = pair
          let kind = match action {
            @host.AcceptCancellation => "accepted"
            @host.AlreadyRequested => "already_requested"
            @host.AlreadyTerminal => "already_terminal"
          }
          let answer : Json = match run {
            None => { "requestId": request_id, "kind": kind }
            Some((definition_cid, revision)) => {
              if action is (@host.AcceptCancellation | @host.AlreadyRequested) {
                self.signal_original_source_stop(
                  namespace_id, scope, definition_cid,
                )
              }
              {
                "requestId": request_id,
                "kind": kind,
                "ref": {
                  "namespaceId": namespace_id,
                  "authorityScopeCid": scope,
                  "runDefinitionCid": definition_cid,
                },
                "revision": revision.to_double(),
              }
            }
          }
          answer.stringify()
        })
      })
    })
  })
}

///|
fn NativeClientRunJournal::record_original_request_cancellation(
  self : Self,
  epoch : NativeClientEpochAuthority,
  namespace_id : String,
  scope : String,
  principal : String,
  request_id : String,
  current : () -> Bool,
  publisher : (NativeClientSubmissionReference) -> Result[
    NativeClientCancellationPublication,
    NativeClientRunJournalIssue,
  ],
  operations : NativeClientJournalOperationAccess,
  return_refused_write~ : Bool,
  retirement? : Ref[NativeCancelledEffectReview?],
) -> Result[
  (@host.ClientRunCancellationAction, (String, Int64)?)?,
  NativeClientRunJournalIssue,
] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  let reads = Some(operations.reads)
  self.transaction_with_commit_policy(
    () => {
      let read = (namespace_name, key, max_body_bytes) => {
        self.read_bounded_journal_point(
          { key: { namespace_name, key, }, max_body_bytes, },
          reads,
        )
      }
      let decode = submitted_decode_construction(self.database, reads).unwrap_or(_ => {
          Err(@host.ClientJournalDecodingIssue::CustodyLost)
        },
      )
      guard submitted_encode_construction(self.database, operations)
        is Some(fund) else {
        return Err(CapacityExceeded)
      }
      let select = id => {
        @host.read_client_request_cancellation_target(
          namespace_id,
          scope,
          id,
          read,
          decode,
          bytes => fund(bytes, 1, 0) is Ok(_),
          original => {
            let reference = native_submission_reference_record(original)
            self.verify_submission_locked(epoch, reference, scope, true, reads~)
            is Ok(@scope.Admissible | @scope.Expired)
          },
          current,
        ).map_err(issue => {
          match issue {
            Observation(issue) => issue
            Unauthorized => AuthorizationDenied
            CapacityExceeded => CapacityExceeded
            CustodyLost => CustodyLost
          }
        })
      }
      let selected = if @publication.valid_contract_cid(request_id) {
        match select(request_id) {
          Ok(target) => target
          Err(issue) => return Err(issue)
        }
      } else {
        None
      }
      let target = match selected {
        Some(target) => target
        None => {
          let named = match
            self.resolve_original_request_name_locked(
              epoch,
              operations.reads,
              namespace_id,
              scope,
              principal,
              request_id,
            ) {
            Ok(Some(value)) => value
            Ok(None) => return Ok(None)
            Err(issue) => return Err(issue)
          }
          let (id, expected_intent) = named
          match select(id) {
            Ok(Some(target)) if @host.client_submitted_intent_cid(
                @host.client_request_cancellation_target_record(target).intent,
              ) ==
              expected_intent => target
            Ok(_) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
        }
      }
      let record = @host.client_request_cancellation_target_record(target)
      if record.run_admission is Some((request, definition_cid, _)) {
        let run = match self.retained(request, reads~) {
          Ok(Some(run)) => run
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        let publication = if run.publication_binding is None &&
          !run.dispatch_reserved &&
          !run.physical_start_claimed {
          { binding: None, reference: None, observe: (_, _) => Ok(false), }
        } else {
          match
            publisher(native_submission_reference_record(record.reference)) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        }
        let terminal = match (publication.observe)(run, operations) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let action = match
          @host.prepare_client_run_cancellation(
            run.definition,
            definition_cid,
            current(),
            terminal,
            run.cancellation_requested(),
          ) {
          Ok(value) => value
          Err(@host.AuthorizationDenied) => return Err(AuthorizationDenied)
          Err(issue) => return Err(Start(issue))
        }
        if action != @host.AcceptCancellation {
          return Ok(Some((action, Some((definition_cid, run.revision)))))
        }
        guard run.revision < 2147483647L else { return Err(CapacityExceeded) }
        // The Request is the replay identity. A fresh internal cancellation ID
        // keeps its Run receipt independent of IDs chosen by the caller.
        let cancel_id = match epoch.crypto.random_bytes(32) {
          Ok(bytes) => epoch_hex(bytes)
          Err(issue) => return Err(Epoch(Crypto(issue)))
        }
        // Reuse the same live Run and terminal observation inside this Write.
        let publication = { ..publication, observe: (_, _) => Ok(terminal), }
        return self
          .record_run_cancellation_locked(
            request,
            namespace_id,
            cancel_id,
            run.revision.to_int(),
            current,
            publication,
            operations,
            () => Ok(Some(run)),
            retirement?,
          )
          .map(result => {
            let (saved, _) = result
            Some(
              (saved.action, Some((definition_cid, saved.observed_revision))),
            )
          })
      }
      let receipt = match
        @host.inspect_client_request_cancellation_target(target, read, current) {
        Ok(value) => value
        Err(Observation(issue)) => return Err(issue)
        Err(Unauthorized) => return Err(AuthorizationDenied)
        Err(CapacityExceeded) => return Err(CapacityExceeded)
        Err(CustodyLost) => return Err(CustodyLost)
      }
      let plan = match
        @host.prepare_client_request_cancellation_before_run(
          target, receipt, current,
        ) {
        Ok(value) => value
        Err(Unauthorized) => return Err(AuthorizationDenied)
        Err(Observation(issue)) => return Err(issue)
        Err(_) => return Err(CustodyLost)
      }
      let (_, mutations) = @host.client_request_cancellation_journal_write_rows(
        plan,
      )
      for mutation in mutations {
        match
          apply_client_journal_mutation(self.database, mutation, operations) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      Ok(Some(@host.client_request_cancellation_journal_write_outcome(plan)))
    },
    reads~,
    return_refused_write~,
  )
}
