///|
/// A prepared claim still needs the Journal owner's acknowledgement. The
/// inputs and attempt inventory have already returned their Store loan.
pub struct NativePreparedModelResume {
  priv capture : NativeLocalJournalCapture
  priv transition : @host.ClientModelResumeTransition
  priv original : NativeModelCheckpointResumeInput
  priv selected : NativeLocalCheckpointSelection
  priv lease_ms : Int64
}

///|
pub struct NativeClaimedModelResume {
  priv permits_entry : Bool
  priv lease : @host.ClientModelResumeLease
  priv original : NativeModelCheckpointResumeInput
  priv selected : NativeLocalCheckpointSelection
  priv lease_ms : Int64
  priv mut acknowledged_expiry_ms : Int64
}

///|
/// Captures copied on the original Read before the acknowledged lease.
pub fn NativeClaimedModelResume::source_captures(
  self : Self,
) -> ArrayView[Bytes] {
  self.original.source_captures[:]
}

///|
/// The same retained Source evidence travels with the accounted receiver. It
/// still needs a logical identity from that receiver before binding to Model.
pub struct NativeRecoveredEffectQuery {
  capture : @local.ClientAccountedSourceCapture
  ledger : @resources.Ledger
  task : Int32
  original : @host.ClientInferSourceOriginal
  evidence : String
  logical : String
  started : String
  completed : String
}

///|
fn NativeRecoveredEffectQuery::matches_plan(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
  slot : Int32,
) -> Bool {
  match self.original {
    Query(requirement) =>
      @local.prepared_installed_effect_managed_query_requirement(plan, slot)
      is Ok(selected) &&
      physical_equal(selected, requirement)
    Whole(original) =>
      @local.prepared_installed_effect_managed_whole_source(plan, slot)
      is Ok((selected, _, _)) &&
      physical_equal(selected, original)
  }
}

///|
/// Restore an authenticated Source holding through the original receiving
/// Request. The adopted Plan supplies the checked per-input capacities in order.
/// The caller retains each successful receipt before a later one can refuse.
fn NativeClaimedModelResume::restore_effect_queries(
  self : Self,
  listings : NativeLocalListingOrigins,
  inputs : NativeRegisteredEffectInputs,
  run : @local.ClientInstalledManagedRun,
  request : @host.ClientRequestIdentity,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  current : () -> Bool,
  retain : (NativeRecoveredEffectQuery) -> Unit,
) -> Result[Unit, @local.ClientSourceCaptureIssue] {
  let definition = saved.definition
  let run_cid = @publication.publication_contract_identity(definition)
  let bodies = self.source_captures()
  let prepared = materials.prepared
  guard self.permits_entry &&
    @host.client_request_identity_relation(self.original.request, request)
    is SameRequest &&
    self.original.input.receipt.run_definition_cid == run_cid &&
    saved.effect is Some(effect) &&
    physical_equal(effect.definition, definition) &&
    physical_equal(materials.run_definition, definition) &&
    @host.client_request_identity_relation(effect.request, request)
    is SameRequest &&
    materials.request is Some(material_request) &&
    @host.client_request_identity_relation(material_request, request)
    is SameRequest &&
    @host.client_effect_normalization_materials_cid(materials) ==
    Some(effect.materials.materials_cid) &&
    current() &&
    @local.installed_effect_managed_operation_plan(run, prepared, request)
    is Ok(plan) &&
    @local.prepared_installed_effect_source_occurrences(plan, prepared, request)
    is Ok(checked) else {
    return Err(BindingMismatch)
  }
  if bodies.is_empty() {
    return if checked is None &&
      native_effect_has_no_source_acquisitions(prepared) &&
      current() {
      Ok(())
    } else {
      Err(BindingMismatch)
    }
  }
  guard checked is Some(occurrences) &&
    @local.installed_effect_source_acquisition_ledger(run, prepared, request)
    is Ok(ledger) &&
    effect_model_capture_count_matches(
      materials,
      @host.client_direct_acquisition_occurrence_count(occurrences),
      bodies.length(),
    ) else {
    return Err(BindingMismatch)
  }
  for index in 0..<@host.client_direct_acquisition_occurrence_count(occurrences) {
    let body = bodies[index]
    let binding = run_cid + "/" + index.to_string()
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((_, _, task)) &&
      current() else {
      return Err(BindingMismatch)
    }
    let declaration = inputs.ordered
      .get(index)
      .bind(pair => pair.0.source_read_declaration())
    match
      restore_effect_source_capture(
        body, binding, task, index, declaration, run, plan, prepared, request, ledger,
        current, listings,
      ) {
      Ok(receipt) => retain(receipt)
      Err(issue) => return Err(issue)
    }
  }
  if current() {
    Ok(())
  } else {
    Err(CustodyUnavailable)
  }
}

///|
fn NativeRegisteredEffectInput::source_read_declaration(
  self : Self,
) -> @rows.RowDeclaration? {
  match self {
    DeclaredFile(file) => Some(file._retained_profile.declaration)
    SiteRows(site) => Some(site.profile.declaration)
    ResidentQuery(_) => None
  }
}

///|
/// Re-admit one authenticated Source body through its original Plan and ledger.
fn restore_effect_source_capture(
  body : Bytes,
  binding : String,
  task : Int32,
  index : Int32,
  declaration : @rows.RowDeclaration?,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  prepared : @host.PreparedClientEffectComputation,
  request : @host.ClientRequestIdentity,
  ledger : @resources.Ledger,
  current : () -> Bool,
  listings : NativeLocalListingOrigins,
) -> Result[NativeRecoveredEffectQuery, @local.ClientSourceCaptureIssue] {
  let fund = (bytes, nodes, depth) => {
    guard @local.model_recovery_snapshot_capacity(bytes, nodes, depth)
      is Some(extent) else {
      return Err(
        @local.ClientSourceCaptureIssue::RecoveryWorkFunding(
          Preparation(InvalidExtent),
        ),
      )
    }
    @local.reserve_effect_unit_publication_capacity(run, plan, request, extent).map_err(issue => {
        @local.ClientSourceCaptureIssue::RecoveryWorkFunding(issue)
      },
    )
  }
  let (saved_source, original) = if @local.prepared_installed_effect_managed_whole_source(
      plan, index,
    )
    is Ok((original, _, capacity)) {
    let snapshot = match
      @local.read_client_whole_source_snapshot(body, capacity, binding, fund) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard declaration is Some(declaration) else { return Err(BindingMismatch) }
    (
      NativeRecoveredModelFileSnapshot::WholeModelFileSnapshot(
        snapshot,
        capacity,
        Some(declaration),
      ),
      @host.Whole(original),
    )
  } else {
    let (requirement, capacity) = match
      @local.prepared_installed_effect_managed_source(plan, index) {
      Ok((_, requirement, _, capacity)) => (requirement, capacity)
      Err(_) =>
        match
          @local.installed_effect_managed_registered_query_capture(
            run, prepared, request, index,
          ) {
          Ok(pair) => pair
          Err(_) => return Err(BindingMismatch)
        }
    }
    let query = match
      read_waiting_model_query_source(
        body,
        binding,
        @planning.query_requirement_guards(requirement).max_rows,
        fund,
      ) {
      Ok(query) => query
      Err(issue) => return Err(issue)
    }
    guard @planning.query_requirement_cid(requirement) == query.requirement_cid &&
      current() else {
      return Err(BindingMismatch)
    }
    (
      NativeRecoveredModelFileSnapshot::QueryModelFileSnapshot(
        query, requirement, capacity,
      ),
      @host.Query(requirement),
    )
  }
  let (evidence, logical, started, completed) = saved_source.wires()
  saved_source
  .restore(binding, ledger, current, request, listings)
  .map(capture => {
    capture,
    ledger,
    task,
    original,
    evidence,
    logical,
    started,
    completed,
  })
}

///|
pub enum NativeModelResumeReadiness {
  NativeModelReady(NativeClaimedModelResume)
  NativeModelStopOnly(NativeClaimedModelResume)
  NativeModelNotClaimed(@host.ClientModelResumeClaim)
}

///|
pub enum NativeOriginalModelContinuation {
  RunOriginalModel(NativeClaimedModelResume)
  StoppedOriginalModel(String)
  OriginalModelNotClaimed(@host.ClientModelResumeClaim)
}

///|
/// Resolve the acknowledged claim before opening the original Model Work.
/// A recovered stop uses the existing unresolved Entry evidence. It cannot
/// imply that the old process acknowledged physical shutdown.
fn NativeLocalJournalCapture::continue_original_model_resume(
  self : Self,
  readiness : NativeModelResumeReadiness,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  compiled : @host.ClientCompiledRun,
  clock : () -> String,
) -> Result[NativeOriginalModelContinuation, NativeLocalAdoptionIssue] {
  match readiness {
    NativeModelReady(claim) => Ok(RunOriginalModel(claim))
    NativeModelNotClaimed(reason) => Ok(OriginalModelNotClaimed(reason))
    NativeModelStopOnly(claim) =>
      self.finish_recovered_model_stop(
        claim, principal, connection, namespace_id, store, compiled, clock,
      )
  }
}

