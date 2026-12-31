///|
priv enum TemporalSearchLimitKind {
  AsOfLimit
  IntervalLimit
}

///|
priv enum TemporalSearchLimitCheck {
  CheckedAsOf(@context.AsOfSearchCheck)
  CheckedInterval(@context.IntervalSearchCheck)
}

///|
priv struct TemporalSearchLimitEvidence {
  proofs : Array[Array[ReidentifiedStep]]
  left_refs : Array[String]
  right_refs : Array[String]
  subject : String
  cid : String
}

///|
fn emit_temporal_search_limit_body(
  kind : TemporalSearchLimitKind,
  subject : String,
  maximum : Int64,
  left : Array[String],
  right : Array[String],
  w : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  let (contract, version) : (@context.CoreContractBody, String) = match kind {
    AsOfLimit => (AsOfSearchRules, "actql-asof-search-limit/0.1")
    IntervalLimit => (IntervalSearchRules, "actql-interval-search-limit/0.1")
  }
  @encode.begin_object(w)
  @encode.key(w, "condition")
  @encode.string_value(w, "single_visit")
  @encode.key(w, "enforcement")
  @encode.string_value(w, "engine_atomic")
  @encode.key(w, "left_bounds")
  @encode.begin_array(w)
  for cid in left {
    @encode.string_value(w, cid)
  }
  @encode.end_array(w)
  @encode.key(w, "maximum")
  @encode.number_value(w, maximum.to_double())
  @encode.key(w, "right_bounds")
  @encode.begin_array(w)
  for cid in right {
    @encode.string_value(w, cid)
  }
  @encode.end_array(w)
  @encode.key(w, "search_contract_cid")
  @encode.string_value(w, @context.core_contract_cid(contract))
  @encode.key(w, "subject_ref")
  @encode.string_value(w, subject)
  @encode.key(w, "unit")
  @encode.string_value(w, "pair_visits")
  @encode.key(w, "version")
  @encode.string_value(w, version)
  @encode.end_object(w)
}

///|
fn reidentify_temporal_search_limit(
  units : Array[BuiltUnit],
  source : UnitOperationSource,
  selected : TemporalSearchLimitCheck,
  budget : IdentityBudget,
  conversion : ProofConversion?,
) -> TemporalSearchLimitEvidence raise UnitBuildFailure {
  let remaining = IdentityBudget::{ ..budget, }
  identity_charge(remaining, 1)
  let (kind, site, owner, closure, maximum, left_target, right_target) = match
    selected {
    CheckedAsOf(check) => {
      let product = check.product
      guard physical_equal(
          @step_bounds.asof_search_pipeline(product),
          source.pipeline,
        ) &&
        @step_bounds.asof_search_step(product) == source.source_ordinal &&
        @context.asof_search_bound_product(check.bounds) is Some(expected) &&
        physical_equal(expected, product) else {
        raise ForeignOwner
      }
      (
        AsOfLimit,
        check.site,
        @context.asof_search_bound_owner(check.bounds),
        @context.asof_search_bound_closure(check.bounds),
        @step_bounds.asof_search_upper(product),
        @step_bounds.asof_search_input_at(product, 0),
        @step_bounds.asof_search_input_at(product, 1),
      )
    }
    CheckedInterval(check) => {
      let product = check.product
      guard check.rule == @context.EnforceSingleVisitSearch &&
        physical_equal(
          @step_bounds.interval_search_pipeline(product),
          source.pipeline,
        ) &&
        @step_bounds.interval_search_step(product) == source.source_ordinal &&
        @context.interval_search_bound_product(check.bounds) is Some(expected) &&
        physical_equal(expected, product) else {
        raise ForeignOwner
      }
      (
        IntervalLimit,
        check.site,
        @context.interval_search_bound_owner(check.bounds),
        @context.interval_search_bound_closure(check.bounds),
        @step_bounds.interval_search_upper(product),
        @step_bounds.interval_search_input_at(product, 0),
        @step_bounds.interval_search_input_at(product, 1),
      )
    }
  }
  let identity = @context.expression_closure_identity(
    @context.operation_requirements_expressions(
      @context.operation_resolution_requirements(owner),
    ),
  )
  guard physical_equal(site.pipeline, source.pipeline) &&
    site.step == source.source_ordinal &&
    @context.program_identity_stage_at(identity, site.stage) is Some(stage) &&
    physical_equal(stage, source.stage) else {
    raise ForeignOwner
  }
  let mut found = false
  for unit in units {
    identity_charge(remaining, 1)
    if physical_equal(unit.pipeline, source.pipeline) {
      if found || unit.definition_cid != source.unit_definition_cid {
        raise ForeignOwner
      }
      found = true
    }
  }
  guard found else { raise ForeignOwner }
  let proofs : Array[Array[ReidentifiedStep]] = [[], []]
  let references : Array[Array[String]] = [[], []]
  for side, target in [left_target, right_target] {
    let count = match selected {
      CheckedAsOf(check) =>
        @context.asof_search_bound_candidate_count(check.bounds, side)
      CheckedInterval(check) =>
        @context.interval_search_bound_candidate_count(check.bounds, side)
    }
    identity_charge(remaining, count)
    let ordered : Array[(String, ReidentifiedStep)] = []
    for candidate in 0..<count {
      let candidate_membership = match selected {
        CheckedAsOf(check) =>
          @context.asof_search_bound_candidate_at(check.bounds, side, candidate)
        CheckedInterval(check) =>
          @context.interval_search_bound_candidate_at(
            check.bounds,
            side,
            candidate,
          )
      }
      let membership = candidate_membership.unwrap()
      let rows = @capacity.target_membership_rows(membership)
      guard physical_equal(
          @capacity.target_membership_closure(membership),
          closure,
        ) &&
        @capacity.target_membership_consumer_visit(membership) ==
        site.producer_visit &&
        physical_equal(@step_bounds.target_rows_pipeline(rows), source.pipeline) &&
        target == Some(@step_bounds.target_rows_target(rows)) else {
        raise ForeignOwner
      }
      let proof = reidentify_step_graph(
        units,
        require_step_target_rows(rows),
        remaining,
        conversion~,
      )
      let witness = @wire.program_proof_witness(proof.proof)
      guard @wire.value(witness) == @step_bounds.target_rows_value(rows) else {
        raise ForeignOwner
      }
      ordered.push((@wire.cid(witness), proof))
    }
    identity_sort(ordered, remaining)
    let mut previous : String? = None
    for (cid, proof) in ordered {
      identity_charge(remaining, cid.length() + 1)
      if previous != Some(cid) {
        references[side].push(cid)
        previous = Some(cid)
      }
      // Every admitted membership still owns its original graph when IDs coalesce.
      proofs[side].push(proof)
    }
  }
  let subject = unit_operation_subject(source, remaining)
  let writer = identity_writer(remaining)
  emit_temporal_search_limit_body(
    kind,
    subject,
    maximum,
    references[0],
    references[1],
    writer,
  ) catch {
    e => raise Encoding(e)
  }
  let cid = identity_finish(remaining, writer)
  budget.work = remaining.work
  budget.bytes = remaining.bytes
  budget.nodes = remaining.nodes
  { proofs, left_refs: references[0], right_refs: references[1], subject, cid, }
}
