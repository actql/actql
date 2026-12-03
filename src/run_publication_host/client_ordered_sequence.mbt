///|
/// The compiler uses the actual selected registry bodies, never a claimed
/// digest or an adapter-built reference table. Physical provider admission
/// and complete fragment evidence remain separate runtime obligations.
fn client_compiler_ordered_contract(
  limits : @execution.RegistryLimits,
) -> @execution.RegisteredOrderedContract? {
  guard parse_plan_identity_value(
      compiler_registered_body_wire(),
      limits.max_body_bytes,
      limits.max_body_nodes,
      limits.max_body_depth,
    )
    is Some(registry) &&
    parse_plan_identity_value(
      compiler_registered_values_wire(),
      limits.max_body_bytes,
      limits.max_body_nodes,
      limits.max_body_depth,
    )
    is Some(values) &&
    parse_plan_identity_value(
      compiler_registered_ordered_wire(),
      limits.max_body_bytes,
      limits.max_body_nodes,
      limits.max_body_depth,
    )
    is Some(ordered) &&
    @execution.admit_relation_registry(registry, values, limits)
    is Ok(contracts) else {
    return None
  }
  @execution.admit_ordered_contract(contracts, ordered, limits).to_option()
}

///|
/// Preserve the existing checked node serialization for every other step.
/// Only registered ordered params extend the logical Plan representation;
/// no executable-looking incomplete ordered node is emitted by the lowerer.
priv struct ClientSequenceEmission {
  sequence : @lower.PreparedSequence
  first : Int32
  end : Int32
  ordered : Array[(Int32, @execution.OrderedParams)]
}

///|
fn prepare_client_sequence_steps(
  sequence : @lower.PreparedSequence,
  first : Int32,
  end : Int32,
  physical : @execution.RegistryLimits,
) -> ClientSequenceEmission raise @encode.EncodeFailure {
  prepare_client_sequence_steps_owned(sequence, first, end, physical, None)
}

///|
fn prepare_client_sequence_steps_owned(
  sequence : @lower.PreparedSequence,
  first : Int32,
  end : Int32,
  physical : @execution.RegistryLimits,
  compiler_contracts : ClientCompilerContracts?,
  admit~ : (@execution.RegistryLimits) -> @execution.RegisteredOrderedContract? = client_compiler_ordered_contract,
) -> ClientSequenceEmission raise @encode.EncodeFailure {
  if first < 0 || end < first || end > @lower.sequence_count(sequence) {
    raise @encode.InvalidStructure
  }
  let mut contract : @execution.RegisteredOrderedContract? = None
  let ordered = []
  for step in first..<end {
    match @lower.sequence_step(sequence, step) {
      Some(@lower.RowStep(kernel)) if @lower.kernel_bindings(kernel)
        is Some(bindings) &&
        @lower.bindings_ordered(bindings) => {
        if contract is None {
          contract = match compiler_contracts {
            Some(original) => original.ordered
            None =>
              // Independent compilers still admit their selected immutable
              // bodies. Explicit installed absence never selects this path.
              admit({
                max_body_bytes: 100000,
                max_body_nodes: 10000,
                max_body_depth: 100,
              })
          }
        }
        guard contract is Some(selected) &&
          @lower.prepare_ordered_references(kernel, {
            max_references: physical.max_body_nodes,
            max_pointer_bytes: physical.max_body_bytes,
            max_work: physical.max_body_bytes,
            max_frames: physical.max_body_depth,
          })
          is Ok(references) else {
          raise @encode.InvalidStructure
        }
        ordered.push(
          (step, @execution.prepare_ordered_params(selected, references)),
        )
      }
      _ => ()
    }
  }
  { sequence, first, end, ordered, }
}

///|
fn emit_prepared_client_sequence_steps(
  input : ClientSequenceEmission,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_prepared_client_sequence_range(input, input.first, input.end, out)
}

///|
fn emit_prepared_client_sequence_range(
  input : ClientSequenceEmission,
  first : Int32,
  end : Int32,
  out : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  if first < input.first || end < first || end > input.end {
    raise @encode.InvalidStructure
  }
  let mut ordinal = 0
  while input.ordered.get(ordinal) is Some((step, _)) && step < first {
    ordinal += 1
  }
  @encode.begin_array(out)
  for step in first..<end {
    if input.ordered.get(ordinal) is Some((index, params)) && index == step {
      @execution.emit_ordered_kernel_node(params, out)
      ordinal += 1
    } else {
      @lower.emit_sequence_node(input.sequence, step, out)
    }
  }
  @encode.end_array(out)
}

///|
fn emit_client_sequence_steps(
  sequence : @lower.PreparedSequence,
  first : Int32,
  end : Int32,
  physical : @execution.RegistryLimits,
  out : @encode.Writer,
  compiler_contracts~ : ClientCompilerContracts? = None,
) -> Unit raise @encode.EncodeFailure {
  emit_prepared_client_sequence_steps(
    prepare_client_sequence_steps_owned(
      sequence, first, end, physical, compiler_contracts,
    ),
    out,
  )
}