///|
fn NativeLocalJournalCapture::finish_recovered_model_stop(
  self : Self,
  claim : NativeClaimedModelResume,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  compiled : @host.ClientCompiledRun,
  clock : () -> String,
) -> Result[NativeOriginalModelContinuation, NativeLocalAdoptionIssue] {
  guard !claim.permits_entry else { return Err(CustodyLost) }
  self.record_recovered_model_stop(
    claim,
    principal,
    connection,
    namespace_id,
    store,
    compiled,
    clock,
    restored=None,
  )
}

///|
fn NativeLocalJournalCapture::record_recovered_model_stop(
  self : Self,
  claim : NativeClaimedModelResume,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  compiled : @host.ClientCompiledRun,
  clock : () -> String,
  restored~ : NativeModelRecoveryInventory?,
) -> Result[NativeOriginalModelContinuation, NativeLocalAdoptionIssue] {
  let selected = claim.selected
  guard claim.permits_entry == (restored is Some(_)) &&
    @host.client_request_identity_relation(
      claim.original.request,
      selected.request(),
    )
    is @host.SameRequest &&
    selected.run_definition_cid() ==
    claim.original.input.receipt.run_definition_cid else {
    return Err(CustodyLost)
  }
  let (fund, fund_body) = self.original_model_resume_read_funding()
  let plan = self.with_model_checkpoint_original_in_original_read(
    selected,
    principal,
    connection,
    namespace_id,
    store,
    fund,
    fund_body,
    (checkpoint, queries, current, _) => {
      guard checkpoint is @host.ClosedModelReview(original) &&
        current() &&
        queries.write_host is Some(host) &&
        original.model_recovery_authority_cid(claim.original.grant, compiled)
        is Ok(authority) else {
        return Err(CustodyLost)
      }
      let operations = queries.operation_access()
      guard operations.construction is OriginalConstruction(encode) else {
        return Err(CapacityExceeded)
      }
      read_native_model_recovery_inventory(
        claim.original.input.scope,
        Some(authority),
        queries,
        operations,
        self.max_snapshot_bytes,
        (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
      ).bind(inventory => {
        if restored is Some(prefix) &&
          !prefix.preserves_pending_entries(inventory) {
          return Err(CustodyLost)
        }
        original
        .prepare_resume_stop_observation(
          claim.lease,
          clock(),
          inventory.inventory.unresolved,
          (table, key) => {
            client_journal_read(
              host.database,
              table,
              key,
              reads=Some(operations.reads),
            )
          },
          NativeClientRunJournalIssue::CustodyLost,
          encode,
          evidence=@host.RecoveredWithoutStopAcknowledgement,
        )
        .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
      })
    },
  )
  plan.bind(value => {
    guard value is Some((plan, state)) else {
      return Ok(OriginalModelNotClaimed(@host.ModelClaimNeedsObservation))
    }
    self
    .commit_original_model_resume_update(
      selected.request(),
      principal,
      connection,
      plan,
      () => {
        let at = clock()
        guard @values.timestamp_epoch_milliseconds(at) is Some(now) &&
          now < claim.acknowledged_expiry_ms &&
          (
            restored is None ||
            @checkpoint.model_invocation_grant_current(claim.original.grant, at)
          ) else {
          return Err(CustodyLost)
        }
        Ok(())
      },
    )
    .map(_ => StoppedOriginalModel(state))
  })
}

///|
/// Keep the original generation while its own Work is active. A renewed
/// lease does not change the grant or let another operation use this claim.
fn NativeClaimedModelResume::renew_if_due(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  at : String,
  clock : () -> String,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.permits_entry &&
    @values.timestamp_epoch_milliseconds(at) is Some(now) else {
    return Err(CustodyLost)
  }
  let previous_expiry = self.acknowledged_expiry_ms
  if now < self.renew_after_ms() ||
    !@checkpoint.model_invocation_grant_current(self.original.grant, at) {
    return Ok(())
  }
  let (fund, fund_body) = capture.original_model_resume_read_funding()
  capture
  .with_model_checkpoint_original_in_original_read(
    self.selected,
    principal,
    connection,
    namespace_id,
    store,
    fund,
    fund_body,
    (checkpoint, queries, current, _) => {
      guard checkpoint is @host.ClosedModelReview(original) &&
        current() &&
        queries.operation_access().construction is OriginalConstruction(encode) else {
        return Err(CustodyLost)
      }
      original
      .renew_resume(self.lease, now, self.lease_ms, encode)
      .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
    },
  )
  .bind(plan => {
    capture
    .commit_original_model_resume_update(
      self.original.request,
      principal,
      connection,
      plan,
      () => {
        let current_at = clock()
        guard @values.timestamp_epoch_milliseconds(current_at)
          is Some(current_ms) &&
          current_ms >= now &&
          current_ms < previous_expiry &&
          @checkpoint.model_invocation_grant_current(
            self.original.grant,
            current_at,
          ) else {
          return Err(CustodyLost)
        }
        Ok(())
      },
    )
    .map(_ => self.acknowledged_expiry_ms = now + self.lease_ms)
  })
}

///|
fn NativeClaimedModelResume::renew_after_ms(self : Self) -> Int64 {
  let interval = Int64::max(1L, self.lease_ms / 3L)
  self.acknowledged_expiry_ms - self.lease_ms + interval
}

///|
/// The caller can wake the same pending physical use at this time and enter
/// the original Model step again. Pending I/O stays with its existing owner.
pub fn NativeClientMockModelWork::original_model_renew_after_ms(
  self : Self,
) -> Int64? {
  if self.resumption is None &&
    self.first_start is Some(start) &&
    start.target_claim() is Some(claim) &&
    claim.entered &&
    claim.ledger_revision is None &&
    claim.replaced_wait is None {
    return Some(claim.lease.renew_after_ms())
  }
  guard self.resumption is Some(resumed) &&
    self.observation_time is Some(at) &&
    resumed.owner is CheckpointOwner(claim) &&
    @checkpoint.model_invocation_grant_current(claim.original.grant, at) else {
    return None
  }
  Some(claim.renew_after_ms())
}

///|
fn NativeLocalJournalCapture::commit_original_model_resume_update(
  self : Self,
  request : @host.ClientRequestIdentity,
  principal : String,
  connection : String,
  plan : @host.ClientJournalPhysicalWritePlan,
  check_clock : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let scope = @host.client_request_authority_scope_cid(request)
  self
  .with_current_adoption_material_in_original_read((host, material, _) => {
    Ok((host, material))
  })
  .bind(value => {
    let (host, material) = value
    match
      compare_exchange_native_journal_plan(
        write => write(self),
        plan,
        () => {
          check_clock().bind(_ => {
            match
              self.original_run_operation_allowed(
                host, material, principal, connection, scope, "read",
              ) {
              Ok(true) => Ok(())
              Ok(false) => Err(AuthorizationDenied)
              Err(Journal(issue)) => Err(issue)
              Err(Epoch(issue)) => Err(Epoch(issue))
              Err(Physical(issue)) => Err(Physical(issue))
              Err(_) => Err(CustodyLost)
            }
          })
        },
        issue => NativeLocalAdoptionIssue::Journal(issue),
        issue => Some(issue),
      ) {
      @host.Committed(_) => Ok(())
      @host.Conflict(issue)
      | @host.DefinitelyNotCommitted(issue)
      | @host.Unavailable(issue) => Err(issue)
      @host.OutcomeUnknown(_, issue) => Err(model_claim_commit_unknown(issue))
    }
  })
}

///|
/// Fund the codecs and Store reads from the original Host Read. Acquiring
/// either allowance does not borrow another Journal or Store transaction.
fn NativeLocalJournalCapture::original_model_resume_read_funding(
  self : Self,
) -> (
  (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  (Int64) -> Result[Unit, NativeClientRunJournalIssue],
) {
  (
    (bytes, nodes, depth) => {
      self
      .prepare_model_entry_construction(
        Some(bytes),
        nodes~,
        depth~,
        retain_output=true,
      )
      .map_err(_ => CapacityExceeded)
    },
    bytes => {
      if self.fund_model_captured_input_store(bytes) {
        Ok(())
      } else {
        Err(CapacityExceeded)
      }
    },
  )
}

///|
/// The installed caller attaches the already selected compiler and provider
/// originals to its own Work. The claim remains owned by the Host.
pub(all) struct NativeOriginalModelResumeSelection[Work] {
  compiled : @host.ClientCompiledRun
  installed : @checkpoint.ResumeBinding
  providers : FixedArray[@host.ClientModelProviderSelection]
  claimant : String
  work : Work
}

///|
pub enum NativeSavedModelWorkIssue {
  SavedModelResultPolicyChanged
  SavedModelGraphUnavailable
  SavedModelRequest(NativeClientRunJournalIssue)
  SavedModelBounds(@infer.Issue)
}

///|
/// Preserve the original compiler family and its retained publication owner.
pub enum NativeSavedModelMaterials {
  TaskMaterials(@host.ClientTaskRunMaterials)
  EffectMaterials(@host.ClientEffectRunMaterials)
}

///|
pub suberror NativeSavedModelCompilerIssue {
  SavedTaskRecovery(@local.ClientRequestModelRecoveryMaterialsIssue)
  SavedEffectPreparation(@local.ClientRequestPreparationIssue)
  SavedEffectMaterials(@host.ClientEffectRunMaterialsIssue)
  SavedEffectCompilation(@host.ClientCompiledRunIssue)
  SavedEffectAuthoring(@local.ClientRequestAuthoringIssue)
}

///|
pub struct NativeSavedModelWorkPreparation[Providers] {
  materials : NativeSavedModelMaterials
  authoring : @host.ClientAuthoringContextPreparation
  compiled : @host.ClientCompiledRun
  graphs : Array[@host.ClientInferPlanGraph]
  bounds : Array[@infer.Limits]
  preparation : NativeClientSubmittedPreparation
  providers : Providers
}

///|
/// Restore the compiler inputs under the installed Model's original Request.
/// The caller owns the Request loan and must return it before claiming the Run.
pub fn[Input] prepare_native_saved_model_request(
  journal : NativeLocalJournalCapture,
  owner : @local.ClientRequestPreparation[Input],
  input : Input,
  request : @host.ClientRequestIdentity,
  definition_cid : String,
  saved : @host.ClientModelResumePreparationOriginal,
) -> (
  NativeSavedModelMaterials,
  @host.ClientAuthoringContextPreparation,
  @host.ClientCompiledRun,
) raise NativeSavedModelCompilerIssue {
  if saved.effect is Some(effect) {
    return prepare_native_saved_effect_model_request(
      journal, owner, input, request, definition_cid, saved, effect,
    )
  }
  let (materials, authoring, compiled) = @local.prepare_installed_saved_model_recovery(
    owner,
    input,
    request,
    definition_cid,
    saved,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    native_local_request_compilation_manifests(),
    graph=journal.graph_snapshot_store_selected(),
  ) catch {
    issue => raise SavedTaskRecovery(issue)
  }
  (TaskMaterials(materials), authoring, compiled)
}

///|
/// Borrow the authenticated Effect packet only inside the existing recovery
/// Request. Its payload never supplies the expected Request or Run identity.
fn[Input] prepare_native_saved_effect_model_request(
  journal : NativeLocalJournalCapture,
  owner : @local.ClientRequestPreparation[Input],
  input : Input,
  request : @host.ClientRequestIdentity,
  definition_cid : String,
  saved : @host.ClientModelResumePreparationOriginal,
  effect : @host.ClientEffectResumeSubmission,
) -> (
  NativeSavedModelMaterials,
  @host.ClientAuthoringContextPreparation,
  @host.ClientCompiledRun,
) raise NativeSavedModelCompilerIssue {
  let definition = saved.definition
  let packet = effect.materials
  let policy_cid = @publication.captured_effect_dependency_body_cid(
    saved.result_policy,
  )
  let policy_wire = @publication.captured_effect_dependency_body_json(
    saved.result_policy,
  )
  guard @host.client_request_identity_relation(saved.request, request)
    is SameRequest &&
    @host.client_request_identity_relation(effect.request, request)
    is SameRequest &&
    physical_equal(effect.definition, definition) &&
    @publication.publication_contract_identity(definition) == definition_cid &&
    packet.run_definition_cid == definition_cid &&
    packet.request_scope_cid == @host.client_request_scope_cid(request) &&
    packet.intent_cid == @host.client_submitted_intent_cid(saved.intent) &&
    packet.materials_wire == saved.materials_wire &&
    effect.result_policy is Some(policy) &&
    policy.cid == policy_cid &&
    policy.wire == policy_wire else {
    raise SavedEffectPreparation(ForeignOriginal)
  }
  let effects = saved_effect_computation_limits
  let configuration = effects.program.checking.compilation
  let limits : @host.ClientValuesRunMaterialsLimits = {
    preparation: effects.program,
    sequence: @host.client_standard_values_sequence_limits(),
    max_sequence_steps: configuration.structure.steps,
    max_sequence_work: configuration.work,
    max_evidence_bytes: configuration.artifacts.bytes,
    max_evidence_nodes: configuration.artifacts.nodes,
    max_evidence_depth: configuration.artifacts.depth,
  }
  let manifests = native_local_request_compilation_manifests()
  let charge = (extent : @execution.ExecutionCapacity?) => {
    @local.reserve_request_model_recovery_construction(
      owner,
      input,
      request,
      definition,
      () => extent,
    ).map_err(issue => {
      NativeSavedModelCompilerIssue::SavedEffectPreparation(issue)
    })
  }
  let restored = match
    @local.restore_client_model_recovery_original_bodies(
      EffectMaterial,
      owner,
      input,
      request,
      definition,
      saved.materials_wire,
      policy_wire,
      () => {
        let construction_issue : Ref[NativeSavedModelCompilerIssue?] = Ref(None)
        let record = result => {
          if result is Err(issue) {
            construction_issue.val = Some(issue)
          }
          result is Ok(_)
        }
        let restored = restore_original_effect_material_packet(
          {
            request,
            definition,
            materials_wire: saved.materials_wire,
            materials_cid: packet.materials_cid,
          },
          { text_time: false, veca: false, },
          {
            rela: true,
            sga: false,
            tea: false,
            calendar: false,
            text_rank: false,
          },
          manifests,
          limits,
          effects,
          graph=journal.graph_snapshot_store_selected(),
          retained_submission_input=saved.effect_retained_input,
          before_typed_environment=inventory => {
            record(
              charge(
                @execution.preparation_representation_cost(inventory).bind(bytes => {
                  @execution.execution_capacity(bytes, bytes)
                }),
              ),
            )
          },
          before_compilation=construction => {
            let funded = @local.measure_model_recovery_compiler(
              EffectArtifact(construction),
              manifests,
              limits,
              storage => {
                charge(
                  @execution.preparation_representation_cost(storage).bind(bytes => {
                    @execution.execution_capacity(0L, bytes)
                  }),
                )
              },
              NativeSavedModelCompilerIssue::SavedEffectMaterials(
                Compilation(Encoding),
              ),
            ).bind(result => charge(Some(result.1)))
            if record(funded) {
              Ok(())
            } else {
              Err(Compilation(Encoding))
            }
          },
        )
        match construction_issue.val {
          Some(issue) => Err(issue)
          None => restored.map_err(issue => SavedEffectMaterials(issue))
        }
      },
      value => {
        @host.clear_prepared_client_effect_custody_after_cleanup(value.prepared)
      },
      issue => SavedEffectPreparation(issue),
    ) {
    Ok(value) => { ..value, run_definition: definition, }
    Err(issue) => raise issue
  }
  // No Work has taken custody until the compiler and authoring view agree.
  let handed_off = Ref(false)
  defer (if !handed_off.val {
    @host.clear_prepared_client_effect_custody_after_cleanup(restored.prepared)
  })
  let graph = @strategy.checked_effect_computation_graph(
    @host.prepared_client_effect_computation_graph(restored.prepared),
  )
  let compiled = if @strategy.graph_source_free_inputs_complete(graph) {
    @host.client_effect_allowed_infer_run_with_policy_body(
      restored.allowed,
      Some(policy_cid),
      Some(policy_wire),
      65536,
      8192,
      64,
    )
  } else {
    @host.client_effect_allowed_infer_run(restored.allowed)
  }
  let compiled = match compiled {
    Ok(value) => value
    Err(issue) => raise SavedEffectCompilation(issue)
  }
  guard @host.client_compiled_run_infer_observation_policy(compiled) ==
    Some(policy_cid) else {
    raise SavedEffectPreparation(ForeignOriginal)
  }
  match
    @local.reserve_request_model_recovery_construction(
      owner,
      input,
      request,
      definition,
      () => {
        recovered_effect_model_storage(
          restored.compilation.compiled.infers.length(),
        )
      },
    ) {
    Ok(_) => ()
    Err(issue) => raise SavedEffectPreparation(issue)
  }
  let authoring = @local.prepare_request_model_recovery_authoring_context(
    owner,
    input,
    request,
    definition,
    compiled.owner,
    compiled,
    limits.preparation,
  ) catch {
    issue => raise SavedEffectAuthoring(issue)
  }
  handed_off.val = true
  (EffectMaterials(restored), authoring, compiled)
}

///|
/// Select the original compiler inputs and saved Model graphs under the
/// adopted result policy. Installed callers supply their
/// original Request scope and Provider port, which this does not start.
pub fn[Providers, Issue] prepare_native_saved_model_work(
  saved : @host.ClientModelResumePreparationOriginal,
  selected : NativeLocalCheckpointSelection?,
  result_policy_cid : String,
  compile : () -> Result[
    (
      NativeSavedModelMaterials,
      @host.ClientAuthoringContextPreparation,
      @host.ClientCompiledRun,
    ),
    Issue,
  ],
  providers : (Array[@host.ClientInferPlanGraph]) -> Result[Providers, Issue],
  fund_bounds : (Int32) -> Bool,
  issue : (NativeSavedModelWorkIssue) -> Issue,
) -> Result[NativeSavedModelWorkPreparation[Providers], Issue] {
  compile().bind(original => {
    let (materials, authoring, compiled) = original
    let saved_policy = @publication.captured_effect_dependency_body_cid(
      saved.result_policy,
    )
    let policy = if materials is EffectMaterials(_) ||
      @host.prepared_client_has_checked_sources(compiled.owner) {
      @host.client_compiled_run_infer_observation_policy(compiled)
    } else {
      Some(result_policy_cid)
    }
    guard policy == Some(saved_policy) else {
      return Err(issue(SavedModelResultPolicyChanged))
    }
    let graphs = match materials {
      TaskMaterials(original) => original.compilation.infers
      EffectMaterials(original) => original.compilation.compiled.infers
    }
    guard !graphs.is_empty() && fund_bounds(graphs.length()) else {
      return Err(issue(SavedModelGraphUnavailable))
    }
    providers(graphs).bind(installed => {
      native_saved_model_command_preparation(saved, compiled, selected)
      .map_err(cause => issue(SavedModelRequest(cause)))
      .bind(preparation => {
        let bounds = Array(capacity=graphs.length())
        for graph in graphs {
          match @infer.prepared_composed_bounds(graph.occurrence, graph) {
            Ok(limits) => bounds.push(limits)
            Err(cause) => return Err(issue(SavedModelBounds(cause)))
          }
        }
        Ok({
          materials,
          authoring,
          compiled,
          graphs,
          bounds,
          preparation,
          providers: installed,
        })
      })
    })
  })
}

///|
pub enum NativeSavedModelProvider {
  SavedPortableModel(NativeModelHttpExecution)
  SavedPortableModelReplay(NativeModelHttpExecution)
  SavedRegisteredModel(NativeModelHttpInstallation)
  MissingRegisteredModel
}

///|
pub type NativeOriginalModelHttpRecoveryPlan = NativeSavedModelWorkPreparation[
  (
    Array[NativeSavedModelProvider],
    FixedArray[@host.ClientModelProviderSelection],
  ),
]

///|
pub struct NativeOriginalModelHttpRecovery {
  plan : NativeOriginalModelHttpRecoveryPlan
  original : @host.ClientModelResumePreparationOriginal
  approval : NativeLocalModelApproval
}

///|
/// Prepare the exact saved Work and its current provider binding before either
/// Local frontend can claim the continuation.
pub fn[Issue] NativeLocalJournalCapture::prepare_registered_model_resume_in_original_read(
  self : Self,
  saved : @host.ClientModelResumePreparationOriginal,
  selected : NativeLocalCheckpointSelection,
  result_policy_cid : String,
  registrations : NativeLocalModelRegistrations,
  claimant : String,
  approval : (
    @host.ClientModelResumePreparationOriginal,
    @host.ClientCompiledRun,
  ) -> Result[NativeLocalModelApproval, Issue],
  compile : () -> Result[
    (
      NativeSavedModelMaterials,
      @host.ClientAuthoringContextPreparation,
      @host.ClientCompiledRun,
    ),
    Issue,
  ],
  transport_issue : (NativeClientModelHttpIssue) -> Issue,
  preparation_issue : (NativeSavedModelWorkIssue) -> Issue,
  registered~ : (
    NativeLocalPackagedRuntime,
    NativeRegisteredModelRecoverySelector,
  )? = None,
) -> Result[
  NativeOriginalModelResumeSelection[NativeOriginalModelHttpRecovery],
  Issue,
] {
  // This is the dispatching path for a saved operator approval. A Mock
  // registration cannot be substituted for its original provider.
  let kind = if saved.effect is Some(_) { @local.Effect } else { @local.Pure }
  let configured = match registrations.resume_http(kind) {
    Ok(value) => value
    Err(issue) => return Err(preparation_issue(issue))
  }
  compile().bind(original => {
    let approved = match approval(saved, original.2) {
      Ok(approved) => approved
      Err(cause) => {
        if original.0 is EffectMaterials(materials) {
          @host.clear_prepared_client_effect_custody_after_cleanup(
            materials.prepared,
          )
        }
        return Err(cause)
      }
    }
    self
    .prepare_original_model_recovery_plan(
      saved,
      Some(selected),
      result_policy_cid,
      configured,
      () => Ok(original),
      transport_issue,
      preparation_issue,
      registered~,
    )
    .map(plan => {
      compiled: plan.compiled,
      installed: approved.binding,
      providers: plan.providers.1,
      claimant,
      work: { plan, original: saved, approval: approved, },
    })
  })
}

///|
fn[Issue] NativeLocalJournalCapture::prepare_original_model_recovery_plan(
  self : Self,
  saved : @host.ClientModelResumePreparationOriginal,
  selected : NativeLocalCheckpointSelection?,
  result_policy_cid : String,
  configured : ArrayView[LocalModelHttpInstallationSettings],
  compile : () -> Result[
    (
      NativeSavedModelMaterials,
      @host.ClientAuthoringContextPreparation,
      @host.ClientCompiledRun,
    ),
    Issue,
  ],
  transport_issue : (NativeClientModelHttpIssue) -> Issue,
  preparation_issue : (NativeSavedModelWorkIssue) -> Issue,
  registered~ : (
    NativeLocalPackagedRuntime,
    NativeRegisteredModelRecoverySelector,
  )? = None,
) -> Result[NativeOriginalModelHttpRecoveryPlan, Issue] {
  self
  .prepare_original_model_recovery_outline(
    saved, selected, result_policy_cid, compile, preparation_issue,
  )
  .bind(outline => {
    self.bind_original_model_recovery_providers(
      outline,
      configured,
      transport_issue,
      replay_occurrence=_ => false,
      registered~,
    )
  })
}

///|
/// Validate the saved graph and its bounds before borrowing a provider. The
/// completion path uses this graph and the saved census to decide what may run.
fn[Issue] NativeLocalJournalCapture::prepare_original_model_recovery_outline(
  self : Self,
  saved : @host.ClientModelResumePreparationOriginal,
  selected : NativeLocalCheckpointSelection?,
  result_policy_cid : String,
  compile : () -> Result[
    (
      NativeSavedModelMaterials,
      @host.ClientAuthoringContextPreparation,
      @host.ClientCompiledRun,
    ),
    Issue,
  ],
  preparation_issue : (NativeSavedModelWorkIssue) -> Issue,
) -> Result[NativeSavedModelWorkPreparation[Unit], Issue] {
  prepare_native_saved_model_work(
    saved,
    selected,
    result_policy_cid,
    compile,
    _ => Ok(()),
    count => {
      guard @execution.preparation_array_representation(
          1L,
          count.to_int64(),
          true,
        )
        is Some(array) else {
        return false
      }
      let bound = @infer.prepared_composed_bounds_construction()
      let n = count.to_int64()
      self.prepare_model_entry_construction(
        None,
        additional_controls=Some({
          record_headers: array.record_headers + n * bound.record_headers,
          reference_slots: array.reference_slots + n * bound.reference_slots,
          scalar_words: array.scalar_words + n * bound.scalar_words,
          owned_utf16_units: array.owned_utf16_units +
          n * bound.owned_utf16_units,
          owned_wire_bytes: array.owned_wire_bytes + n * bound.owned_wire_bytes,
        }),
      )
      is Ok(_)
    },
    preparation_issue,
  )
}

///|
fn[Issue] NativeLocalJournalCapture::bind_original_model_recovery_providers(
  self : Self,
  outline : NativeSavedModelWorkPreparation[Unit],
  configured : ArrayView[LocalModelHttpInstallationSettings],
  transport_issue : (NativeClientModelHttpIssue) -> Issue,
  replay_occurrence~ : (@host.ClientInferOccurrence) -> Bool,
  registered~ : (
    NativeLocalPackagedRuntime,
    NativeRegisteredModelRecoverySelector,
  )? = None,
) -> Result[NativeOriginalModelHttpRecoveryPlan, Issue] {
  self
  .prepare_model_http_recovery_originals_in_original_read(
    configured,
    outline.graphs,
    @host.client_local_model_task_limits(),
    replay_occurrence~,
    registered~,
  )
  .map_err(transport_issue)
  .map(providers => {
    materials: outline.materials,
    authoring: outline.authoring,
    compiled: outline.compiled,
    graphs: outline.graphs,
    bounds: outline.bounds,
    preparation: outline.preparation,
    providers,
  })
}

///|
/// Bind the scheduler slot to the actual invocation scope carried by the
/// acknowledged lease. The compiled order alone cannot select the approved Work.
fn[Providers] NativeSavedModelWorkPreparation::claimed_occurrence(
  self : NativeSavedModelWorkPreparation[Providers],
  input : @host.ClientModelResumeInputOriginal,
) -> (Int32, @host.ClientInferPlanGraph, @infer.Limits)? {
  let scope = @publication.model_invocation_scope_boundary(input.scope)
  for index, graph in self.graphs {
    if @host.client_infer_occurrence_coordinates(graph.occurrence).0.to_int64() ==
      scope.task_index {
      return self.bounds.get(index).map(bounds => (index, graph, bounds))
    }
  }
  None
}

///|
/// Attach each checked Model occurrence to the same acknowledged Run. Only
/// the occurrence selected by the current claim can open a physical call.
fn NativeLocalJournalCapture::attach_original_model_http_resume_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  plan : NativeOriginalModelHttpRecoveryPlan,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  owner : NativeModelCompletionOwner,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  principal : String,
  connection : String,
  namespace_id : String,
  clock : () -> String,
  retain : (NativeClientMockModelWork) -> Unit,
  account_source : NativeOriginalModelAccount,
) -> Result[
  (Int32, Array[NativeClientMockModelWork]),
  NativeClientMockModelIssue,
] {
  let input = match owner {
    CheckpointOwner(claim) => {
      guard claim.permits_entry else { return Err(ForeignOriginal) }
      claim.original.input
    }
    SettledOwner(settled) => {
      guard @publication.model_invocation_scope_boundary(
          settled.saved.input.scope,
        ).principal ==
        principal else {
        return Err(ForeignOriginal)
      }
      settled.saved.input
    }
  }
  guard plan.claimed_occurrence(input) is Some((active, graph, _)) &&
    @publication.model_invocation_scope_boundary(input.scope).inference_barrier_cid ==
    @host.client_infer_plan_graph_barrier_cid(graph) else {
    return Err(ForeignOriginal)
  }
  let graphs = plan.graphs
  let installations = Array(capacity=graphs.length())
  for index, graph in graphs {
    guard plan.providers.0.get(index) is Some(selector) else {
      return Err(ForeignOriginal)
    }
    let selected = match selector {
      SavedPortableModel(execution) =>
        self
        .admit_saved_model_http_installation_in_original_read(
          runtime,
          execution,
          graph.occurrence,
          @host.client_local_model_task_limits().bodies,
          native_resume=match runtime.model_transport {
            NativeCommandModelTransport(ceiling) if index == active &&
              owner is CheckpointOwner(_) => Some(ceiling)
            _ => None
          },
        )
        .map_err(issue => NativeClientMockModelIssue::Transport(issue))
      SavedPortableModelReplay(execution) =>
        self
        .admit_model_http_original_in_original_read(
          runtime,
          execution,
          graph.occurrence,
          @host.client_local_model_task_limits().bodies,
          None,
          None,
          None,
        )
        .map_err(issue => NativeClientMockModelIssue::Transport(issue))
      SavedRegisteredModel(installation) => Ok(installation)
      MissingRegisteredModel => Err(ForeignOriginal)
    }
    match selected {
      Ok(installation) => installations.push(installation)
      Err(issue) => return Err(issue)
    }
  }
  guard native_model_http_output_policies_match(self, installations, graphs) else {
    return Err(ForeignOriginal)
  }
  let works = Array(capacity=graphs.length())
  for index, graph in graphs {
    guard plan.bounds.get(index) is Some(bounds) else {
      return Err(ForeignOriginal)
    }
    let mode = if index == active {
      ClaimedModel
    } else if index < active && owner is SettledOwner(original) {
      guard original.preceding.get(index) is Some(previous) else {
        return Err(ForeignOriginal)
      }
      SettledPredecessor(previous)
    } else if index < active && owner is CheckpointOwner(claim) {
      let (task, _, _) = @host.client_infer_occurrence_coordinates(
        graph.occurrence,
      )
      guard claim.original.preceding
        .iter()
        .find_first(previous => {
          @publication.model_invocation_scope_boundary(previous.input.scope).task_index ==
          task.to_int64()
        })
        is Some(previous) else {
        return Err(ForeignOriginal)
      }
      SettledPredecessor(previous)
    } else {
      WaitingSuccessor
    }
    let attached = prepare_owned_native_client_model_http_work(
      operation,
      request,
      plan.compiled,
      definition,
      graph,
      installations[index],
      store,
      bounds,
      principal,
      connection,
      namespace_id,
      clock,
      Some(installations),
      Some({ owner, connection, mode, }),
      account_source,
    )
    match attached {
      Ok(work) => {
        retain(work)
        if mode is WaitingSuccessor &&
          owner is CheckpointOwner(_) &&
          !work.enable_model_waiting() {
          return Err(ForeignOriginal)
        }
        works.push(work)
      }
      Err(issue) => return Err(issue)
    }
  }
  Ok((active, works))
}

///|
/// Reserve the installed Model totals against each exact contract. The
/// individual attempts still use their own cumulative and per-call guards.
pub fn native_model_plan_quantities(
  graphs : Array[@host.ClientInferPlanGraph],
) -> @resources.QuantityAmounts? {
  let mut tokens = 0L
  let mut cost_units = 0L
  let mut duration_ms = 0L
  for graph in graphs {
    let execution = @host.client_infer_plan_graph_execution_contract(graph)
    guard @execution.checked_preparation_add_product(
        tokens,
        @environment.model_execution_ceiling(execution, TotalTokenReservation),
        1L,
      )
      is Some(t) &&
      @execution.checked_preparation_add_product(
        cost_units,
        @environment.model_execution_ceiling(execution, TotalCostUnits),
        1L,
      )
      is Some(c) &&
      @execution.checked_preparation_add_product(
        duration_ms,
        @environment.model_execution_ceiling(execution, TotalDurationMs),
        1L,
      )
      is Some(d) else {
      return None
    }
    tokens = t
    cost_units = c
    duration_ms = d
  }
  Some({ tokens, cost_units, duration_ms, })
}

///|
/// Prepare the saved Model's original read scopes under its retained Request.
/// The caller must retain them for cleanup before opening the managed Work.
fn[Input] prepare_native_recovered_model_read_scopes(
  owner : @local.ClientRequestPreparation[Input],
  input : Input,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  materials : @host.ClientTaskRunMaterials,
  compiled : @host.ClientCompiledRun,
  bounds : Array[@infer.Limits],
  quantities : @resources.QuantityAmounts,
) -> Result[
  Array[@host.ClientModelReadScope],
  @local.ClientInstalledManagedRunIssue,
] {
  guard bounds.get(0) is Some(first) else { return Err(ForeignOriginal) }
  let retained = Array(capacity=bounds.length())
  let execution = Array(capacity=bounds.length())
  let mut ledger = first.model.ledger
  let mut reservations = 0L
  let mut holdings = 0L
  let mut delegations = 0L
  for index, limits in bounds {
    if index > 0 {
      guard @resources.add_ledger_limits(ledger, limits.model.ledger)
        is Some(next) else {
        return Err(InsufficientCapacity)
      }
      ledger = next
    }
    retained.push(limits.mapping.logical.max_live_value_bytes)
    execution.push(limits.identity.wire.max_bytes.to_int64())
    reservations += limits.input.rows.operation_entries.to_int64()
    holdings += limits.input.rows.retained_entries.to_int64()
    delegations += limits.input.rows.metadata_entries.to_int64()
  }
  guard reservations <= 2147483647L &&
    holdings <= 2147483647L &&
    delegations <= 2147483647L else {
    return Err(InsufficientCapacity)
  }
  @local.prepare_request_model_recovery_read_scopes(
    owner,
    input,
    request,
    definition,
    materials.prepared,
    compiled,
    materials.compilation.infers,
    ledger,
    retained,
    execution,
    reservations.to_int(),
    holdings.to_int(),
    delegations.to_int(),
    quantity_limits=Some(quantities),
  )
}

///|
pub(all) enum NativeRecoveredModelAdmissionIssue {
  RecoveredModelQuantities
  RecoveredModelScopes(@local.ClientInstalledManagedRunIssue)
  RecoveredModelModule(@local.ClientRequestProgramPlanIssue)
}

///|
/// Retain the recovered Model Reads before transferring the same original
/// Request to the managed scheduler.
pub fn[Input, Providers] admit_original_recovered_model_work(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : NativeSavedModelWorkPreparation[Providers],
  contracts : @local.ClientInstalledSequenceContracts,
  component : (
    Int32,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
) -> Result[
  (@local.ClientInstalledManagedRun, @local.ClientLocalRequirements),
  NativeRecoveredModelAdmissionIssue,
] {
  let graphs = prepared.graphs
  guard prepared.materials is TaskMaterials(materials) &&
    native_model_plan_quantities(graphs) is Some(quantities) else {
    return Err(RecoveredModelQuantities)
  }
  prepare_native_recovered_model_read_scopes(
    parent,
    input,
    request,
    definition,
    materials,
    prepared.compiled,
    prepared.bounds,
    quantities,
  )
  .map_err(issue => RecoveredModelScopes(issue))
  .bind(scopes => {
    let reads = native_local_model_read_ownership(
      prepared.compiled,
      definition,
      graphs,
      scopes,
    )
    reads.terminal_content = native_scheduled_model_content(
      prepared.compiled,
      materials.compilation,
    )
    retain_reads(reads)
    Ok(
      @local.prepare_request_recovered_model_managed_run(
        parent,
        input,
        request,
        definition,
        materials,
        prepared.compiled,
        contracts,
        scopes,
        1,
        native_local_request_provider_factory(),
        (index, _, prefix, suffix) => component(index, prefix, suffix),
        terminal_content=reads.terminal_content.map(value => value.model_ports()),
      ),
    ) catch {
      issue => Err(RecoveredModelModule(issue))
    }
  })
}

///|
priv suberror NativeModelProviderOriginalRefused {
  NativeModelProviderOriginalRefused(NativeClientModelHttpIssue)
}

///|
fn[T] require_native_model_provider_original(
  result : Result[T, NativeClientModelHttpIssue],
) -> T raise NativeModelProviderOriginalRefused {
  match result {
    Ok(value) => value
    Err(issue) => raise NativeModelProviderOriginalRefused(issue)
  }
}

///|
/// Recovery borrows the Site documents selected on this Read. Approval
/// consumes descriptions only. Physical ports remain owned by admission.
pub fn NativeLocalJournalCapture::recovery_site_originals_in_original_read(
  self : Self,
  selected : NativeLocalAdoptedRequestEnvironment?,
  registered : NativeLocalRegisteredEffectCheck,
) -> Result[Array[NativeLocalHttpSourceOriginal], NativeLocalAdoptionIssue] {
  guard selected is Some(context) &&
    context.source is Some(source) &&
    self.opening is JournalAcquired(host) &&
    host.session.source_originals is Some(original) &&
    physical_equal(source, original) else {
    return Err(CustodyLost)
  }
  self.prepare_shared_http_sources_in_original_read(
    context,
    Checked(registered),
  )
}

///|
/// Approval and restored Effect inputs borrow the same checked Site selection.
/// Only the catalog uses the pre-projection Environment. The approval and
/// prepared Program continue to use the visible Effect declarations.
fn NativeLocalJournalCapture::recovered_model_site_descriptions(
  self : Self,
  context : NativeLocalAdoptedRequestEnvironment,
) -> Result[NativeLocalSiteInventory?, NativeLocalAdoptionIssue] {
  guard context.registered_effect is Some(check) else {
    return Err(CustodyLost)
  }
  // A Project-only selection supplies its own descriptions on restoration.
  if context.source is None {
    guard context.https_sites is None &&
      check.source_for_catalog(context) is Ok(_) else {
      return Err(CustodyLost)
    }
    return Ok(None)
  }
  self
  .recovery_site_originals_in_original_read(Some(context), check)
  .map(http => if http.is_empty() { None } else { Some(described_sites(http)) })
}

///|
pub fn NativeLocalJournalCapture::adopted_sdk_model_recovery_approval_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  saved : @host.ClientModelResumePreparationOriginal,
  prepared : @host.PreparedClientProgram,
  file : NativeLocalFileRun,
) -> Result[NativeLocalModelApproval, NativeLocalModelApprovalIssue] {
  let project_selection = saved.project_source_selection
  self
  .adopted_sdk_model_authorization_in_original_read()
  .map_err(issue => ModelAuthorizationAdoption(issue))
  .bind(original => {
    guard original is Some((settings, authorization)) else {
      return Err(ModelAuthorizationOriginalChanged)
    }
    // Match InstalledLocalSubmission::request_source_context. The adopted SDK
    // binds registered Effects before adding File and Project declarations.
    let request_environment = () => {
      self
      .adopted_sdk_request_environment_in_original_read(policy)
      .bind(context => {
        self.registered_effect_request_environment_in_original_read(
          runtime,
          context,
          policy.effect_preparation_visibility(self),
        )
      })
      .map_err(issue => {
        NativeLocalModelApprovalIssue::ModelAuthorizationAdoption(issue)
      })
      .bind(context => {
        if saved.effect is Some(effect) {
          guard @host.client_request_identity_relation(
              effect.request,
              saved.request,
            )
            is SameRequest &&
            effect.materials.run_definition_cid ==
            @publication.publication_contract_identity(saved.definition) &&
            context.registered_effect is Some(_) else {
            return Err(ModelAuthorizationSourceBindingRequired)
          }
        }
        Ok(context)
      })
    }
    let prepare_project_environment = (selection, environment) => {
      self
      .prepare_project_request_http_check(selection, environment, policy)
      .map(project => project.map(check => check.environment))
      .map_err(issue => ModelAuthorizationAdoption(issue))
    }
    if project_selection is Some(cid) {
      return self.project_file_model_recovery_approval_in_original_read(
        runtime,
        settings,
        authorization,
        cid,
        () => {
          request_environment().map(context => {
            (context.environment, context.source)
          })
        },
        prepare_project_environment,
      )
    }
    request_environment().bind(context => {
      // An unused Project still contributes declarations to Check. Only a
      // selected Project contributes a document to the approval binding.
      let checked_environment = environment => {
        let selected = match self.project_source_selection_in_original_read() {
          Ok(value) => value
          Err(issue) => return Err(ModelAuthorizationAdoption(issue))
        }
        let check = self
          .prepare_project_files(
            selected,
            environment,
            settings.principal,
            None,
          )
          .map(project => project.map(value => value.check.environment))
        return check
          .map_err(_ => ModelAuthorizationBindingUnavailable)
          .bind(project => {
            let base = project.unwrap_or(environment)
            prepare_project_environment(selected, base).map(http => {
              http.unwrap_or(base)
            })
          })
      }
      let bind = (environment, files) => {
        let selection = if !@host.prepared_client_has_checked_sources(prepared) {
          Ok(NoInput)
        } else {
          let sites = match self.recovered_model_site_descriptions(context) {
            Ok(value) => value
            Err(issue) => return Err(ModelAuthorizationAdoption(issue))
          }
          let catalog = file.input_catalog(files, sites, context.source)
          if saved.effect is Some(_) {
            checked_effect_approval_sources(prepared, catalog)
          } else {
            guard catalog.model_inputs(prepared) is Some(input) else {
              return Err(ModelAuthorizationSourceBindingRequired)
            }
            Ok(input.approval)
          }
        }
        selection
        .bind(input => input.approval_origin(None))
        .bind(origin => {
          let checked = match origin {
            WithoutInstallation => checked_environment(environment)
            InstalledSelection(_) | ProjectModelSelection(_) => Ok(environment)
          }
          checked.bind(check => {
            self.model_approval_for_input_in_original_read(
              settings, authorization, check, origin,
            )
          })
        })
      }
      guard context.source is Some(sources) else {
        return bind(context.environment, None)
      }
      self.with_model_declarations(
        runtime,
        sources,
        settings.principal,
        context.environment,
        bind,
      )
    })
  })
}

///|
/// Compare the saved Graph with the adopted Provider originals before claim.
/// An entered attempt can reach the shared stop decision even when this
/// receiver has no transport or cannot borrow the original credential.
pub fn NativeLocalJournalCapture::prepare_model_http_recovery_originals_in_original_read(
  self : Self,
  settings : ArrayView[LocalModelHttpInstallationSettings],
  graphs : Array[@host.ClientInferPlanGraph],
  limits : @environment.ModelTaskLimits,
  replay_occurrence~ : (@host.ClientInferOccurrence) -> Bool,
  registered~ : (
    NativeLocalPackagedRuntime,
    NativeRegisteredModelRecoverySelector,
  )? = None,
) -> Result[
  (
    Array[NativeSavedModelProvider],
    FixedArray[@host.ClientModelProviderSelection],
  ),
  NativeClientModelHttpIssue,
] {
  guard (!settings.is_empty() || registered is Some(_)) && !graphs.is_empty() else {
    return Err(ForeignOriginal)
  }
  let count = settings.length().to_int64()
  let graph_count = graphs.length().to_int64()
  let layout : @execution.PreparationRepresentationUnits = {
    record_headers: 6L + count + graph_count,
    reference_slots: 3L + 3L * count + 4L * graph_count,
    scalar_words: 6L + graph_count,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  self
  .with_current_adoption_material_in_original_read((_, _, operations) => {
    fund_native_model_http_configuration(operations, layout, layout)
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(_ => {
    try {
      let configured = settings.map(selected => {
        require_native_model_provider_original(
          self.read_model_http_configuration_in_original_read(
            selected.files,
            selected.provider_id,
            selected.response_profile_cid,
            limits,
            execution_file=selected.execution_file,
            policy_file=selected.policy_file,
          ),
        )
      })
      let originals = Array::make(configured.length(), None)
      Ok(
        @host.prepare_client_model_resume_provider_candidates(graphs, graph => {
          let lend_transport = !replay_occurrence(graph.occurrence)
          if registered is Some((runtime, select)) {
            match select(graph, limits, lend_transport) {
              Err(SavedSelectorUnavailable) =>
                return (MissingRegisteredModel, None)
              Err(issue) => raise NativeModelProviderOriginalRefused(issue)
              Ok(Some(saved)) => {
                let (installed, binding) = require_native_model_provider_original(
                  self.prepare_registered_sdk_recovery_provider(
                    runtime,
                    saved,
                    graph,
                    limits.bodies,
                    lend_transport~,
                  ),
                )
                return (installed, Some(binding))
              }
              Ok(None) => ()
            }
          }
          guard select_native_model_http_configuration(
              graph.occurrence,
              configured,
            )
            is Some(index) else {
            raise NativeModelProviderOriginalRefused(ForeignOriginal)
          }
          let original = originals[index]
          let execution = require_native_model_provider_original(
            self.prepare_model_http_execution_in_original_read(
              configured[index],
              graph.occurrence,
              limits,
              original~,
              saved=Some(
                @host.client_infer_plan_graph_execution_contract(graph),
              ),
            ),
          )
          if original is None {
            originals[index] = Some(execution)
          }
          let binding = require_native_model_provider_original(
            execution.resume_provider_original(self, graph),
          )
          (
            if lend_transport {
              SavedPortableModel(execution)
            } else {
              SavedPortableModelReplay(execution)
            },
            Some(binding),
          )
        }),
      )
    } catch {
      NativeModelProviderOriginalRefused(issue) => Err(issue)
    }
  })
}

///|
/// Reuse the original Read and Store for installed Model answer and recovery.
/// Prepare the existing Work from the authenticated saved input and resolve
/// the acknowledged claim. A stop-only claim is handled before the Work can
/// start; only RunOriginalModel carries a lease for execution.
pub fn[Work, Issue] NativeLocalJournalCapture::claim_original_model_work(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  clock : () -> String,
  prepare : (@host.ClientModelResumePreparationOriginal) -> Result[
    NativeOriginalModelResumeSelection[Work],
    Issue,
  ],
  issue : (NativeLocalAdoptionIssue) -> Issue,
  lease_ms~ : Int64 = 60000L,
  account_source~ : NativeOriginalModelAccount,
) -> Result[(Work, NativeOriginalModelContinuation), Issue] {
  let (fund, fund_body) = self.original_model_resume_read_funding()
  self
  .read_model_resume_preparation_in_original_read(
    selected, principal, connection, namespace_id, store, fund, fund_body,
  )
  .map_err(issue)
  .bind(prepare)
  .bind(original => {
    self
    .prepare_approved_model_resume_in_original_read(
      selected,
      principal,
      connection,
      namespace_id,
      store,
      original.compiled,
      original.installed,
      original.providers,
      original.claimant,
      lease_ms,
      clock,
      fund,
      fund_body,
      account_source~,
    )
    .bind(transition => {
      transition.commit_in_original_read(self, principal, connection, clock)
    })
    .bind(readiness => {
      self.continue_original_model_resume(
        readiness,
        principal,
        connection,
        namespace_id,
        store,
        original.compiled,
        clock,
      )
    })
    .map_err(issue)
    .map(continuation => (original.work, continuation))
  })
}

///|
/// Bind the existing command's execution input to an authenticated Model
/// resume selection. This does not admit a submission or authorize a send.
pub fn native_saved_model_command_preparation(
  original : @host.ClientModelResumePreparationOriginal,
  compiled : @host.ClientCompiledRun,
  selected : NativeLocalCheckpointSelection?,
) -> Result[NativeClientSubmittedPreparation, NativeClientRunJournalIssue] {
  // The Journal has already joined the submitted intent with this Run.
  // SameRequest includes the original caller input binding.
  if selected is Some(selected) &&
    (
      selected.checkpoint_kind() != @checkpoint.ModelInvocation ||
      @host.client_request_identity_relation(
        selected.request(),
        original.request,
      ) !=
      @host.SameRequest ||
      selected.run_definition_cid() !=
      @publication.publication_contract_identity(original.definition)
    ) {
    return Err(ForeignRun)
  }
  guard @host.client_compiled_run_has_infers(compiled) &&
    @host.check_client_compiled_run_definition(compiled, original.definition)
    is Ok(_) else {
    return Err(ForeignRun)
  }
  let preparation : NativeClientPreparation = match
    (original.effect, compiled.compilation) {
    (None, @host.Tasks(_)) => Computation(compiled.owner)
    (Some(effect), @host.Effects(allowed)) if selected is Some(_) => {
      guard physical_equal(original.definition, effect.definition) &&
        @host.client_request_identity_relation(original.request, effect.request)
        is SameRequest &&
        effect.materials.intent_cid ==
        @host.client_submitted_intent_cid(original.intent) else {
        return Err(ForeignRun)
      }
      EffectComputation(
        @host.client_effect_compilation_owner(allowed.compilation),
      )
    }
    _ => return Err(ForeignRun)
  }
  Ok({
    intent_cid: @host.client_submitted_intent_cid(original.intent),
    preparation,
    lowered_effect_query: false,
  })
}

///|
/// Select the exact saved compiler inputs before constructing the Model Work.
/// This returns only the existing retained materials and policy. Model input,
/// send admission and the resume claim are selected independently.
pub fn NativeLocalJournalCapture::read_model_resume_preparation_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  @host.ClientModelResumePreparationOriginal,
  NativeLocalAdoptionIssue,
] {
  self.with_model_checkpoint_original_in_original_read(
    selected,
    principal,
    connection,
    namespace_id,
    store,
    fund,
    fund_task_read,
    (checkpoint, queries, current, _) => {
      guard checkpoint is @host.ClosedModelReview(original) &&
        @host.client_model_checkpoint_review_matches(
          checkpoint,
          selected.checkpoint_id(),
          selected.checkpoint_cid(),
          selected.run_definition_cid(),
        ) &&
        queries.write_host is Some(host) &&
        current() else {
        return Err(CustodyLost)
      }
      let reads = queries.access()
      original.read_preparation(
        namespace_id,
        @host.client_request_authority_scope_cid(original.request),
        (table, key) => {
          if !current() {
            return Err(AuthorizationDenied)
          }
          client_journal_read(host.database, table, key, reads=Some(reads))
        },
        CustodyLost,
        fund_task_read,
      )
    },
  )
}

///|
/// Select the original approval and compute its claim from the same Read as
/// the input and attempt census. Return the Read before writing the claim.
pub fn NativeLocalJournalCapture::prepare_approved_model_resume_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  compiled : @host.ClientCompiledRun,
  installed : @checkpoint.ResumeBinding,
  providers : FixedArray[@host.ClientModelProviderSelection],
  claimant : String,
  lease_ms : Int64,
  clock : () -> String,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  account_source~ : NativeOriginalModelAccount,
) -> Result[NativePreparedModelResume, NativeLocalAdoptionIssue] {
  self.with_model_checkpoint_original_in_original_read(
    selected,
    principal,
    connection,
    namespace_id,
    store,
    fund,
    fund_task_read,
    (checkpoint, queries, current, read_key) => {
      guard checkpoint is @host.ClosedModelReview(original) else {
        return Err(CustodyLost)
      }
      let at = clock()
      let mut funding_issue = None
      let observe_funding = (result : Result[Unit, NativeClientRunJournalIssue]) => {
        match result {
          Ok(_) => true
          Err(issue) => {
            funding_issue = Some(issue)
            false
          }
        }
      }
      let material = match
        read_native_model_checkpoint_resume_input(
          original,
          selected.checkpoint_cid(),
          selected.run_definition_cid(),
          compiled,
          store,
          queries,
          self.crypto,
          read_key,
          at,
          self.max_snapshot_bytes,
          current,
          (bytes, nodes, depth) => observe_funding(fund(bytes, nodes, depth)),
          bytes => observe_funding(fund_task_read(bytes)),
        ) {
        Ok(value) => value
        Err(issue) => return Err(funding_issue.unwrap_or(issue))
      }
      guard queries.operation_access().construction
        is OriginalConstruction(encode) else {
        return Err(CapacityExceeded)
      }
      let current_account = match account_source {
        LocalModelAccount => None
        SubmittedHttpsModelAccount(_) => return Err(AuthorizationDenied)
        ResumedHttpsModelAccount(principal, observe) => {
          let scope = @host.client_request_authority_scope_cid(
            selected.request(),
          )
          guard self.configured_model_resume_account_in_original_read(
              (principal, observe),
              scope,
            )
            is Some(account) else {
            return Err(AuthorizationDenied)
          }
          Some(account)
        }
      }
      let terminal_storage = (
        () => {
          let unavailable = @host.ClientEffectResolutionOriginalIssue::InvalidOriginal
          guard queries.write_host is Some(host) else {
            return Err(unavailable)
          }
          match
            host.journal.read_saved_submission_snapshot(
              selected.reference(),
              Some(queries.access()),
              Ref(None),
            ) {
            Ok(Some(snapshot)) => Ok(snapshot)
            _ => Err(unavailable)
          }
        },
        (retained, working) => {
          self.fund_saved_result_read_metadata(retained, working)
        },
      )
      original
      .prepare_resume(
        material.grant,
        installed,
        claimant,
        lease_ms,
        at,
        () => material.inventory.inventory.entered_slots > 0,
        () => material.inventory.inventory.unresolved,
        providers,
        encode,
        current_account~,
        terminal_storage~,
      )
      .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
      .map(transition => {
        capture: self,
        transition,
        original: material,
        selected,
        lease_ms,
      })
    },
  )
}

///|
/// Carry the original input forward only on an acknowledged claim. Keep the
/// settlement-only outcome distinct from a lease that may enter Model work.
pub fn[Issue] NativePreparedModelResume::commit(
  self : Self,
  with_read : (
    (NativeLocalJournalCapture) -> Result[
      NativeJournalCommitReceipt,
      NativeLocalAdoptionIssue,
    ],
  ) -> Result[NativeJournalCommitReceipt, Issue],
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  clock : () -> String,
  commit_issue : (NativeClientRunJournalIssue) -> Issue,
  unknown : (Issue?) -> Issue,
) -> Result[NativeModelResumeReadiness, Issue] {
  // The original Read prepared the exact CAS. Its approval and the lease it
  // proposes must still be live when the Journal reaches the Write.
  fn current_in_write() -> Result[Unit, NativeClientRunJournalIssue] {
    let at = clock()
    guard @checkpoint.model_invocation_grant_current(self.original.grant, at) else {
      return Err(Checkpoint(Expired))
    }
    match self.transition.claim {
      @host.ModelClaimed(lease) | @host.ModelClaimedForStop(lease) => {
        guard @values.timestamp_epoch_milliseconds(at) is Some(now) &&
          now < lease.lease_expires_ms else {
          return Err(CustodyLost)
        }
      }
      _ => ()
    }
    current()
  }
  commit_native_model_resume_claim(
    self.transition,
    write => {
      with_read(capture => {
        if !physical_equal(capture, self.capture) {
          return Err(CustodyLost)
        }
        write(capture)
      })
    },
    current_in_write,
    commit_issue,
    unknown,
  ).map(claim => {
    match claim {
      @host.ModelClaimed(lease) =>
        NativeModelReady({
          lease,
          original: self.original,
          permits_entry: true,
          selected: self.selected,
          lease_ms: self.lease_ms,
          acknowledged_expiry_ms: lease.lease_expires_ms,
        })
      @host.ModelClaimedForStop(lease) =>
        NativeModelStopOnly({
          lease,
          original: self.original,
          permits_entry: false,
          selected: self.selected,
          lease_ms: self.lease_ms,
          acknowledged_expiry_ms: lease.lease_expires_ms,
        })
      other => NativeModelNotClaimed(other)
    }
  })
}

///|
/// Apply the prepared claim using the current original connection and Account.
/// A lease leaves the Journal only after its Write and the borrowed Read
/// both return. The caller still owns the surrounding Host Read.
pub fn NativePreparedModelResume::commit_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  clock : () -> String,
) -> Result[NativeModelResumeReadiness, NativeLocalAdoptionIssue] {
  guard physical_equal(self.capture, capture) else { return Err(CustodyLost) }
  let scope = @host.client_request_authority_scope_cid(self.original.request)
  // Return the original Journal loan before the compare-exchange borrows
  // its Write. Currentness and Account still run inside that Write.
  let admitted = capture.with_current_adoption_material_in_original_read((
    host,
    material,
    _,
  ) => Ok((host, material)))
  admitted.bind(value => {
    let (host, material) = value
    self.commit(
      write => write(capture),
      () => {
        match
          capture.original_run_operation_allowed(
            host, material, principal, connection, scope, "read",
          ) {
          Ok(true) => Ok(())
          Ok(false) => Err(NativeClientRunJournalIssue::AuthorizationDenied)
          Err(Journal(issue)) => Err(issue)
          Err(Epoch(issue)) => Err(NativeClientRunJournalIssue::Epoch(issue))
          Err(Physical(issue)) =>
            Err(NativeClientRunJournalIssue::Physical(issue))
          Err(_) => Err(NativeClientRunJournalIssue::CustodyLost)
        }
      },
      clock,
      issue => NativeLocalAdoptionIssue::Journal(issue),
      model_claim_commit_unknown,
    )
  })
}

///|
// Keep the actual return error when the claim Write reached its Commit. A
// failed borrow return cannot be treated as proof that the claim is absent.
fn model_claim_commit_unknown(
  cause : NativeLocalAdoptionIssue?,
) -> NativeLocalAdoptionIssue {
  match cause {
    None => TransactionUnknown
    Some(issue) if issue.requires_transaction_reconciliation() => issue
    Some(issue) =>
      JournalStepFailed(ScopeStep(@sqlite.Commit, issue, None), None)
  }
}

///|
/// Authorize entry preparation from the committed claim and the current
/// Account. The pre-claim Read is gone, and this action is separate from
/// acknowledgement of any Model Entry.
pub fn NativeClaimedModelResume::authorize_send_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  clock : () -> String,
) -> Result[@authorization.RuntimeAction, NativeLocalAdoptionIssue] {
  guard self.permits_entry else { return Err(Journal(AuthorizationDenied)) }
  let request = self.original.request
  capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let reads = operations.reads
    host.journal
    .transaction_with_reads(
      () => {
        let at = clock()
        guard capture.operation_scope(host, material, principal, connection)
          is Ok(scope) &&
          scope == @host.client_request_authority_scope_cid(request) else {
          return Err(AuthorizationDenied)
        }
        let record = match host.journal.retained(request, reads=Some(reads)) {
          Ok(Some(record)) => record
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        guard @host.client_local_adopted_current_account(
            material,
            host.database,
          )
          is Ok(account) else {
          return Err(AuthorizationDenied)
        }
        self.authorize_current_entry(record, account, at)
      },
      reads=Some(reads),
    )
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
  })
}

