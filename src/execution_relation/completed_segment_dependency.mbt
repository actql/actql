///|
// Data-only proof for a single-input checked segment. The real completion must
// retain the exact operation binding it consumed, not merely equal source rows.
// This issues no completion, reservation, Source permission or Model grant.
pub fn completed_output_matches_segment_input(
  output : CompletedOutput,
  input : ProducerRead,
) -> Bool {
  guard completed_output_available(output) &&
    producer_read_available(input) &&
    output.target is @pipeline.Step(terminal) &&
    input.bound.consumer_step is Some(first) &&
    first <= terminal &&
    producer_read_binding_matches_operation_input(
      input,
      @lower.sequence_owner(output.completion.sequence),
      first,
      0,
    ) else {
    return false
  }
  // Managed bounded chains re-admit their terminal representation. Their
  // terminal port bindings are not the segment's first external port. Compare
  // the retained original producer anchor, WITHOUT changing those bindings or
  // promoting a readmitted fact to pending-task completion evidence.
  for anchor in output.completion._producer_inputs {
    if physical_equal(anchor, input.bound) {
      return true
    }
  }
  false
}

///|
// Ownership-only bridge for the closed segment receiver. As with the existing
// input-anchor APIs, its trusted caller MUST supply the exact read given to the
// actual execution, never an equal-looking replacement. Preserve result identity,
// terminal receiving bindings, readmitted status and original liveness. This
// cannot manufacture success or authorize completion of a pending task.
pub fn retain_completed_segment_input(
  output : CompletedOutput,
  input : ProducerRead,
) -> CompletedOutput? {
  guard completed_output_available(output) &&
    producer_read_available(input) &&
    output.target is @pipeline.Step(terminal) &&
    input.bound.consumer_step is Some(first) &&
    first <= terminal &&
    producer_read_binding_matches_operation_input(
      input,
      @lower.sequence_owner(output.completion.sequence),
      first,
      0,
    ) else {
    return None
  }
  let anchors = output.completion._producer_inputs.copy()
  anchors.push(input.bound)
  let completion = { ..output.completion, _producer_inputs: anchors, }
  Some({ ..output, completion, })
}

///|
// The captured Source owner uses this predicate to compare its real original
// completion to a prepared operation read without exposing either raw value.
pub fn producer_read_matches_completed_output(
  input : ProducerRead,
  output : CompletedOutput,
) -> Bool {
  // The same immutable output already receives both current observations in
  // the occurrence check. Keep its post-callback check; a third observation
  // of that very object adds no binding or representation proof.
  if physical_equal(input.bound.output, output) {
    return completed_output_same_occurrence(output, input.bound.output)
  }
  producer_read_available(input) &&
  completed_output_same_occurrence(output, input.bound.output)
}

///|
/// Immutable provenance of an operation that has already completed. The
/// scheduler may clear its temporary ProducerRead slot after commit; the sealed
/// completion retains the exact consumed binding. This is not availability,
/// pending-task completion authority or permission to execute another operation.
pub fn completed_output_has_original_operation_input(
  output : CompletedOutput,
  original : CompletedOutput,
  input_index : Int32,
) -> Bool {
  guard output.target is @pipeline.Step(step) else { return false }
  for anchor in output.completion._producer_inputs {
    if anchor.consumer_step == Some(step) &&
      anchor.input_index == input_index &&
      completed_operation_consumed_anchor(output.completion, anchor) &&
      bound_producer_input_has_original_completion(anchor, original) {
      return true
    }
  }
  false
}

///|
fn bound_producer_input_has_original_completion(
  bound : BoundProducerInput,
  original : CompletedOutput,
) -> Bool {
  physical_equal(
    bound.output.completion.result_identity,
    original.completion.result_identity,
  ) &&
  bound.output.target == original.target
}

///|
/// Immutable ordinary input provenance retained by the already-started managed
/// task. This neither invokes its availability callback nor grants a new use.
pub fn managed_input_binding_has_original_completion(
  binding : ManagedInputBinding,
  original : CompletedOutput,
) -> Bool {
  match binding.ordinary {
    Some(input) =>
      bound_producer_input_has_original_completion(input.bound, original)
    None => false
  }
}

///|
fn completed_operation_consumed_anchor(
  completion : CompletedSequence,
  anchor : BoundProducerInput,
) -> Bool {
  !completion.readmitted &&
  completion.input_bindings.get(anchor.input_index) is Some(identity) &&
  physical_equal(anchor.identity, identity) &&
  physical_equal(anchor.receiver, @lower.sequence_owner(completion.sequence))
}

///|
// Internal Steps can only be followed while the same execution retains their
// completed outputs. An opaque retained representation exposes its one target.
fn completed_lineage_step_retained(
  completion : CompletedSequence,
  step : Int32,
) -> Bool {
  match completion.store {
    RetainedStore(_, target, _) | ImportedStore(_, target, _) =>
      target == @pipeline.Step(step)
    store =>
      step >= 0 &&
      step < @lower.sequence_count(completion.sequence) &&
      store.table_at(store.input_count() + step) is Some(_)
  }
}

///|
/// Follow the consumed ports of the selected output only. Another Result in
/// the same completion may have consumed a different input. The depth bounds
/// crossings between completions, and work also bounds the internal walk.
pub fn completed_output_has_original_input_ancestor(
  output : CompletedOutput,
  original : CompletedOutput,
  max_depth : Int32,
  max_work : Int32,
) -> Bool {
  if max_depth < 0 || max_work <= 0 {
    return false
  }
  let pending = [(output.completion, output.target, 0)]
  let mut work = max_work
  while pending.pop() is Some((completion, target, depth)) {
    if work == 0 {
      return false
    }
    work -= 1
    if target == original.target &&
      physical_equal(
        completion.result_identity,
        original.completion.result_identity,
      ) {
      return true
    }
    if completion.readmitted {
      continue
    }
    let prepared = @lower.bound_preparation(
      @lower.sequence_owner(completion.sequence),
    )
    let (step, node, count) = match target {
      @pipeline.Input(index) => (None, None, if index >= 0 { 1 } else { 0 })
      @pipeline.Step(index) => {
        guard @lower.node_at(prepared, index) is Some(node) else { continue }
        (Some(index), Some(node), @lower.node_input_count(node))
      }
    }
    for position in 0..<count {
      if work == 0 {
        return false
      }
      work -= 1
      let port = match target {
        @pipeline.Input(index) => index
        @pipeline.Step(_) => position
      }
      let mut anchored = false
      for anchor in completion._producer_inputs {
        if work == 0 {
          return false
        }
        work -= 1
        if anchor.consumer_step == step &&
          anchor.input_index == port &&
          completed_operation_consumed_anchor(completion, anchor) {
          anchored = true
          if depth < max_depth {
            pending.push(
              (anchor.output.completion, anchor.output.target, depth + 1),
            )
          }
          break
        }
      }
      // An independently supplied operation input must use its actual read.
      // With no such anchor, an exact internal dependency may have completed
      // in the same execution, or may reach its original Stage input.
      if anchored || node is None {
        continue
      }
      guard node is Some(node) &&
        @lower.node_input_target(node, position) is Some(prior) else {
        continue
      }
      match prior {
        @pipeline.Step(index) if !completed_lineage_step_retained(
            completion, index,
          ) => ()
        _ => pending.push((completion, prior, depth))
      }
    }
  }
  false
}
