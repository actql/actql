///|
// Export every declared Result of this Unit exactly once, including the
// public Results that are not Effect inputs. A producer's Manifest remains
// live on its own Invocation while the consumer is issued.
fn NativeLocalFileEffectWork::complete_model_effect_manifest(
  self : Self,
  held : NativeLocalEffectProposals,
  work : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  unit : Int32,
  max_capture_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  include_members~ : Bool,
) -> @host.ClientEffectLocalManifest raise Error {
  // The owner requires every declared Result and Effect-consumed Table of
  // the Unit. A consumed subset must not be presented as a whole Manifest.
  let wire = self.first._retained_models[0]._retained_limits.identity.wire
  let start = held.unit_results.length()
  self.prepare_model_effect_unit_results(
    held, work, models, unit, max_capture_bytes, report,
  )
  let manifest_funding = {
    let construction = held.construction.unwrap()
    // The caller's temporary collection coexists with the original
    // issuer's private copy. Reserve it before collecting the borrows.
    let items = (if include_members {
        held.members
        .iter()
        .fold(init=0L, (count, proposal) => {
          count + (if proposal.receipt is Some(_) { 1L } else { 0L })
        })
      } else {
        0L
      }) +
      (held.unit_results.length() - start).to_int64()
    let view = @execution.preparation_array_representation(1L, items, true)
      .bind(@execution.preparation_representation_cost)
      .bind(bytes => @execution.execution_capacity(0L, bytes))
    if !construction.prepare_body(report, view) {
      refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
    }
    let mut workspace = 0L
    let fund_inventory = fn(results, headers, artifacts) {
      let capacity = native_local_effect_manifest_inventory(
        results,
        headers,
        artifacts,
        wire.max_nodes,
        wire.max_depth,
      ).bind(inventory => {
        @execution.add_execution_capacity(view.unwrap(), inventory)
      })
      if !construction.prepare_body(report, capacity) {
        return false
      }
      let capacity = capacity.unwrap()
      workspace = @execution.execution_capacity_execution_bytes(capacity) -
        @execution.execution_capacity_retained_bytes(capacity)
      true
    }
    let invocation = held.invocation.unwrap()
    let fund_wire = fn(shape) {
      construction.prepare_body(
        report,
        @local.installed_effect_imported_model_evidence_body_capacity(
          "local_manifest",
          shape,
          @host.client_effect_local_invocation_cid(invocation),
          workspace,
        ),
      )
    }
    Some((fund_inventory, fund_wire))
  }
  let artifacts = if include_members {
    held.members
    .iter()
    .filter_map(entry => {
      if entry.receipt is Some(_) {
        entry._retained_artifact
      } else {
        None
      }
    })
    .collect()
  } else {
    []
  }
  for index in start..<held.unit_results.length() {
    artifacts.push(held.unit_results[index].artifact.unwrap())
  }
  @host.issue_client_effect_local_manifest(
    self._retained_prepared,
    held.invocation.unwrap(),
    artifacts,
    max_capture_bytes,
    wire.max_nodes,
    wire.max_depth,
    funding=manifest_funding,
  )
  .map_err(issue => NativeLocalEffectProposalIssue::Manifest(issue))
  .require_native_local_effect_proposal(report)
}