///|
priv struct NativeModelWorkResumption {
  owner : NativeModelCompletionOwner
  connection : String
  mode : NativeModelResumptionMode
}

///|
priv enum NativeModelResumptionMode {
  ClaimedModel
  SettledPredecessor(NativeCompletedModelScope)
  WaitingSuccessor
  DirectSuccessor(
    @publication.BoundModelInvocationScope,
    NativeModelRecoveryInventory,
  )
}

///|
fn NativeModelWorkResumption::settled_predecessor(
  self : Self,
) -> NativeCompletedModelScope? {
  match self.mode {
    SettledPredecessor(original) => Some(original)
    _ => None
  }
}

///|
fn native_model_empty_successor(
  claimed_task : Int64,
  task : Int64,
  slots : Int32?,
) -> Bool {
  task > claimed_task && slots is Some(0)
}

///|
fn NativeModelWorkResumption::completion_only(self : Self) -> Bool {
  self.mode is SettledPredecessor(_) ||
  (
    !self.direct_successor() &&
    self.owner is SettledOwner(initial) &&
    initial.saved.inventory.is_complete()
  )
}

///|
fn NativeModelWorkResumption::input(
  self : Self,
) -> @host.ClientModelResumeInputOriginal? {
  match self.mode {
    ClaimedModel =>
      match self.owner {
        CheckpointOwner(claim) => Some(claim.original.input)
        SettledOwner(settled) => Some(settled.saved.input)
      }
    SettledPredecessor(previous) => Some(previous.input)
    WaitingSuccessor | DirectSuccessor(_, _) => None
  }
}

