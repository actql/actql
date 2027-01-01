///|
/// The same Store's current owner can inspect a saved Model Work. Observers
/// require full settlement. Explicit retry can use the same initial claim
/// only with a saved first response and a verified untouched suffix.
struct NativeSettledModelCompletion {
  request : @host.ClientRequestIdentity
  definition_cid : String
  revision : Int64
  decisions : NativeSettledExecutionDecisions
  mut continuation : NativeSettledModelContinuation
  binding : String
  saved : NativeCompletedModelScope
  preceding : Array[NativeCompletedModelScope]
  preflight_input : @host.ClientModelResumeInputOriginal?
  overrun : @publication.BoundModelHttpFailure?
  submitted : NativeClientSubmittedIntentRecord
}

///|
priv enum NativeSettledExecutionDecisions {
  ObserveExistingDecisions
  RecordRecoveryDecisions(Int32)
}

///|
priv enum NativeSettledModelContinuation {
  ReplayRecordedModel
  ResumeValuesModel
  ResumeFileModel(Int64)
}

///|
priv enum NativeInitialModelRecovery {
  ReconciliationRequired(NativeClientRunRecord)
  WithCapturedInput(
    @host.ClientModelResumePreparationOriginal,
    NativeSettledModelCompletion,
    @host.ClientAcceptedCancellationHead?,
  )
}

///|
fn NativeSettledModelCompletion::matches_run(
  self : Self,
  run : NativeClientRunRecord,
) -> Bool {
  let revision = match self.continuation {
    ResumeFileModel(revision) => revision
    ReplayRecordedModel | ResumeValuesModel => self.revision
  }
  !run.cancellation_requested() && self.matches_run_cut(run, revision)
}

///|
fn NativeSettledModelCompletion::matches_initial_cut(
  self : Self,
  run : NativeClientRunRecord,
) -> Bool {
  self.matches_run_cut(run, self.revision)
}

///|
fn NativeSettledModelCompletion::matches_run_cut(
  self : Self,
  run : NativeClientRunRecord,
  revision : Int64,
) -> Bool {
  run.initial_model_completion_claimed() &&
  run.revision == revision &&
  run.publication_binding == Some(self.binding) &&
  @host.client_request_identity_relation(run.request, self.request) ==
  @host.SameRequest &&
  @publication.publication_contract_identity(run.definition) ==
  self.definition_cid
}

///|
fn NativeModelRecoveryInventory::is_complete(self : Self) -> Bool {
  let inventory = self.inventory
  !inventory.unresolved && inventory.entered_slots == inventory.slots
}

///|
/// A cold observer may look for a confirmed cancellation overrun. An
/// unsettled preflight alone gives it no stop evidence to check.
fn NativeModelRecoveryInventory::can_check_observed_recovery_anchor(
  self : Self,
  cancelling~ : Bool,
  unsettled_preflight~ : Bool,
) -> Bool {
  self.is_complete() || (cancelling && !unsettled_preflight)
}

///|
// Opening a new File successor requires an entered and fully settled
// predecessor. An empty completion can still be read during replay.
fn NativeModelRecoveryInventory::can_enter_file_successor(
  self : Self,
  settled_only~ : Bool,
) -> Bool {
  !settled_only && self.inventory.slots > 0 && self.is_complete()
}

///|
/// Only an authenticated overrun on the last entered slot can close this
/// cancelled prefix. An unanswered Entry is never a physical stop proof.
fn NativeModelRecoveryInventory::stopped_overrun_prefix(
  self : Self,
  overrun_slot : Int32?,
) -> Bool {
  let entered = self.inventory.entered_slots
  guard !self.inventory.unresolved &&
    entered > 0 &&
    overrun_slot == Some(entered - 1) else {
    return false
  }
  for i, slot in self.slots {
    if i < entered {
      guard slot is Settled({ has_ordinal: true, .. }) else { return false }
    } else if !(slot is Untouched) {
      return false
    }
  }
  true
}

///|
/// A successor may run only after the scheduler has finished replaying
/// the active scope. A pending Entry still fences the entire group.
fn NativeModelRecoveryInventory::can_resume_direct_group(self : Self) -> Bool {
  !self.inventory.unresolved &&
  (self.is_complete() || self.has_replayable_prefix())
}

///|
/// The authenticated census includes every Entry and its reservation.
/// The first settlement owns the captured input. Later unanswered entries
/// are restored as unknown, never sent again. Core decides whether an
/// untouched slot may run under the original on_non_success mode.
fn NativeModelRecoveryInventory::has_replayable_prefix(self : Self) -> Bool {
  let census = self.inventory
  census.entered_slots > 0 &&
  census.entered_slots < census.slots &&
  self.slots[0] is Settled({ has_ordinal: true, .. })
}

