///|
/// Derive the first acceptance candidate from this completed Request/Plan.
/// The Store caller supplies the actual transaction and current Submit frame.
/// The caller retains the original funded Plan borrow through validation.
/// An installed caller may fund the constructor and stage the candidate
/// locally before returning the same borrow. Only success permits use of the
/// staged transport. Neither callback performs a write.
pub fn[I, E] prepare_request_effect_journal_append(
  owner : ClientRequestPreparation[I],
  input : I,
  plan_input : @resources.PreparationBodyBorrow[
    ClientInstalledEffectManagedPlan,
  ],
  material : @publication_host.ClientEffectJournalMaterials,
  snapshot : @publication_host.ClientSavedSubmissionSnapshot,
  profile : @publication_host.ClientLocalRunPolicyProfile,
  retention : @publication.PublicationContract,
  host_adoption_cid : String,
  read_selection_cid : String,
  now : Double,
  max_records : Int32,
  scan : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    E,
  ],
  read : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    E,
  ],
  validate_run : (@publication_host.ClientJournalPhysicalRow) -> Result[
    @publication_host.ClientRunJournalInspection,
    E,
  ],
  confirm_cancellation : () -> Result[Unit, E],
  custody_lost : E,
  stage_wire~ : ((Int64) -> Result[Unit, E], (String) -> Result[Unit, E])? = None,
  indexed_store~ : Bool = false,
  publication_store~ : @publication_host.ClientLocalNodeValuesPublicationBinding? = None,
) -> Result[
  @publication_host.ClientEffectRunJournalAppend,
  @publication_host.ClientRunJournalAppendIssue[E],
] {
  let materials = material.originals()
  guard owner.phase == EffectBodyReady &&
    owner.compiled_effect is Some(prepared) &&
    physical_equal(prepared, materials.prepared) &&
    owner.effect_plan is Some(plan) &&
    @resources.preparation_body_borrow_value(plan_input) is Some(borrowed) &&
    physical_equal(plan, borrowed) &&
    physical_equal(prepared, plan.prepared) &&
    materials.request is Some(request) &&
    @publication_host.client_request_identity_relation(request, plan.request)
    is @publication_host.SameRequest &&
    request_submitted_intent_original(owner, input) is Some(intent) else {
    return Err(@publication_host.InvalidOriginal)
  }
  fn current() -> Bool {
    owner.phase == EffectBodyReady &&
    @resources.preparation_body_borrow_value(plan_input) is Some(active_plan) &&
    physical_equal(active_plan, plan) &&
    request_submitted_intent_original(owner, input) is Some(active_intent) &&
    physical_equal(active_intent, intent)
  }
  let candidate = match
    @publication_host.prepare_client_effect_run_journal_append(
      snapshot,
      intent,
      material,
      profile,
      retention,
      host_adoption_cid,
      read_selection_cid,
      now,
      max_records,
      scan,
      read,
      validate_run,
      confirm_cancellation,
      custody_lost,
      indexed_store~,
      publication_store~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Store callbacks can refuse or reenter. Preserve their first refusal and
  // stage only while the same active Request and Plan still own this candidate.
  guard current() else { return Err(@publication_host.InvalidOriginal) }
  if stage_wire is Some((fund, stage)) {
    guard @publication_host.client_effect_run_journal_append_wire_workspace(
        candidate,
      )
      is Some(workspace) else {
      return Err(@publication_host.CapacityExceeded)
    }
    match fund(workspace) {
      Err(issue) => return Err(@publication_host.Observation(issue))
      Ok(_) => ()
    }
    guard current() else { return Err(@publication_host.InvalidOriginal) }
    let wire = match
      @publication_host.client_effect_run_journal_append_wire(candidate) {
      Ok(value) => value
      Err(issue) => return Err(@publication_host.Encoding(issue))
    }
    match stage(wire) {
      Err(issue) => return Err(@publication_host.Observation(issue))
      Ok(_) => ()
    }
    guard current() else { return Err(@publication_host.InvalidOriginal) }
  }
  Ok(candidate)
}

///|
/// Copy the original compiler facets under their existing working reservation.
/// Only the prepared Journal row remains after the capture scope returns.
pub fn[I] prepare_installed_node_effect_explanation(
  owner : ClientRequestPreparation[I],
  input : I,
  allowed : @publication_host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  material : @publication_host.ClientEffectJournalMaterials,
) -> @publication_host.ClientEffectJournalMaterials raise ClientRequestProgramPlanIssue {
  let preparation_issue = (issue : ClientRequestStaticContextIssue) => {
    match issue {
      Preparation(issue) => ClientRequestProgramPlanIssue::Preparation(issue)
      Encoding(issue) =>
        EffectMaterials(
          Input(MaterialsEncoding("run_explanation_original", issue)),
        )
      _ => EffectMaterials(Input(MaterialsEvidence("run_explanation_original")))
    }
  }
  let original = match
    try_capture_request_effect_run_explanation(
      owner,
      input,
      allowed,
      definition,
      @publication_host.CLIENT_EFFECT_RUN_EXPLANATION_BYTES,
      100000,
      64,
      10000,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return material
    Err(issue) => raise preparation_issue(issue)
  }
  let record = original_effect_run_explanation_facets(original, definition).bind(facets => {
      material
      .with_explanation({
        compiled_plan: facets.compiled_plan,
        plan: facets.plan,
        facts: facets.facts,
        context: facets.context,
        invocation_template: facets.invocation_template,
      })
      .map_err(issue => {
        match issue {
          @publication_host.CapacityExceeded => Encoding(@encode.OutputLimit)
          _ => Preparation(ForeignOriginal)
        }
      })
    },
  )
  match
    discard_original_effect_run_explanation(
      original,
      definition,
      reclaim=record is Err(_),
    ).bind(_ => record) {
    Ok(material) => material
    Err(issue) => raise preparation_issue(issue)
  }
}

///|
/// Use the adopted Effect Plan and authenticated Submission for the combined
/// Store. The caller enters the Write after adopting that Plan.
pub fn[E] prepare_installed_node_effect_first_write(
  owner : ClientInstalledManagedRun,
  material : @publication_host.ClientEffectJournalMaterials,
  intent : @publication_host.ClientSubmittedIntent,
  observed : @publication_host.ClientLocalNodeValuesSubmission,
  installed_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  publication_store : @publication_host.ClientLocalNodeValuesPublicationBinding,
  run_started_at : Double,
  request_observed_at : String,
  max_records : Int32,
  read : (@publication_host.ClientJournalPhysicalBodyTarget) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    E,
  ],
  fund : (Int64, Int64) -> Bool,
  encode : (Int32, Int32, Int32) -> Result[
    Unit,
    @publication_host.ClientJournalEncodingIssue,
  ],
  custody_lost : E,
  durability~ : @publication_host.ClientJournalDurability,
) -> Result[
  (
    @publication_host.ClientLocalNodeValuesPendingStart,
    String,
    @publication_host.ClientJournalPhysicalWritePlan,
  ),
  @publication_host.ClientRunJournalAppendIssue[E],
] {
  let materials = material.originals()
  let (snapshot, run) = @publication_host.client_local_node_values_submission_originals(
    observed,
  )
  guard run is None else { return Err(@publication_host.ForeignRun) }
  guard owner.preparation is Some(PlannedEffectManaged(_, plan) as original) &&
    physical_equal(materials.prepared, plan.prepared) &&
    materials.request is Some(request) &&
    physical_equal(request, plan.request) &&
    require_installed_managed_run(owner) is Ok(ledger) else {
    return Err(@publication_host.InvalidOriginal)
  }
  let record = @publication_host.client_saved_submission_record(snapshot)
  let (installed_profile, adoption, read_selection) = installed_policy.saved_policy()
  guard installed_profile.for_effect() is Ok(profile) else {
    return Err(@publication_host.InvalidOriginal)
  }
  guard @publication_host.client_submission_epoch_token_authority_scope_cid(
      @publication_host.client_submission_reference_record_epoch(
        record.reference,
      ),
    ) ==
    @publication_host.client_local_node_values_installed_scope_cid(
      installed_policy,
    ) else {
    return Err(@publication_host.InvalidOriginal)
  }
  guard @publication_host.client_effect_run_journal_candidate_workspace(
      material, snapshot,
    )
    is Some((held, scratch)) &&
    fund(held, scratch) else {
    return Err(@publication_host.CapacityExceeded)
  }
  guard @publication.run_definition_lifetime(materials.run_definition)
    is Some((created_at, _)) &&
    @publication_host.issue_client_local_run_retention_policy(
      profile, created_at,
    )
    is Ok(retention) else {
    return Err(@publication_host.InvalidOriginal)
  }
  let (_, data_policy, _) = @publication_host.client_local_node_values_installed_read_originals(
    installed_policy,
  )
  @publication_host.prepare_client_effect_run_journal_append(
    snapshot,
    intent,
    material,
    profile,
    retention,
    adoption,
    read_selection,
    run_started_at,
    max_records,
    (_, _) => Err(custody_lost),
    (namespace_name, key) => {
      let extent = if namespace_name == "client_run_custody" {
        max_records.to_string().length().to_int64()
      } else {
        match
          @publication_host.client_saved_run_reference_point_extent(
            namespace_name,
            @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
          ) {
          Some(value) => value
          None => return Err(custody_lost)
        }
      }
      read({ key: { namespace_name, key, }, max_body_bytes: extent, })
    },
    _ => Err(custody_lost),
    () => Ok(()),
    custody_lost,
    indexed_store=true,
    publication_store=Some(publication_store),
    source_free_policy=Some(data_policy),
    before_ready_construction=Some(encode),
  ).bind(candidate => {
    @publication_host.prepare_client_local_node_effect_first_write(
      observed,
      candidate,
      installed_policy,
      request_observed_at,
      read,
      encode,
      custody_lost,
      durability~,
    ).bind(first => {
      if check_installed_managed_run_original(owner, ledger, original) is Err(_) {
        return Err(@publication_host.InvalidOriginal)
      }
      Ok(first)
    })
  })
}
