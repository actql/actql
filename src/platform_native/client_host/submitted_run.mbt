///|
/// A durable acceptance fact for this original Submission, not a start permit,
/// current control revision, execution success or published Result.
struct NativeClientSubmittedRunAdmission {
  request : @host.ClientRequestIdentity
  run_definition_cid : String
  revision : Int64
}

///|
pub fn native_client_submitted_run_admission(
  record : NativeClientSubmittedIntentRecord,
) -> NativeClientSubmittedRunAdmission? {
  record.run_admission
}

///|
pub fn native_client_submitted_run_request(
  admission : NativeClientSubmittedRunAdmission,
) -> @host.ClientRequestIdentity {
  admission.request
}

///|
pub fn native_client_submitted_run_definition_cid(
  admission : NativeClientSubmittedRunAdmission,
) -> String {
  admission.run_definition_cid
}

///|
pub fn native_client_submitted_run_admission_revision(
  admission : NativeClientSubmittedRunAdmission,
) -> Int64 {
  admission.revision
}

///|
fn NativeClientRunJournal::validate_submitted_run_admission(
  self : NativeClientRunJournal,
  record : NativeClientSubmittedIntentRecord,
  reads~ : NativeClientJournalReadAccess? = None,
  runs~ : Map[String, NativeClientRunRecord]? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard record.run_admission is Some(admission) else { return Ok(()) }
  let reference = record.reference.original
  let retained = match runs {
    None => self.retained(admission.request, reads~)
    Some(originals) =>
      Ok(originals.get(@host.client_request_scope_cid(admission.request)))
  }
  match retained {
    Ok(Some(run)) => {
      if record.run_state_observation is Some(_) &&
        run.run_observation_originals is None {
        return Err(CustodyLost)
      }
      if record.run_state_original is Some(wire) {
        if run.run_observation_originals is None {
          return Err(CustodyLost)
        }
        match record.run_state_observation {
          None =>
            if @host.validate_client_historical_run_state_original(
                run.definition,
                wire,
              )
              is Err(_) {
              return Err(CustodyLost)
            }
          Some((revision, key)) => {
            guard key is Some(key) &&
              @host.admit_client_retained_run_state_original(
                run.definition,
                wire,
                revision,
                key,
                before_construction=submitted_decode_construction(
                  self.database,
                  reads,
                ),
              )
              is Ok(_) else {
              return Err(CustodyLost)
            }
          }
        }
      }
      @host.validate_client_submitted_retained_run(
        reference,
        (admission.request, admission.run_definition_cid, admission.revision),
        run.request,
        run.definition,
        run.revision,
      ).map_err(_ => CustodyLost)
    }
    Err(Physical(issue)) => Err(Physical(issue))
    _ => Err(CustodyLost)
  }
}