///|
/// The accepted initial dispatch has no delegated action. Match the current
/// Allow entry with the exact Account and tuple bound to the saved scope.
fn NativeSettledModelCompletion::allows_initial_account(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Bool {
  self.saved.allows_initial_account(account, at)
}

///|
fn NativeCompletedModelScope::allows_initial_account(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Bool {
  let scope = self.input.scope
  native_original_model_allow_current(
    @publication.model_invocation_scope_boundary(scope),
    @publication.model_invocation_scope_valid_until(scope),
    account,
    at,
  )
}

///|
fn native_original_model_allow_current(
  boundary : @publication.ModelInvocationBoundary,
  valid_until : String,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Bool {
  account.configuration_cid() == boundary.configuration_cid &&
  account.account_id() == boundary.account_id &&
  @values.timestamp_epoch_milliseconds(at) is Some(now) &&
  @values.timestamp_epoch_milliseconds(valid_until) is Some(until) &&
  now < until &&
  @authorization.evaluate_account(account, {
    principal: boundary.principal,
    connection: boundary.connection,
    resource: boundary.resource,
    operation: "infer",
  })
  is Allow(entry) &&
  entry == boundary.entry_id
}

///|
fn NativeClientRunRecord::initial_compute_started(self : Self) -> Bool {
  self.initial_compute_claimed() && !self.cancellation_requested()
}

///|
/// A started Effect can lend its settled Model evidence without a checkpoint.
/// Keep this proof separate from the unobserved Compute start, which cannot
/// recover or advance Effect work.
fn NativeClientRunRecord::initial_model_completion_claimed(self : Self) -> Bool {
  self.dispatch_reserved &&
  self.physical_start_claimed &&
  self.checkpoint is None &&
  (self.task_materials_cid is Some(_)) !=
  (self.effect_material_originals is Some(_))
}

///|
fn NativeClientRunRecord::has_unpublished_initial_model(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  definition_cid : String,
) -> Bool {
  submitted.run_state_original is None &&
  self.initial_model_completion_claimed() &&
  submitted.owns_model_run(self) &&
  @publication.publication_contract_identity(self.definition) == definition_cid
}

///|
fn NativeLocalJournalCapture::original_model_writer_parked(
  self : Self,
  run : NativeClientRunRecord,
  definition_cid : String,
) -> Bool {
  // A parked producer owns the Work even while its Store can admit a Read.
  self.original_resources is Some(resources) &&
  @publication.run_definition_namespace(run.definition) is Some(namespace_id) &&
  resources.waiting_model_controls.contains({
    namespace_id,
    scope: @host.client_request_authority_scope_cid(run.request),
    definition_cid,
  })
}

///|
/// Reobserve the selected original only after acknowledged Model completion.
/// The reader observes the same Run through its own current authorization.
pub fn[T, Issue] reobserve_after_model_completion(
  first : Result[T, Issue],
  completed : Result[Bool, Issue],
  read : () -> Result[T, Issue],
) -> Result[T, Issue] {
  match completed {
    Ok(true) => read()
    Ok(false) => first
    Err(issue) => Err(issue)
  }
}

///|
pub(all) enum NativeObservedModelWrite {
  LocalSubmission
  ConfiguredSubmission(NativeLocalConfiguredHttpsWrite)
}

///|
pub(all) enum NativeObservedModelResolution {
  ObserveSavedModel
  ResolveSavedModel(
    NativeClientSubmittedRunAdmission,
    @host.ClientSubmittedIntent,
  )
}

///|
/// Classify the observed Run within the current Read. The writer must still
/// hold exclusive Store custody and confirm the saved settlement census.
pub fn NativeLocalJournalCapture::observed_model_resolution_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  selected : NativeClientOriginalRunSelection,
  write : NativeObservedModelWrite,
) -> Result[NativeObservedModelResolution, NativeLocalAdoptionIssue] {
  guard authority.current_in_original_run_read(self) &&
    selected.scope == authority.scope else {
    return Err(Journal(AuthorizationDenied))
  }
  let definition_cid = @publication.publication_contract_identity(
    selected.definition,
  )
  self
  .with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      match
        queries.physical_header(
          @host.ReadKey({
            namespace_name: "client_model_call_scopes",
            key: definition_cid,
          }),
        ) {
        Ok(None) => return Ok(ObserveSavedModel)
        Err(issue) => return Err(Journal(Physical(issue)))
        Ok(Some(_)) => ()
      }
      host.journal
      .read_selected_saved_run_locked(host.epoch, selected, reads)
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .bind(pair => {
        let (submitted, run) = pair
        guard run.has_unpublished_initial_model(submitted, definition_cid) &&
          submitted.run_admission is Some(admission) else {
          return Ok(ObserveSavedModel)
        }
        guard authority.current_in_original_run_read(self) else {
          return Err(Journal(AuthorizationDenied))
        }
        if self.original_model_writer_parked(run, definition_cid) {
          return Ok(ObserveSavedModel)
        }
        Ok(ResolveSavedModel(admission, submitted.intent))
      })
    })
  })
  .map(selection => {
    guard selection is ResolveSavedModel(_, _) else { return selection }
    let permitted = match write {
      LocalSubmission =>
        self.local_submission_current_in_original_read(
          authority.principal,
          authority.connection,
          authority.scope,
        )
      ConfiguredSubmission(grant) =>
        grant.current(
          self,
          authority.principal,
          authority.connection,
          authority.scope,
        )
    }
    if permitted {
      selection
    } else {
      ObserveSavedModel
    }
  })
}

///|
fn NativeLocalJournalCapture::has_saved_initial_model_materials(
  self : Self,
  snapshot : @host.ClientSavedSubmissionSnapshot,
) -> Result[Bool, NativeClientRunJournalIssue] {
  let (fund_read, _) = self.original_model_resume_read_funding()
  snapshot
  .has_model_original((_, bytes, nodes, depth) => {
    fund_read(bytes, nodes, depth) is Ok(_)
  })
  .map_err(issue => {
    match issue {
      @host.MaterialsConstructionRefused(_) => CapacityExceeded
      _ => CustodyLost
    }
  })
}

///|
/// Select a possible completion before opening the exclusive Store. A
/// terminal or unretained Run takes the ordinary accepted-reply path.
pub fn NativeLocalJournalCapture::has_initial_model_recovery_in_original_read(
  self : Self,
  admitted : NativeClientSubmittedRunAdmission,
  reference : NativeClientSubmissionReference,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      host.journal
      .retained_submission_with_run(reference, reads=Some(reads))
      .bind(original => {
        guard original is Some((submitted, Some(run))) &&
          run.has_unpublished_initial_model(
            submitted,
            admitted.run_definition_cid,
          ) &&
          !run.cancellation_requested() &&
          !self.original_model_writer_parked(run, admitted.run_definition_cid) else {
          return Ok(false)
        }
        queries
        .physical_header(
          @host.ReadKey({
            namespace_name: "client_model_call_scopes",
            key: admitted.run_definition_cid,
          }),
        )
        .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
        .bind(value => {
          if value is Some(_) {
            return Ok(true)
          }
          if run.effect_material_originals is Some(_) {
            return Ok(false)
          }
          read_initial_model_run_scope(admitted.run_definition_cid, reads).bind(scope => {
              if scope is Some(_) {
                return Ok(true)
              }
              host.journal
              .read_saved_submission_snapshot(reference, Some(reads), Ref(None))
              .bind(snapshot => {
                match snapshot {
                  Some(original) =>
                    self.has_saved_initial_model_materials(original)
                  None => Ok(false)
                }
              })
            },
          )
        })
      })
      .map_err(issue => Journal(issue))
    })
  })
}

///|
/// An empty scope has no first settlement to authenticate. A read-only
/// observer can use the original empty-completion record instead.
fn require_model_recovery_anchor(
  inventory : NativeModelRecoveryInventory,
  receipt : @host.ClientModelCapturedInputReceipt,
  scope_cid : String,
  allow_empty : Bool,
  read : (String, String, Int64) -> Result[
    @sqlite.NativeJournalValue,
    @sqlite.NativeSqliteIssue,
  ],
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match inventory.slots.get(0) {
    Some(Settled(_)) => Ok(())
    None if allow_empty &&
      inventory.inventory.slots == 0 &&
      inventory.is_complete() =>
      require_empty_model_scope_completion(receipt, scope_cid, read, fund)
    _ => Err(CustodyLost)
  }
}