///|
// A later Unit has actually consumed a completed Model Result. Bind each
// checked occurrence to its still-pinned export and matching Manifest.
// The group observation's Work keeps its own Unit's published Results even
// when the checked Content producer is an earlier, independent Work.
fn NativeLocalFileEffectWork::import_completed_model_results(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  held : NativeLocalEffectProposals,
  work : NativeClientMockModelWork,
  producer : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  consumer : Int32,
  max_capture_bytes : Int32,
  retention : @publication.PublicationContract,
  completed : String,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  let prepared = self._retained_prepared
  let program = @checked.effect_program_static_checked_computation(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let (_, observed_unit, _) = @host.client_infer_plan_graph_coordinates(
    work.graph,
  )
  let (_, producer_unit, _) = @host.client_infer_plan_graph_coordinates(
    producer.graph,
  )
  let max_work = work._retained_limits.output_work
  guard producer_unit < consumer &&
    observed_unit < consumer &&
    held.unit_results.is_empty() &&
    held.model_result_import is None &&
    held.invocation is Some(original) &&
    held.construction is Some(construction) &&
    @host.client_effect_local_invocation_matches(
      original, prepared, observed_unit,
    ) &&
    @checked.unit_result_import_count(program, consumer) is Some(count) &&
    count > 0 &&
    count <= max_work &&
    @checked.unit_import_cid_count(program, consumer) == Some(count) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  let retained = self.retained_model_source_unit(observed_unit)
  let manifest = match retained {
    Some(unit) => {
      guard unit.manifest is Some(prior) &&
        unit.original is Some(CompletedModel(_, issued)) &&
        physical_equal(
          @host.client_effect_model_acquired_invocation(issued),
          original,
        ) &&
        @strategy.captured_effect_local_unit_inputs_match_inputs(
          unit.inputs,
          held.inputs,
        ) else {
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
      prior
    }
    None =>
      self.complete_model_effect_manifest(
        held,
        work,
        models,
        observed_unit,
        max_capture_bytes,
        report,
        include_members=false,
      )
  }
  let observations = []
  let mut uses_completed_model = false
  for ordinal in 0..<count {
    let edge = @strategy.capture_effect_result_import(
        held.inputs,
        consumer,
        ordinal,
        max_work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Capture(issue))
      .require_native_local_effect_proposal(report)
    // The same named Result may occur on both incoming edges. The
    // completed consumer determines the producer, never the input ordinal.
    let result = @strategy.captured_effect_result_import_producer(edge)
    let stage = @strategy.captured_effect_local_result_stage(result)
    let (owner, artifact) = if stage == observed_unit && retained is None {
      if stage == producer_unit && physical_equal(producer, work) {
        uses_completed_model = true
      }
      (manifest, held.import_artifact(edge, consumer, max_work))
    } else {
      guard stage <= observed_unit &&
        self.model_source_units.length() <= max_work &&
        self.retained_model_source_unit(stage) is Some(unit) &&
        unit.manifest is Some(owner) &&
        unit.results.length() <= max_work &&
        @strategy.captured_effect_local_unit_inputs_match_inputs(
          unit.inputs,
          held.inputs,
        ) else {
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
      let name = @execution.managed_result_occurrence_name(
        @strategy.captured_any_result_borrow_occurrence(
          @strategy.captured_effect_local_result_borrow(result),
        ),
      )
      guard retained_effect_model_unit_result(captured, unit, name)
        is Some(entry) &&
        entry.artifact is Some(artifact) else {
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
      if stage == producer_unit {
        let held_output = if physical_equal(producer, work) {
          self.model_use
        } else {
          producer.managed_task_output
        }
        guard unit.original is Some(CompletedModel(evidence, _)) &&
          held_output is Some(output) &&
          @infer.preconsumer_model_unit_output_matches(
            evidence,
            output,
            producer.graph,
          ) else {
          raise NativeLocalEffectProposalStop::ImportsUnavailable
        }
        uses_completed_model = true
      }
      (owner, artifact)
    }
    observe_native_local_effect_result_import(
      held, observations, prepared, edge, owner, artifact, report,
    )
  }
  guard uses_completed_model else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  guard @local.prepared_installed_effect_source_occurrences(
      self._retained_plan,
      prepared,
      self.first.request,
    )
    is Ok(occurrences) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  let source = self.prepare_model_effect_consumer_direct_inputs(
    run, captured, occurrences, consumer, completed,
  )
  let mut keyed = None
  for occurrence in self.model_lookups {
    if occurrence.at.0 == consumer {
      guard keyed is None && occurrence.holding.val is Some(lookup) else {
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
      keyed = Some(@host.ManagedLookup(lookup))
    }
  }
  let (invocation, evidence) = @host.issue_completed_client_effect_unit_evidence(
      @host.CapturedPreview(
        prepared,
        held.inputs,
        captured,
        consumer,
        observations,
        source,
        keyed,
      ),
      retention,
      16384,
      1024,
      20,
      (_, shape) => {
        let (bytes, nodes, depth) = @encode.construction_geometry_usage(shape)
        construction.prepare_canonical(report, bytes, nodes, depth)
      },
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Imports(issue))
    .require_native_local_effect_proposal(report)
  guard evidence is Some(imported) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  held.model_result_import = Some((manifest, imported))
  held.invocation = Some(invocation)
}

///|
/// The post-Model Unit borrows its own Direct receipts, including cold inputs.
fn NativeLocalFileEffectWork::prepare_model_effect_consumer_direct_inputs(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  occurrences : @host.ClientDirectAcquisitionOccurrences?,
  consumer : Int32,
  completed : String,
) -> @host.ClientEffectSourceUnitInputs? raise Error {
  guard occurrences is Some(occurrences) else { return None }
  let slots = @host.client_source_unit_slots(occurrences, consumer)
  if slots.is_empty() {
    return None
  }
  let held = self.retain_selected_effect_unit_source_receipts(
    run,
    captured,
    occurrences,
    slots[:],
    completed,
  )
  match
    held.prepare_completed_effect_direct_inputs(
      self.first,
      self._retained_plan,
      occurrences,
      slots[:],
    ) {
    Ok(Some(value)) => Some(value)
    Ok(None) => raise NativeLocalEffectProposalStop::ImportsUnavailable
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Evidence(issue)
  }
}

///|
// Match the complete Unit in the original compiler order. Other Units do
// not lend their Work or delay publication of this one.
fn original_model_artifact_members_current(
  unit : @infer.LocalModelUnitObservation,
  owner : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
) -> Bool {
  let stage = owner.graph.occurrence.stage
  let mut index = 0
  let mut selected = false
  for work in models {
    if work.graph.occurrence.stage != stage {
      continue
    }
    guard !work.closing &&
      !work.closed &&
      work.active is Some(active) &&
      work.local_observation is Some(actual) &&
      unit.members.get(index) is Some(original) &&
      physical_equal(actual, original) &&
      physical_equal(active, actual.held.owner) else {
      return false
    }
    index += 1
    selected = selected || physical_equal(work, owner)
  }
  selected && index == unit.members.length()
}

///|
// Both Result constructors borrow the exact same Native Model Works. Lock
// every member before funding can enter original Resource current callbacks.
fn NativeLocalFileEffectWork::issue_model_effect_unit_artifact(
  self : Self,
  held : NativeLocalEffectProposals,
  work : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  exported : @strategy.CapturedEffectLocalResultExport,
  definition : @host.ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  funding : @host.ClientEffectModelArtifactFunding?,
) -> Result[
  @host.ClientEffectLocalResultArtifact,
  @host.ClientEffectLocalResultArtifactIssue,
] {
  guard held.origin is Some(ModelAcquired(_, acquired, unit)) &&
    held.materials is Some(materials) else {
    return Err(ForeignOwner)
  }
  let current = () => {
    original_model_artifact_members_current(unit, work, models) &&
    @strategy.captured_effect_local_result_export_retained(
      held.inputs,
      exported,
    )
  }
  let stage = work.graph.occurrence.stage
  guard current() &&
    models.all(original_work => {
      original_work.graph.occurrence.stage != stage || !original_work.advancing
    }) else {
    return Err(ForeignOwner)
  }
  for original_work in models {
    if original_work.graph.occurrence.stage == stage {
      original_work.advancing = true
    }
  }
  defer (for original_work in models {
    if original_work.graph.occurrence.stage == stage {
      original_work.advancing = false
    }
  })
  let funding : @host.ClientEffectModelArtifactFunding? = funding.map(fund => {
    reserve_measurement: count => {
      current() && (fund.reserve_measurement)(count) && current()
    },
    reserve_bodies: bodies => {
      current() && (fund.reserve_bodies)(bodies) && current()
    },
  })
  let result = match held.model_result_import {
    None =>
      @infer.issue_original_local_model_unit_effect_artifact(
        unit,
        acquired,
        materials,
        held.inputs,
        exported,
        definition,
        receipt,
        16384,
        1024,
        20,
        funding,
      )
    Some((_, imported)) =>
      self.issue_imported_model_effect_unit_artifact(
        held, imported, exported, definition, receipt, funding,
      )
  }
  guard current() else { return Err(ForeignOwner) }
  result
}

///|
fn NativeLocalFileEffectWork::issue_imported_model_effect_unit_artifact(
  self : Self,
  held : NativeLocalEffectProposals,
  imported : @host.ClientEffectImportedEvidence,
  exported : @strategy.CapturedEffectLocalResultExport,
  definition : @host.ClientEffectLocalResultDefinition,
  receipt : @execution.CompletedRelationExportReceipt,
  funding : @host.ClientEffectModelArtifactFunding?,
) -> Result[
  @host.ClientEffectLocalResultArtifact,
  @host.ClientEffectLocalResultArtifactIssue,
] {
  guard held.publication_context is Some((observation, invocation, retention)) else {
    return Err(ForeignOwner)
  }
  let prepared = self._retained_prepared
  let admission = @host.client_effect_allowed_run_admission(self.first.allowed)
  let run_definition = self.first.definition
  if funding is Some(fund) {
    let result = @strategy.captured_effect_local_result_export_result(exported)
    let program = @checked.effect_program_static_checked_computation(
      @host.prepared_client_effect_computation_candidate(prepared),
    )
    // Distinct derived Relations are bounded by the checked input count.
    guard @checked.unit_result_import_count(
        program,
        @strategy.captured_effect_local_result_stage(result),
      )
      is Some(count) &&
      (fund.reserve_measurement)(count.to_int64()) else {
      return Err(Evidence(IssuanceEncoding))
    }
    let name = @execution.managed_result_occurrence_name(
      @strategy.captured_any_result_borrow_occurrence(
        @strategy.captured_effect_local_result_borrow(result),
      ),
    )
    let bodies = match
      @host.client_effect_imported_result_artifact_construction_geometry(
        prepared,
        held.inputs,
        imported,
        name,
        receipt,
        retention,
        admission,
        run_definition,
        invocation,
        observation,
        16384,
        1024,
        20,
      ) {
      Ok(bodies) => bodies
      Err(issue) => return Err(issue)
    }
    // The caller has already issued and retained the same Definition.
    // The common geometry includes it for callers that still need to issue it.
    guard bodies.get(0) is Some(("local_result_definition", _)) else {
      return Err(ForeignDefinition)
    }
    bodies.remove(0) |> ignore
    if !(fund.reserve_bodies)(bodies) {
      return Err(Evidence(IssuanceEncoding))
    }
  }
  @host.issue_imported_client_effect_local_result_artifact(
    prepared,
    held.inputs,
    exported,
    imported,
    definition,
    receipt,
    retention,
    admission,
    run_definition,
    invocation,
    observation,
    16384,
    1024,
    20,
  )
}