///|
/// Bind the original unchecked intent, its opaque ordinary preparation and the
/// existing owner-issued Run in one request-journal transaction. Admission does
/// not reserve dispatch or claim physical start. Lookup cannot call this method.
/// The caller supplies current Host authority and the original selected context;
/// no configured grants, providers or restored kernel are manufactured here.
pub fn NativeClientRunJournal::accept_submitted_run(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  self.accept_submitted_run_with_operations(
    authority,
    reference,
    preparation,
    request,
    compiled,
    definition,
    authority_scope_cid,
    current_authorization,
    now,
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::accept_submitted_run_with_operations(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  match
    self.authorize_submitted_run(
      authority,
      reference,
      request,
      authority_scope_cid,
      current_authorization,
      now,
      operations~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard preparation.preparation is Computation(prepared) else {
    return Err(UnsupportedPreparation)
  }
  match
    self.validate_prepared_run_binding(request, prepared, compiled, definition) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let observation = match
    capture_native_run_observation_originals(compiled, definition) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let plan = if native_terminal_content_omits_static_plan(prepared, compiled) {
    None
  } else {
    match
      capture_native_run_plan_original(
        prepared,
        compiled,
        definition,
        before_construction=run_metadata_construction(
          self.database,
          Some(operations.reads),
        ),
        try_explanation=operations.reads.try_metadata_construction,
      ) {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  }
  self.accept_original_submitted_run(
    authority,
    reference,
    preparation.intent_cid,
    request,
    definition,
    authority_scope_cid,
    current_authorization,
    request_observed_at=Some(now),
    run_observation_originals=Some(observation),
    run_plan_original=plan,
    operations~,
  )
}

///|
/// Admit the original Effect preparation through its existing checked owner.
/// No Effect-free compilation, second Run, dispatch reservation or mutation
/// permit is created. Both execution families commit acceptance in the same
/// original request-journal transaction and retain the same immutable fact.
pub fn NativeClientRunJournal::accept_submitted_effect_run(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  match
    self.authorize_submitted_run(
      authority,
      reference,
      request,
      authority_scope_cid,
      current_authorization,
      now,
      operations=standalone_journal_access(self.database),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard preparation.preparation is EffectComputation(prepared) else {
    return Err(UnsupportedPreparation)
  }
  let identity = @host.prepared_client_effect_identity(prepared)
  if @host.client_request_program_cid(request) !=
    identity.program_definition_cid ||
    @host.client_request_parameters_cid(request) !=
    identity.parameter_values_cid {
    return Err(ChangedIntent)
  }
  let observation = match
    @host.capture_client_effect_run_observation_originals(
      prepared, allowed, definition,
    ) {
    Ok(value) => value
    Err(@host.Compilation(EffectBinding(ForeignCompilation))) =>
      return Err(ChangedIntent)
    Err(_) => return Err(ForeignRun)
  }
  let plan = match
    capture_native_effect_run_plan_original(
      prepared, allowed, definition, observation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.accept_original_submitted_run(
    authority,
    reference,
    preparation.intent_cid,
    request,
    definition,
    authority_scope_cid,
    current_authorization,
    request_observed_at=Some(now),
    run_observation_originals=Some(observation),
    run_plan_original=Some(plan),
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::authorize_submitted_run(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, authority.database) ||
    @host.client_request_authority_scope_cid(request) != authority_scope_cid ||
    @host.client_request_caller_id(request) != reference.request_id {
    return Err(InvalidSubmission)
  }
  match
    authority.verify_epoch_with_operations(
      reference.epoch,
      authority_scope_cid,
      current_authorization,
      now,
      operations~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Epoch(issue))
  }
  Ok(())
}

///|
/// Both public family-specific callers have validated their exact opaque
/// preparation and definition. This private transaction cannot be used to
/// substitute a merely equal CID for the checked owner or retained intent.
fn NativeClientRunJournal::accept_original_submitted_run(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  intent_cid : String,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  current_authorization : Bool,
  request_observed_at~ : Double? = None,
  effect_material_originals~ : String? = None,
  effect_material_chunks~ : Array[(String, String)] = [],
  publication_policy_originals~ : String? = None,
  task_materials~ : (String, ArrayView[(String, Bytes)])? = None,
  local_run_policy_original~ : @host.ClientLocalRunPolicyOriginal? = None,
  preparation_admission~ : (
    NativeLocalPreparationClaim,
    @host.ClientCompiledRun,
  )? = None,
  run_observation_originals~ : @host.ClientRunObservationOriginals? = None,
  run_plan_original~ : NativeClientCapturedRunPlan? = None,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
  current_fence~ : (() -> Bool)? = None,
  project_source_current~ : ((String) -> Bool)? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let source_row = match source_delegation {
    None => None
    Some(original) => {
      guard current_fence is Some(_) &&
        original.mutation_for(request, definition) is Some(row) else {
        return Err(CustodyLost)
      }
      Some(row)
    }
  }
  if task_materials is Some(_) &&
    (
      publication_policy_originals is None ||
      effect_material_originals is Some(_)
    ) {
    return Err(CustodyLost)
  }
  if publication_policy_originals is Some(wire) {
    if current_fence is None {
      return Err(AuthorizationDenied)
    }
    if read_run_policy_originals(wire) is Err(_) {
      return Err(CustodyLost)
    }
  }
  if run_plan_original is Some(_) && run_observation_originals is None {
    return Err(ForeignRun)
  }
  if run_plan_original is Some(plan) &&
    run_observation_originals is Some(observation) &&
    (
      plan.definition_cid !=
      @publication.publication_contract_identity(definition) ||
      plan.prepared !=
      @publication.run_evidence_value_json(observation.prepared()) ||
      plan.authorization !=
      @publication.run_evidence_value_json(observation.authorization())
    ) {
    return Err(ForeignRun)
  }
  let stored_observation = match run_observation_originals {
    None => None
    Some(value) => {
      let original = match run_plan_original {
        Some(captured) =>
          captured_native_run_stored_observation(
            captured,
            value,
            definition,
            @host.client_request_program_cid(request),
            before_construction=run_metadata_construction(self.database, reads),
          )
        None => {
          let wire = match
            native_run_observation_originals_wire(
              value,
              before_construction=run_metadata_construction(
                self.database,
                reads,
              ),
            ) {
            Ok(wire) => wire
            Err(issue) => return Err(issue)
          }
          read_native_stored_run_observation(
            wire,
            definition,
            Some(@host.client_request_program_cid(request)),
            before_construction=run_metadata_construction(self.database, reads),
          ).map_err(_ => ForeignRun)
        }
      }
      match original {
        Ok(original) => Some(original)
        Err(issue) => return Err(issue)
      }
    }
  }
  let observation_wire = stored_observation.map(original => original.wire)
  let (local_run_policy_originals, project_source_selection) = match
    local_run_policy_original {
    None => (None, None)
    Some(original) => {
      if current_fence is None {
        return Err(AuthorizationDenied)
      }
      let bytes = @host.client_local_run_policy_original_body(original)
      guard @host.client_local_run_policy_original_source_selection(
          original, request, definition,
        )
        is Ok(selection) else {
        return Err(ForeignRun)
      }
      let wire = @utf8.decode(bytes) catch { _ => return Err(Encoding) }
      (Some(wire), selection)
    }
  }
  let inserted = self.accepted_observer.map(_ => Ref(false))
  let accepted = self.transaction_with_reads(
    () => {
      if current_fence is Some(current) && !current() {
        return Err(AuthorizationDenied)
      }
      match
        self.verify_submission_locked(
          authority,
          reference,
          authority_scope_cid,
          current_authorization,
          reads~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      match
        client_journal_issuance_anchor(
          self.database,
          "client_submitted_intent_custody",
          self.max_records,
          reads~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let original = match self.retained_submission(reference, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      if @host.client_submitted_intent_cid(original.intent) != intent_cid {
        return Err(ChangedIntent)
      }
      if original.run_admission is None && local_run_policy_originals is None {
        match
          read_client_journal_value(
            self.database,
            "client_local_installation_originals",
            local_policy_upgrade_key,
            reads,
          ) {
          Ok(_) => return Err(CustodyLost)
          Err(@sqlite.NotFound) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      match (original.preparation_checkpoint, preparation_admission) {
        (None, None) if original.preparation_checkpoint_cid is None => ()
        (Some(selected), Some((claim, _))) if selected == claim.lease.record &&
          selected.request == request &&
          original.run_admission is None &&
          original.preparation_checkpoint_cid ==
          Some(selected.artifact.checkpoint_cid) &&
          local_run_policy_original is Some(_) &&
          current_fence is Some(_) &&
          effect_material_originals is None &&
          !original.cancelled_before_admission => ()
        _ => return Err(Checkpoint(NeedsOriginalContinuation))
      }
      let before = if original.preparation_checkpoint_cid is Some(_) {
        "held"
      } else if original.run_admission is Some(_) {
        "ready"
      } else if original.preparation_problem is Some(_) {
        "preparation_failed"
      } else {
        "preparing"
      }
      if !@host.client_submitted_intent_transition(before, "ready") {
        return Err(CustodyLost)
      }
      if original.run_admission is None {
        if project_source_selection is Some(cid) &&
          !(project_source_current is Some(current) && current(cid)) {
          return Err(CustodyLost)
        }
        match
          @host.observe_client_request_cancellation(
            request,
            definition,
            reference.original,
            original.intent,
            (namespace_name, key, max_body_bytes) => {
              self.read_bounded_journal_point(
                { key: { namespace_name, key, }, max_body_bytes, },
                reads,
              )
            },
            CustodyLost,
          ) {
          Ok(false) => ()
          Ok(true) => return Err(RequestCancelled)
          Err(issue) => return Err(issue)
        }
      }
      // An original packet must enter with first admission, not as backfill of
      // an accepted or merely pre-existing Run after custody was lost.
      if (
          effect_material_originals is Some(_) ||
          publication_policy_originals is Some(_) ||
          local_run_policy_originals is Some(_) ||
          observation_wire is Some(_)
        ) &&
        original.run_admission is None {
        match self.retained(request, reads~) {
          Ok(None) => ()
          Ok(Some(_)) =>
            return Err(
              if local_run_policy_originals is Some(_) ||
                publication_policy_originals is Some(_) ||
                observation_wire is Some(_) {
                CustodyLost
              } else {
                MissingEffectMaterialOriginal
              },
            )
          Err(issue) => return Err(issue)
        }
      }
      let first_task = if original.run_admission is None {
        task_materials
      } else {
        None
      }
      if first_task is Some((_, chunks)) {
        // Retained history goes through the Run's existing custody reader.
        // Only a first admission may write the bounded material slots.
        match
          @host.check_client_first_task_material_slots(
            @host.client_request_scope_cid(request),
            chunks,
            (table, key) => {
              match (operations.reads.read_bounded)(table, key, 0L) {
                Err(@sqlite.NotFound) => Ok(true)
                Ok(_) | Err(@sqlite.BodyTooLarge) => Ok(false)
                Err(issue) => Err(NativeClientRunJournalIssue::Physical(issue))
              }
            },
            NativeClientRunJournalIssue::CustodyLost,
          ) {
          Ok(_) => ()
          Err(@host.Observation(issue)) => return Err(issue)
          Err(_) => return Err(CustodyLost)
        }
        for (key, body) in chunks {
          match (operations.insert)("client_task_run_materials", key, body) {
            Ok(0L) => ()
            Ok(_) => return Err(CustodyLost)
            Err(issue) => return Err(Physical(issue))
          }
        }
      }
      let run = match
        self.bind_run_locked(
          request,
          definition,
          operations~,
          inserted=if original.run_admission is None { inserted } else { None },
          run_observation_originals=if original.run_admission is None {
            observation_wire
          } else {
            None
          },
          observation_original=if original.run_admission is None {
            stored_observation
          } else {
            None
          },
          task_materials_cid=first_task.map(material => material.0),
          publication_policy_originals=if first_task is Some(_) {
            publication_policy_originals
          } else {
            None
          },
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if source_row is Some(expected) {
        let table = expected.target.namespace_name
        let key = expected.target.key
        if original.run_admission is Some(_) {
          guard (operations.reads.read_bounded)(
              table,
              key,
              expected.body.length().to_int64(),
            )
            is Ok(row) &&
            row.revision == 0L &&
            row.body == expected.body else {
            return Err(CustodyLost)
          }
        } else {
          match (operations.insert)(table, key, expected.body) {
            Ok(0L) => ()
            Ok(_) => return Err(CustodyLost)
            Err(issue) => return Err(Physical(issue))
          }
        }
      }
      if original.run_admission is Some(admission) {
        if @host.client_request_identity_relation(admission.request, request) !=
          @host.SameRequest ||
          admission.run_definition_cid !=
          @publication.publication_contract_identity(definition) {
          return Err(ChangedIntent)
        }
        // Old accepted rows without originals remain accepted history, never
        // repaired by a newly supplied compilation. Status will be unavailable.
        if run.run_observation_originals is Some(saved) &&
          observation_wire is Some(candidate) &&
          saved != candidate {
          return Err(ChangedIntent)
        }
        if effect_material_originals is Some(packet) {
          match run.effect_material_originals {
            None => return Err(MissingEffectMaterialOriginal)
            Some(existing) if existing != packet =>
              return Err(ChangedEffectMaterialOriginal)
            Some(existing) =>
              match
                @host.read_client_effect_material_journal_packet(
                  existing,
                  (table, key) => {
                    client_journal_read(
                      self.database,
                      table,
                      key,
                      reads=Some(operations.reads),
                    )
                  },
                  CustodyLost,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
          }
        }
        if local_run_policy_originals is Some(packet) &&
          run.local_run_policy_originals != Some(packet) {
          return Err(CustodyLost)
        }
        if publication_policy_originals is Some(packet) &&
          run.publication_policy_originals != Some(packet) {
          // Missing accepted custody is not an unstarted Run or permission to
          // add a policy selected from the current installation after the fact.
          return Err(CustodyLost)
        }
        if task_materials is Some((cid, _)) &&
          run.task_materials_cid != Some(cid) {
          return Err(CustodyLost)
        }
        if current_fence is Some(current) && !current() {
          return Err(AuthorizationDenied)
        }
        return Ok(original)
      }
      if run_plan_original is Some({ explanation_facts: Some(body), .. }) {
        let point = @host.client_local_run_explanation_facts_point(
          @host.client_request_scope_cid(request),
        )
        match (operations.insert)(point.namespace_name, point.key, body) {
          Ok(0L) => ()
          Ok(_) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
      }
      let run = match effect_material_originals {
        None => run
        Some(packet) => {
          if current_fence is Some(current) && !current() {
            return Err(AuthorizationDenied)
          }
          for (key, body) in effect_material_chunks {
            match
              (operations.insert)(
                "client_task_run_materials",
                key,
                @utf8.encode(body),
              ) {
              Ok(0L) => ()
              Ok(_) => return Err(CustodyLost)
              Err(issue) => return Err(Physical(issue))
            }
          }
          match
            self.save_with_operations(
              { ..run, effect_material_originals: Some(packet), },
              operations~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        }
      }
      let run = match local_run_policy_originals {
        None => run
        Some(packet) => {
          if current_fence is Some(current) && !current() {
            return Err(AuthorizationDenied)
          }
          match
            self.save_with_operations(
              { ..run, local_run_policy_originals: Some(packet), },
              operations~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        }
      }
      let run = match (publication_policy_originals, first_task) {
        (Some(packet), None) => {
          if current_fence is Some(current) && !current() {
            return Err(AuthorizationDenied)
          }
          match
            self.save_with_operations(
              { ..run, publication_policy_originals: Some(packet), },
              operations~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        }
        _ => run
      }
      let run_admission : NativeClientSubmittedRunAdmission = {
        request,
        run_definition_cid: @publication.publication_contract_identity(
          definition,
        ),
        revision: run.revision,
      }
      // Only this fresh acceptance has proved the original Run did not exist.
      // Old accepted rows take the retained branch above, without initialization.
      let observation : @host.ClientFirstRunReadyObservation = if observation_wire
        is Some(_) {
        InitializeSavedObservation
      } else {
        WithoutSavedObservation
      }
      let ready = match
        @host.prepare_client_first_run_ready_mutation(
          reference.original,
          original.intent,
          (
            run_admission.request,
            run_admission.run_definition_cid,
            run_admission.revision,
          ),
          original.revision,
          observation,
          restart_cid=original.restart_cid,
          before_construction=submitted_encode_construction(
            self.database,
            operations,
          ),
        ) {
        Ok(value) => value
        Err(@host.Encoding) => return Err(Encoding)
        Err(@host.CapacityExceeded) => return Err(CapacityExceeded)
      }
      if current_fence is Some(current) && !current() {
        return Err(AuthorizationDenied)
      }
      match
        self.apply_saved_run_locators_locked(
          authority,
          reference,
          run,
          operations~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      if request_observed_at is Some(now) {
        guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
          return Err(Encoding)
        }
        let fund = submitted_encode_construction(self.database, operations).unwrap_or((
            _,
            _,
            _,
          ) => Ok(()),
        )
        let deadline = match
          @host.prepare_client_request_lookup_deadline(
            reference.original,
            request,
            run_admission.run_definition_cid,
            at,
            fund,
          ) {
          Ok(row) => row
          Err(@host.CapacityExceeded) => return Err(CapacityExceeded)
          Err(@host.Encoding) => return Err(Encoding)
        }
        match
          apply_client_journal_mutation(self.database, deadline, operations) {
          Ok(0L) => ()
          Ok(_) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
      }
      if preparation_admission is Some((claim, compiled)) {
        if self.complete_preparation_locked(
            claim, original, compiled, definition, operations,
          )
          is Err(issue) {
          return Err(issue)
        }
        if current_fence is Some(current) && !current() {
          return Err(AuthorizationDenied)
        }
      }
      self.invalidate_operation_submission()
      apply_client_journal_mutation(self.database, ready, operations)
      .map(revision => {
        ..original,
        run_admission: Some(run_admission),
        preparation_checkpoint: None,
        preparation_checkpoint_cid: None,
        run_state_observation: match observation {
          InitializeSavedObservation => Some((0L, None))
          WithoutSavedObservation => None
        },
        revision,
      })
      .map_err(issue => Physical(issue))
    },
    reads~,
  )
  if accepted is Ok(_) &&
    inserted is Some({ val: true, }) &&
    self.accepted_observer is Some(observe) &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) {
    observe(
      namespace_id,
      @host.client_request_authority_scope_cid(request),
      @publication.publication_contract_identity(definition),
      @host.client_request_caller_id(request),
    )
  }
  accepted
}