///|
fn NativeModelWorkResumption::pending_scope(
  self : Self,
) -> @publication.BoundModelInvocationScope? {
  match self.mode {
    ClaimedModel => self.input().map(input => input.scope)
    DirectSuccessor(scope, inventory) if inventory.inventory.unresolved =>
      Some(scope)
    _ => None
  }
}

///|
fn NativeModelWorkResumption::inventory(
  self : Self,
) -> NativeModelRecoveryInventory? {
  match self.mode {
    ClaimedModel =>
      match self.owner {
        CheckpointOwner(claim) => Some(claim.original.inventory)
        SettledOwner(settled) => Some(settled.saved.inventory)
      }
    SettledPredecessor(previous) => Some(previous.inventory)
    DirectSuccessor(_, inventory) => Some(inventory)
    WaitingSuccessor => None
  }
}

///|
fn NativeClaimedModelResume::matches_run(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  record.dispatch_reserved &&
  record.physical_start_claimed &&
  @host.client_request_identity_relation(record.request, self.original.request) ==
  @host.SameRequest &&
  @publication.publication_contract_identity(record.definition) ==
  self.original.input.receipt.run_definition_cid
}

///|
fn NativeClaimedModelResume::authorize_current_entry(
  self : Self,
  record : NativeClientRunRecord,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Result[@authorization.RuntimeAction, NativeClientRunJournalIssue] {
  guard self.permits_entry &&
    self.matches_run(record) &&
    !record.cancellation_requested() &&
    record.checkpoint is Some(checkpoint) else {
    return Err(AuthorizationDenied)
  }
  self.lease
  .authorize_observed_model_resume(checkpoint, self.original.grant, account, at)
  .map_err(_ => AuthorizationDenied)
}

///|
fn NativeClaimedModelResume::owns_recorded_model_response(
  self : Self,
  run : NativeClientRunRecord,
  at : String,
) -> Bool {
  self.matches_run(run) &&
  run.checkpoint is Some(checkpoint) &&
  self.lease.observes_saved_model_response(checkpoint, self.original.grant, at)
}