///|
fn[InstalledInput] NativeLocalJournalCapture::read_settled_model_completion(
  self : Self,
  admitted : NativeClientSubmittedRunAdmission,
  reference : NativeClientSubmissionReference,
  request : NativeOriginalModelResumeRequest[InstalledInput],
  settled_only~ : Bool,
) -> Result[NativeInitialModelRecovery?, NativeLocalAdoptionIssue] {
  let (principal, connection) = request.subjects
  let identity = admitted.request
  let scope = @host.client_request_authority_scope_cid(identity)
  guard request.operation.sqlite_original() is Ok(original) &&
    request.store.matches_original_operation(original) else {
    return Err(Journal(ForeignRun))
  }
  guard request.store.owns_exclusive_advisory_writer() else { return Ok(None) }
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(material) => material
      Err(issue) => return Err(issue)
    }
    let current = () => {
      self.original_run_operation_allowed(
        host, material, principal, connection, scope, "read",
      )
      is Ok(true)
    }
    let operations = queries.operation_access()
    let reads = operations.reads
    queries.with_original_journal_snapshot(reads, () => {
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let (fund_read, fund_task) = self.original_model_resume_read_funding()
      let fund = (bytes, nodes, depth) => {
        fund_read(bytes, nodes, depth) is Ok(_)
      }
      let original_run = Ref(None)
      let selected = host.journal
        .read_saved_submission_snapshot(reference, Some(reads), original_run)
        .bind(retained => {
          guard retained is Some(snapshot) &&
            original_run.val is Some(run) &&
            @host.client_request_identity_relation(run.request, identity)
            is @host.SameRequest else {
            return Err(CustodyLost)
          }
          let effect = run.effect_material_originals
          guard @host.client_saved_submission_record(snapshot).run_state_original
            is None &&
            run.initial_model_completion_claimed() &&
            (settled_only || !run.cancellation_requested()) &&
            run.local_run_policy_originals is Some(retention_wire) &&
            run.publication_policy_originals is Some(result_policy_wire) &&
            run.publication_binding is Some(binding) &&
            @publication.publication_contract_identity(run.definition) ==
            admitted.run_definition_cid &&
            @publication.run_definition_namespace(run.definition) ==
            Some(request.namespace_id) &&
            @publication.run_definition_run_id(run.definition) is Ok(run_id) else {
            return Ok(None)
          }
          let definition_cid = admitted.run_definition_cid
          let store_authority = match
            prepare_saved_model_store_binding(
              request.store,
              request.namespace_id,
              reads,
              queries.original.read,
            ) {
            Ok((actual, store_authority)) if actual == binding =>
              store_authority
            Ok(_) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          let recover_without_settlement = () => {
            initial_model_entry_without_input(
              definition_cid,
              queries,
              reads,
              self.max_snapshot_bytes,
              () => self.has_saved_initial_model_materials(snapshot),
            ).map(found => {
              if found && current() {
                Some(ReconciliationRequired(run))
              } else {
                None
              }
            })
          }
          let (_, locations) = match
            read_native_model_captured_input_scope_index(
              reads.read_bounded,
              definition_cid,
              fund_read,
            ) {
            Ok(Some(value)) => value
            Ok(None) if settled_only || effect is Some(_) => return Ok(None)
            Ok(None) => return recover_without_settlement()
            Err(issue) => return Err(issue)
          }
          let saved = @host.read_client_settled_model_preparation(
            snapshot,
            effect,
            result_policy_wire,
            retention_wire,
            (table, key) => {
              guard current() else {
                return Err(NativeClientRunJournalIssue::AuthorizationDenied)
              }
              client_journal_read(host.database, table, key, reads=Some(reads))
            },
            NativeClientRunJournalIssue::CustodyLost,
            fund_task,
          )
          guard saved is Ok(Some(preparation)) else {
            return saved.map(_ => None)
          }
          let submitted = match
            host.journal.restore_saved_submission_snapshot(
              snapshot,
              Some(run),
              Some(reads),
            ) {
            Ok(value) if value.owns_model_run(run) => value
            _ => return Err(CustodyLost)
          }
          let key = match self.read_saved_model_evidence_key(host, reads) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          let cancelling = run.cancellation_requested()
          if cancelling {
            guard locations.length() == 1 &&
              run.cancellation_head is Some(head) &&
              head.observed_revision == run.revision else {
              return Ok(None)
            }
            match
              host.journal.confirmed_save_cancellation(
                run,
                request.namespace_id,
                reads,
              ) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          let scopes : Array[NativeCompletedModelScope] = Array(
            capacity=locations.length(),
          )
          let mut preflight_input = None
          let mut retained = 0L
          let mut overrun = None
          let at = (request.clock)()
          for location in locations {
            let receipt = @host.client_model_captured_input_receipt_from_cid(
              run_id,
              definition_cid,
              location.input_cid,
            )
            let captured = with_saved_model_read(
              request.store,
              operations.publication_read,
              read => {
                read
                .read_model_captured_input(receipt, self.crypto, key, bytes => {
                  fund_task(retained + bytes) is Ok(_)
                })
                .map_err(issue => PublicationObservation(issue))
                .bind(bytes => {
                  guard fund(bytes.length(), bytes.length().min(100000), 64) else {
                    return Err(CapacityExceeded)
                  }
                  retained += bytes.length().to_int64()
                  @host.read_client_retained_model_input(
                    bytes,
                    location.scope_cid,
                    receipt,
                    current,
                  ).map_err(_ => CustodyLost)
                })
              },
            )
            let input = match captured {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let inventory = match
              inspect_native_model_recovery_inventory(
                input.scope,
                None,
                queries,
                operations,
                self.max_snapshot_bytes,
                fund,
              ) {
              Err(issue) => return Err(issue)
              Ok(VerifiedInventory(value)) => value
              Ok(UnresolvedSurplus) => {
                if settled_only || !current() {
                  return Err(CustodyLost)
                }
                if effect is Some(_) {
                  return Ok(None)
                }
                return host.journal
                  .recheck_model_run_cut(identity, reads)
                  .map(_ => Some(ReconciliationRequired(run)))
              }
            }
            let unsettled_preflight = input.has_evaluation_original &&
              inventory.is_unsettled_preflight()
            if effect is Some(_) && !inventory.is_complete() {
              return Ok(None)
            }
            if settled_only &&
              !inventory.can_check_observed_recovery_anchor(
                cancelling~,
                unsettled_preflight~,
              ) {
              return Ok(None)
            }
            // An optional locator may precede slot zero's settlement. Under
            // the original census, that scope is still an unentered or
            // unanswered successor, not a recovered response.
            if !cancelling && unsettled_preflight {
              guard preflight_input is None else { return Err(CustodyLost) }
              preflight_input = Some(input)
              continue
            }
            match
              require_model_recovery_anchor(
                inventory,
                input.receipt,
                location.scope_cid,
                settled_only && !cancelling && input.rows.is_empty(),
                reads.read_bounded,
                fund,
              ) {
              Ok(_) if current() => ()
              Ok(_) => return Err(CustodyLost)
              Err(issue) => return Err(issue)
            }
            let mut provider_failure = None
            let mut overrun_slot = None
            for slot, observed in inventory.slots {
              guard observed is Settled(attempt) else { continue }
              if !attempt.has_ordinal {
                return Err(CustodyLost)
              }
              let selection = ResumeSettlement({
                claim: None,
                scope: input.scope,
                slot,
                attempt,
                require_raw: cancelling,
                at,
              })
              match
                read_native_model_settlement_in_snapshot(
                  run,
                  binding,
                  store_authority,
                  selection,
                  self.max_snapshot_bytes,
                  reads,
                  cancelled=run.cancellation_head,
                ) {
                Err(issue) => return Err(issue)
                Ok(original) if original.success is None || cancelling =>
                  // Authenticate the retained HTTP response, including EOF, before
                  // considering a contract overrun a stop for the entire group.
                  match
                    self.read_selected_model_response_locked(
                      host,
                      run,
                      request.store,
                      store_authority,
                      input.scope,
                      slot,
                      original,
                      queries,
                      current,
                    ) {
                    Ok(response) => {
                      response.release()
                      match response.failure {
                        Some(UsageOverrun(proof)) => {
                          guard overrun is None else { return Err(CustodyLost) }
                          overrun_slot = Some(slot)
                          overrun = Some(proof)
                        }
                        Some(ProviderResponse(proof)) =>
                          // The original plan decides whether this slot stops
                          // dispatch. Outcomes may contain many failed slots.
                          if provider_failure is None {
                            provider_failure = Some(proof)
                          }
                        None if cancelling && original.success is Some(_) => ()
                        None => return Err(CustodyLost)
                      }
                    }
                    Err(issue) => return Err(issue)
                  }
                Ok(_) => ()
              }
            }
            if cancelling && !inventory.stopped_overrun_prefix(overrun_slot) {
              return Ok(None)
            }
            scopes.push({
              input,
              inventory,
              provider_failure,
              previous_approval: None,
            })
          }
          // The index is ordered by CID, not by task.
          scopes.sort_by((a, b) => {
            @publication.model_invocation_scope_boundary(a.input.scope).task_index.compare(
              @publication.model_invocation_scope_boundary(b.input.scope).task_index,
            )
          })
          guard scopes.pop() is Some(saved) else {
            guard preflight_input is Some(_) else { return Err(CustodyLost) }
            if settled_only {
              return Ok(None)
            }
            return recover_without_settlement()
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          if scopes.any(s => !s.inventory.is_complete()) ||
            (!scopes.is_empty() && saved.inventory.inventory.unresolved) {
            if settled_only {
              return Ok(None)
            }
            return host.journal
              .recheck_model_run_cut(identity, reads)
              .map(_ => Some(ReconciliationRequired(run)))
          }
          let decisions = if settled_only {
            ObserveExistingDecisions
          } else {
            guard @host.client_run_execution_attempt_after_revision(
                run.revision,
              )
              is Some(attempt) else {
              return Err(CustodyLost)
            }
            RecordRecoveryDecisions(attempt)
          }
          let completion : NativeSettledModelCompletion = {
            request: identity,
            definition_cid,
            revision: run.revision,
            decisions,
            continuation: ReplayRecordedModel,
            binding,
            saved,
            preceding: scopes,
            preflight_input,
            overrun,
            submitted,
          }
          if cancelling || effect is Some(_) {
            let account = match request.account_source {
              LocalModelAccount =>
                @host.client_local_adopted_current_account(
                  material,
                  host.database,
                ).to_option()
              SubmittedHttpsModelAccount(write) =>
                write.authority.configured_https_write_account()
              _ => None
            }
            guard account is Some(account) &&
              completion.allows_initial_account(account, at) else {
              if effect is Some(_) && !cancelling {
                return Err(AuthorizationDenied)
              }
              return Ok(None)
            }
          }
          host.journal
          .recheck_model_run_cut(identity, reads)
          .map(_ => {
            Some(
              WithCapturedInput(preparation, completion, run.cancellation_head),
            )
          })
        })
      selected.map_err(issue => Journal(issue))
    })
  })
}

///|
/// Prove that the selected Run entered Model Work in this same Store.
fn initial_model_entry_without_input(
  definition_cid : String,
  queries : NativeLocalJournalReadQueries,
  reads : NativeClientJournalReadAccess,
  maximum : Int64,
  has_materials : () -> Result[Bool, NativeClientRunJournalIssue],
) -> Result[Bool, NativeClientRunJournalIssue] {
  let scope = match read_initial_model_run_scope(definition_cid, reads) {
    Ok(Some(scope)) => scope
    // The original owner already committed the physical start. If it
    // disappeared before recording its first Entry, the admitted Model
    // material identifies the same Run. It never permits another send.
    Ok(None) => return has_materials()
    Err(issue) => return Err(issue)
  }
  let key = @model.model_call_entry_journal_scope_ordinal_key(scope, 0)
  match
    (reads.read_bounded)(
      key.namespace_name,
      key.key,
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    ) {
    Ok(ordinal) => {
      guard @model.read_model_call_recovery_ordinal(
          ordinal.revision,
          ordinal.body,
        )
        is Ok(attempt) else {
        return Err(CustodyLost)
      }
      read_native_model_recovery_slot(
        attempt,
        maximum,
        point => queries.physical_header(@host.ReadKey(point)),
        ordinal=Some(() => Ok(Some(ordinal))),
      ).bind(value => {
        guard value.0 is Pending(_) || value.0 is Settled(_) else {
          return Err(CustodyLost)
        }
        Ok(true)
      })
    }
    Err(@sqlite.NotFound) => Err(CustodyLost)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Never use restored uncertainty to close a newly outstanding call.
fn NativeModelRecoveryInventory::preserves_pending_entries(
  self : Self,
  current : Self,
) -> Bool {
  guard self.inventory.unresolved &&
    current.inventory.unresolved &&
    self.slots.length() == current.slots.length() else {
    return false
  }
  for slot, previous in self.slots {
    match (previous, current.slots[slot]) {
      (Pending(a), Pending(b)) | (Settled(a), Settled(b)) if a.cid == b.cid &&
        a.has_ordinal == b.has_ordinal => ()
      (Untouched, Untouched)
      | (Untouched, Settled({ has_ordinal: true, .. })) => ()
      _ => return false
    }
  }
  true
}

///|
/// A stopped Core is not proof that an earlier process stopped its transport.
fn NativeClientMockModelWork::restored_model_unknown(
  self : Self,
) -> NativeModelWorkResumption? {
  guard self.resumption is Some(resumed) &&
    resumed.pending_scope() is Some(original) &&
    resumed.inventory() is Some(prefix) &&
    prefix.inventory.unresolved &&
    self.scope is Some(scope) &&
    @publication.model_invocation_scope_cid(scope) ==
    @publication.model_invocation_scope_cid(original) &&
    self.active is Some(active) &&
    @infer.execution_stopped(active) else {
    return None
  }
  if resumed.mode is DirectSuccessor(_, _) {
    guard prefix.is_uncaptured_successor() &&
      self.restored_model_entries == 0 &&
      self.entry is None &&
      @infer.stopped_attempt_count(active) == Some(0) &&
      !@infer.unknown_calls(active) else {
      return None
    }
  } else if self.restored_model_entries != prefix.inventory.entered_slots ||
    !@infer.unknown_calls(active) {
    return None
  }
  Some(resumed)
}

///|
fn NativeClientMockModelWork::retain_restored_model_unknown(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  guard self.restored_model_unknown() is Some(resumed) &&
    self.provider_role is PortableHttp(http) &&
    physical_equal(http.store, publisher.store) &&
    physical_equal(publisher.definition, self.definition) &&
    @host.client_request_identity_relation(
      publisher.request,
      resumed.owner.request(),
    )
    is @host.SameRequest else {
    return Err(CustodyLost)
  }
  let capture = self.capture
  match resumed.owner {
    SettledOwner(original) => {
      guard resumed.pending_scope() is Some(scope) &&
        resumed.inventory() is Some(prefix) else {
        return Err(CustodyLost)
      }
      let (fund, _) = capture.original_model_resume_read_funding()
      resumed.owner
      .with_recorded_model_run(
        capture,
        self.principal,
        resumed.connection,
        self.current_time,
        (_, queries, current, _) => {
          read_native_model_recovery_inventory(
            scope,
            None,
            queries,
            queries.operation_access(),
            capture.max_snapshot_bytes,
            (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
          ).bind(inventory => {
            guard prefix.preserves_pending_entries(inventory) && current() else {
              return Err(CustodyLost)
            }
            Ok(())
          })
        },
      )
      .bind(_ => {
        capture.retain_initial_model_terminal(
          publisher,
          reference,
          original.request,
          original.definition_cid,
          original.revision,
          (self.current_time)(),
        )
      })
    }
    CheckpointOwner(claim) =>
      capture
      .record_recovered_model_stop(
        claim,
        self.principal,
        resumed.connection,
        self.namespace_id,
        http.store,
        self.compiled,
        self.current_time,
        restored=Some(claim.original.inventory),
      )
      .bind(result => {
        guard result is StoppedOriginalModel(wire) &&
          @values.timestamp_epoch_milliseconds((self.current_time)())
          is Some(now) else {
          return Err(CustodyLost)
        }
        capture.with_current_adoption_material_in_original_read((
          host,
          _,
          operations,
        ) => {
          match
            host.lookup_submitted_run_state_with_operations(
              capture.crypto,
              self.principal,
              resumed.connection,
              reference,
              self.request,
              now.to_double(),
              operations~,
              capture=Some(capture),
              expected_checkpoint_state=Some(wire),
            ) {
            Ok(saved) => Ok(saved)
            Err(Journal(issue)) => Err(Journal(issue))
            _ => Err(CustodyLost)
          }
        })
      })
  }
}

///|
fn NativeLocalJournalCapture::retain_initial_model_terminal(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  identity : @host.ClientRequestIdentity,
  definition_cid : String,
  revision : Int64,
  observed_at : String,
  failure~ : @publication.BoundModelHttpFailure? = None,
  names~ : Array[String] = [],
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  self
  .retain_original_work_failure_in_original_read(
    FirstValuesStart({
      journal: publisher.authority.host.journal,
      request: identity,
      definition_cid,
      origin: ObservedModelTerminal,
      target_reads: None,
      observed_revision: revision,
    }),
    publisher,
    reference,
    names,
    observed_at,
    model_failure=failure,
    outcome=if failure is Some(_) {
      ConfirmedWorkFailure
    } else {
      ExternalOutcomeUnconfirmed
    },
    returned_models=None,
    returned_source_credentials=[],
  )
  .bind(require_retained_work_failure)
}

///|
pub enum NativeModelCompletionOwner {
  CheckpointOwner(NativeClaimedModelResume)
  SettledOwner(NativeSettledModelCompletion)
}

///|
fn NativeModelCompletionOwner::request(
  self : Self,
) -> @host.ClientRequestIdentity {
  match self {
    CheckpointOwner(claim) => claim.original.request
    SettledOwner(settled) => settled.request
  }
}

///|
fn NativeModelCompletionOwner::definition_cid(self : Self) -> String {
  match self {
    CheckpointOwner(claim) => claim.selected.run_definition_cid()
    SettledOwner(settled) => settled.definition_cid
  }
}

///|
fn NativeModelCompletionOwner::permits_source_entry(self : Self) -> Bool {
  match self {
    CheckpointOwner(claim) => claim.permits_entry
    SettledOwner(settled) => settled.continuation is ResumeFileModel(_)
  }
}

///|
fn NativeModelCompletionOwner::checkpoint_claim(
  self : Self,
) -> NativeClaimedModelResume? {
  match self {
    CheckpointOwner(claim) => Some(claim)
    SettledOwner(_) => None
  }
}

///|
fn NativeModelCompletionOwner::owns_recorded_model_response(
  self : Self,
  run : NativeClientRunRecord,
  at : String,
) -> Bool {
  match self {
    CheckpointOwner(claim) => claim.owns_recorded_model_response(run, at)
    SettledOwner(settled) => settled.matches_run(run)
  }
}

///|
/// An acknowledged Checkpoint can continue its original Effect. A settled
/// initial owner only lends a recorded response from this exact Run cut.
fn NativeModelCompletionOwner::permits_effect_progress(
  self : Self,
  run : NativeClientRunRecord,
  at : String,
) -> Bool {
  guard !run.cancellation_requested() else { return false }
  match self {
    CheckpointOwner(claim) =>
      claim.permits_entry && claim.owns_recorded_model_response(run, at)
    SettledOwner(settled) =>
      run.effect_material_originals is Some(_) &&
      settled.saved.inventory.is_complete() &&
      settled.matches_run(run)
  }
}

///|
pub enum NativeInitialModelCompletion {
  ModelUnchanged
  ModelCancellationCommitted(NativeClientSavedRunState)
  ContinueModelWork(NativeOriginalModelResumeExecution)
  ContinueEffectModelWork
}

///|
/// Observation only replays complete results. Explicit resubmission under
/// the exclusive writer can continue the initial Allow after a settled prefix.
/// Delegated calls still require their signed continuation and lease.
pub fn[Input, Issue] NativeLocalJournalCapture::prepare_settled_model_completion_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  admitted : NativeClientSubmittedRunAdmission,
  reference : NativeClientSubmissionReference,
  request : NativeOriginalModelResumeRequest[Input],
  provider : (
    NativeOriginalModelHttpRecoveryPlan,
    Int32,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
  retain_managed : (
    @local.ClientInstalledManagedRun,
    @local.ClientLocalRequirements?,
  ) -> Unit,
  retain_work : (NativeClientMockModelWork) -> Unit,
  issue : (NativeOriginalModelResumeIssue) -> Issue,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  bind_reconciliation_publisher : (@publication.PublicationContract) -> Result[
    NativeLocalPublisherBinding,
    Issue,
  ],
  adopt_effect~ : (
    @host.ClientModelResumePreparationOriginal,
    @host.ClientEffectRunMaterials,
    NativeEffectModelResume,
  ) -> Result[Unit, Issue],
  settled_only~ : Bool = false,
  file_admission~ : ((
    NativeOriginalModelResumeRequest[Input],
    NativeWholeModelRecovery,
    (NativeLocalModelReadOwnership) -> Unit,
    (@local.ClientInstalledManagedRun) -> Unit,
  ) -> Result[@local.ClientInstalledManagedRun, Issue])? = None,
) -> Result[NativeInitialModelCompletion, Issue] {
  let registered = self.registered_model_recovery_selector(runtime)
  guard request.store_record_bytes > 0L &&
    request.store_record_bytes <= 2147483647L else {
    return Err(issue(ResumeStoreRecordLimit))
  }
  let operation = request.operation
  let store_issue = cause => issue(ResumeStore(cause))
  let mark_unsettled = fn(
    definition : @publication.PublicationContract,
    identity : @host.ClientRequestIdentity,
    revision : Int64,
  ) {
    bind_reconciliation_publisher(definition).bind(publisher => {
      self
      .retain_initial_model_terminal(
        publisher,
        reference,
        identity,
        admitted.run_definition_cid,
        revision,
        (request.clock)(),
      )
      .map_err(cause => issue(ResumeJournal(cause)))
      .map(_ => ModelUnchanged)
    })
  }
  self
  .read_settled_model_completion(admitted, reference, request, settled_only~)
  .map_err(cause => issue(ResumeJournal(cause)))
  .bind(original => {
    if original is Some(ReconciliationRequired(run)) {
      return mark_unsettled(run.definition, run.request, run.revision)
    }
    guard original is Some(WithCapturedInput(saved, settled, cancellation)) else {
      return Ok(ModelUnchanged)
    }
    if !settled.saved.inventory.is_complete() &&
      !settled.saved.inventory.has_replayable_prefix() {
      // Compare the existing failure Write against the observed first-start
      // revision. A cold Read cannot supply the producer's physical stop.
      return mark_unsettled(saved.definition, settled.request, settled.revision)
    }
    self
    .prepare_original_model_recovery_outline(
      saved,
      request.result_policy,
      () => {
        operation
        .enter_business_from_original_read()
        .map_err(store_issue)
        .bind(_ => {
          let compiled = Ok(
            prepare_native_saved_model_request(
              self,
              request.parent,
              request.input,
              settled.request,
              settled.definition_cid,
              saved,
            ),
          ) catch {
            cause => Err(issue(ResumeRequest(cause)))
          }
          operation.finish_original_business(compiled, store_issue)
        })
      },
      cause => issue(ResumePlan(cause)),
    )
    .bind(outline => {
      let graphs = outline.graphs
      let captured = settled.preceding.length() + 1
      guard captured <= graphs.length() else {
        return Err(issue(ResumeJournal(CustodyLost)))
      }
      let successor = graphs.get(captured)
      if settled.preflight_input is Some(input) {
        let boundary = @publication.model_invocation_scope_boundary(input.scope)
        guard successor is Some(next) &&
          boundary.task_index ==
          @host.client_infer_occurrence_coordinates(next.occurrence).0.to_int64() &&
          boundary.inference_barrier_cid ==
          @host.client_infer_plan_graph_barrier_cid(next) &&
          boundary.principal == request.subjects.0 else {
          return Err(issue(ResumeJournal(CustodyLost)))
        }
      }
      let mut terminal = settled.overrun
      for i in 0..<captured {
        let observed = settled.preceding.get(i).unwrap_or(settled.saved)
        let boundary = @publication.model_invocation_scope_boundary(
          observed.input.scope,
        )
        guard boundary.task_index ==
          @host.client_infer_occurrence_coordinates(graphs[i].occurrence).0.to_int64() &&
          boundary.inference_barrier_cid ==
          @host.client_infer_plan_graph_barrier_cid(graphs[i]) &&
          boundary.principal == request.subjects.0 else {
          return Err(issue(ResumeJournal(CustodyLost)))
        }
        if observed.provider_failure is Some(proof) {
          guard @host.client_infer_occurrence_fails_on_non_success(
              graphs[i].occurrence,
            )
            is Some(strict) else {
            return Err(issue(ResumeJournal(CustodyLost)))
          }
          if strict {
            guard terminal is None && i == captured - 1 else {
              return Err(issue(ResumeJournal(CustodyLost)))
            }
            terminal = Some(proof)
          }
        }
      }
      let file = @host.prepared_client_has_checked_sources(
        outline.compiled.owner,
      )
      if file && file_admission is None {
        return Ok(ModelUnchanged)
      }
      // The same File continuation can open a downstream Source or a Model
      // Entry. A terminal relation can still need a Source after its last Model.
      let continuation = if file {
        if cancellation is None &&
          settled.overrun is None &&
          settled.saved.provider_failure is None &&
          settled.saved.inventory.can_enter_file_successor(settled_only~) {
          ResumeFileModel(settled.revision)
        } else {
          ReplayRecordedModel
        }
      } else if successor is Some(_) && !settled_only {
        ResumeValuesModel
      } else {
        ReplayRecordedModel
      }
      if successor is Some(_) && continuation is ReplayRecordedModel {
        return Ok(ModelUnchanged)
      }
      if cancellation is Some(_) {
        guard settled_only &&
          graphs.length() == 1 &&
          settled.overrun is Some(_) &&
          !file else {
          return Ok(ModelUnchanged)
        }
      }
      // A crash after the first settlement COMMIT can leave a staged input
      // name. Use the same exclusive Store and committed evidence recovery
      // before allowing the next Entry, outside the snapshot transaction.
      if cancellation is Some(_) ||
        settled.saved.inventory.has_replayable_prefix() ||
        successor is Some(_) ||
        outline.materials is EffectMaterials(_) {
        let recovered = self.with_original_model_settlement_journal((
          host,
          operations,
          borrowed,
        ) => {
          guard borrowed is Some(write) &&
            request.store.owns_exclusive_advisory_writer() else {
            return Err(Journal(CustodyLost))
          }
          let reads = operations.reads
          let original = match
            read_initial_model_run_scope(settled.definition_cid, reads) {
            Ok(value) => value
            Err(cause) => return Err(Journal(cause))
          }
          guard original ==
            Some(
              @publication.model_invocation_scope_cid(
                settled.preceding.get(0).unwrap_or(settled.saved).input.scope,
              ),
            ) &&
            host.journal.retained_for_run_observation(settled.request, reads)
            is Ok(Some(record)) &&
            settled.matches_initial_cut(record) &&
            record.cancellation_head == cancellation else {
            return Err(Journal(ForeignRun))
          }
          request.store
          .recover_model_evidence_before_journal_write(write.rows, bytes => {
            self.fund_model_captured_input_store(bytes)
          })
          .map_err(cause => Journal(PublicationObservation(cause)))
        })
        if recovered is Err(cause) {
          return Err(issue(ResumeJournal(cause)))
        }
      }
      if cancellation is Some(head) {
        // The producer has released its exclusive Store. The same authenticated
        // HTTP Raw requires a quiescent transport. Neither a cancellation nor
        // an empty suffix alone permits publishing a confirmed stop.
        return bind_reconciliation_publisher(saved.definition).bind(publisher => {
          let at = (request.clock)()
          self
          .retain_cancelled_save_in_original_read(
            publisher,
            reference,
            at,
            @host.client_compiled_run_result_names(outline.compiled),
            (_, run, _) => {
              guard settled.matches_initial_cut(run) &&
                run.cancellation_head == Some(head) &&
                request.store.owns_exclusive_advisory_writer() else {
                return Err(CustodyLost)
              }
              Ok(false)
            },
            model_settled=true,
            returned_source_credentials=[],
          )
          .map_err(cause => issue(ResumeJournal(cause)))
          .map(result => {
            match result {
              ExistingStop(_) => ModelUnchanged
              CommittedStop(saved) => ModelCancellationCommitted(saved)
            }
          })
        })
      }
      if terminal is Some(proof) {
        guard !settled_only else { return Ok(ModelUnchanged) }
        if settled.saved.inventory.inventory.unresolved {
          // The overrun stops the untouched suffix, but cannot settle an
          // earlier unanswered Entry or establish its physical stop.
          guard settled.overrun is Some(_) else { return Ok(ModelUnchanged) }
          return mark_unsettled(
            saved.definition,
            settled.request,
            settled.revision,
          )
        }
        return bind_reconciliation_publisher(saved.definition).bind(publisher => {
          self
          .retain_initial_model_terminal(
            publisher,
            reference,
            settled.request,
            settled.definition_cid,
            settled.revision,
            (request.clock)(),
            failure=Some(proof),
            names=@host.client_compiled_run_result_names(outline.compiled),
          )
          .map_err(cause => issue(ResumeJournal(cause)))
          .map(_ => ModelUnchanged)
        })
      }
      if graphs.length() > 1 &&
        !settled.saved.inventory.can_resume_direct_group() {
        return mark_unsettled(
          saved.definition,
          settled.request,
          settled.revision,
        )
      }
      let configured = match
        settled.saved.inventory.select_completion_http_settings(
          successor,
          request.registrations.http,
          registered is Some(_),
          () => {
            self
            .recorded_model_http_settings_in_original_read()
            .map_err(cause => NativeClientModelHttpIssue::Original(cause))
          },
        ) {
        Ok(selection) => selection
        Err(cause) => return Err(issue(ResumeHttp(cause)))
      }
      let plan = match
        self.bind_original_model_recovery_providers(
          outline,
          configured,
          cause => issue(ResumeHttp(cause)),
          replay_occurrence=occurrence => settled.replays_occurrence(occurrence),
          registered~,
        ) {
        Ok(plan) => plan
        Err(cause) => return Err(cause)
      }
      if !settled.matches_recorded_model_providers(plan.providers.1) {
        return Err(issue(ResumeJournal(CustodyLost)))
      }
      if plan.materials is EffectMaterials(materials) &&
        !effect_model_resume_inputs_match(materials, plan.compiled) {
        return Err(issue(ResumeFileUnavailable))
      }
      settled.continuation = continuation
      let owner = SettledOwner(settled)
      let sources = if file || plan.materials is EffectMaterials(_) {
        let captures = match
          owner.read_recorded_model_sources(
            request,
            @host.prepared_client_graph(plan.compiled.owner),
          ) {
          Ok(captures) => captures
          Err(cause) =>
            return Err(
              issue(classify_recovered_file_model_resume(WholeModelFile(cause))),
            )
        }
        // An observation may only finish with the sources already acquired.
        // The same checked inventory is passed through to either receiver.
        if settled_only &&
          captures.progress
          .occurrences()
          .any(entry => entry.1 is @host.NotStarted) {
          return Ok(ModelUnchanged)
        }
        RecordedCompletionSources(captures)
      } else {
        NoCompletionSources
      }
      if plan.materials is EffectMaterials(materials) {
        guard sources is RecordedCompletionSources(captures) else {
          return Err(issue(ResumeFileUnavailable))
        }
        return self
          .prepare_original_effect_model_completion(
            runtime,
            request,
            plan,
            saved,
            SettledEffectModel(settled, captures),
            retain_work,
            issue,
          )
          .bind(model => adopt_effect(saved, materials, model))
          .map(_ => ContinueEffectModelWork)
      }
      self
      .prepare_original_model_completion_work(
        runtime,
        request,
        plan,
        saved,
        CompleteSettledModel(settled, sources),
        provider,
        retain_reads,
        retain_managed,
        retain_work,
        issue,
        model_issue,
        operation_issue,
        file_admission,
      )
      .map(execution => ContinueModelWork(execution))
    })
  })
}

///|
fn[Next] NativeModelRecoveryInventory::select_completion_http_settings(
  self : Self,
  successor : Next?,
  sending : ArrayView[LocalModelHttpInstallationSettings],
  registered : Bool,
  recorded : () -> Result[
    ArrayView[LocalModelHttpInstallationSettings],
    NativeClientModelHttpIssue,
  ],
) -> Result[
  ArrayView[LocalModelHttpInstallationSettings],
  NativeClientModelHttpIssue,
] {
  if successor is None && self.is_complete() {
    return recorded()
  }
  guard !sending.is_empty() || registered else { return Err(ForeignOriginal) }
  Ok(sending)
}

///|
/// The adopted settings hold the nonsecret Provider originals, independent
/// of which transports this receiver lends for new Entries.
fn NativeLocalJournalCapture::recorded_model_http_settings_in_original_read(
  self : Self,
) -> Result[
  ArrayView[LocalModelHttpInstallationSettings],
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((host, _, _) => {
    Ok(
      host.session.operator_settings
      .bind(selection => selection.0.model_http_installations)
      .map(settings => settings[:])
      .unwrap_or([][:]),
    )
  })
}

///|
fn NativeSettledModelCompletion::replays_occurrence(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
) -> Bool {
  let (task, _, _) = @host.client_infer_occurrence_coordinates(occurrence)
  self.replays_model_task(task)
}

///|
fn NativeSettledModelCompletion::replays_model_task(
  self : Self,
  task : Int32,
) -> Bool {
  let matches = (saved : NativeCompletedModelScope) => {
    @publication.model_invocation_scope_boundary(saved.input.scope).task_index ==
    task.to_int64()
  }
  (self.saved.inventory.is_complete() && matches(self.saved)) ||
  self.preceding.any(matches)
}

///|
fn NativeSettledModelCompletion::matches_recorded_model_providers(
  self : Self,
  providers : FixedArray[@host.ClientModelProviderSelection],
) -> Bool {
  let matches = (saved : NativeCompletedModelScope) => {
    @host.client_model_provider_replay(
      @host.client_model_provider_selection(saved.input.scope),
      providers,
    )
    is @host.ProviderUnchanged
  }
  (!self.saved.inventory.is_complete() || matches(self.saved)) &&
  self.preceding.all(matches)
}

///|
/// A later Model task uses its own bound provider and Allow decision. The
/// earlier scope only fences the original Run, Account, and expiry.
fn NativeModelWorkResumption::direct_successor(self : Self) -> Bool {
  guard (self.mode is WaitingSuccessor || self.mode is DirectSuccessor(_, _)) &&
    self.owner is SettledOwner(original) else {
    return false
  }
  match original.continuation {
    ReplayRecordedModel => false
    ResumeValuesModel => original.saved.inventory.can_resume_direct_group()
    ResumeFileModel(_) => true
  }
}

///|
// Before its first settlement a successor has no captured input. The compiled
// Work has just reconstructed the bound scope from the same Run. Accept only
// an untouched inventory or a single unanswered first Entry with its ordinal.
fn NativeClientMockModelWork::read_direct_successor(
  self : Self,
  resumed : NativeModelWorkResumption,
  scope : @publication.BoundModelInvocationScope,
) -> Result[NativeModelRecoveryInventory, NativeLocalAdoptionIssue] {
  // The successor is reconstructed by the existing task and authority gates.
  // A preflight receipt cannot replace its independently admitted scope.
  if resumed.owner is SettledOwner(original) &&
    original.preflight_input is Some(input) &&
    @publication.model_invocation_scope_boundary(input.scope).task_index ==
    @publication.model_invocation_scope_boundary(scope).task_index &&
    @publication.model_invocation_scope_cid(input.scope) !=
    @publication.model_invocation_scope_cid(scope) {
    return Err(CustodyLost)
  }
  let (fund, _) = self.capture.original_model_resume_read_funding()
  resumed.owner.with_recorded_model_run(
    self.capture,
    self.principal,
    resumed.connection,
    self.current_time,
    (_, queries, current, _) => {
      read_native_model_recovery_inventory(
        scope,
        None,
        queries,
        queries.operation_access(),
        self.capture.max_snapshot_bytes,
        (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
      ).bind(prefix => {
        guard current() && prefix.is_uncaptured_successor() else {
          return Err(CustodyLost)
        }
        Ok(prefix)
      })
    },
  )
}

///|
fn NativeModelRecoveryInventory::is_uncaptured_successor(self : Self) -> Bool {
  self.inventory.entered_slots == 0 ||
  (
    self.inventory.entered_slots == 1 &&
    self.inventory.unresolved &&
    self.slots.get(0) is Some(Pending({ has_ordinal: true, .. }))
  )
}

///|
fn NativeModelRecoveryInventory::is_unsettled_preflight(self : Self) -> Bool {
  self.inventory.slots > 0 && self.is_uncaptured_successor()
}

///|
fn restored_unknown_work(
  works : Array[NativeClientMockModelWork],
) -> NativeClientMockModelWork? {
  let mut selected = None
  for work in works {
    if work.restored_model_unknown() is Some(resumed) {
      if selected is Some(_) ||
        (works.length() > 1 && !(resumed.mode is DirectSuccessor(_, _))) {
        return None
      }
      selected = Some(work)
    }
  }
  selected
}
