///|
/// Explicit enforcement configuration for a checked fragment. Immutable and
/// reusable; every execution obtains fresh counters. Not an input-proof token.
struct FragmentRuntimeContext {
  fragment : CheckedFragment
  kernel : @lower.PreparedKernel
  limits : LogicalLimits
  funded_live_ceiling : Int64
  physical : RegistryLimits
  root_result_bytes : Int64?
  all_expression_roots : Bool
  query_time : @publication.QueryEvaluationTime?
}

///|
pub(all) enum FragmentRuntimeIssue {
  InvalidLimits
  ExceedsRequest
  KernelMismatch
  Logical(LogicalBudgetIssue)
  Capability(BackendCapabilityIssue)
}

///|
fn prepare_fragment_runtime_context(
  fragment : CheckedFragment,
  limits : LogicalLimits,
  physical : RegistryLimits,
) -> Result[FragmentRuntimeContext, FragmentRuntimeIssue] {
  if validate_logical_limits(limits) is Err(_) ||
    physical.max_body_bytes < 0 ||
    physical.max_body_nodes < 0 ||
    physical.max_body_depth < 0 {
    return Err(InvalidLimits)
  }
  let request = fragment.candidate.material.request.request
  let (rows, bytes) = @lower.fragment_request_ceilings(request)
  if limits.max_input_rows > rows || limits.max_value_bytes > bytes {
    return Err(ExceedsRequest)
  }
  let declared = @lower.fragment_request_row_limits(request)
  if declared is Some(declared) {
    if limits.max_input_rows > declared.max_input_rows ||
      limits.max_value_bytes > declared.max_value_bytes ||
      limits.max_live_value_bytes > declared.max_live_value_bytes ||
      limits.max_work > declared.max_work {
      return Err(ExceedsRequest)
    }
  }
  let roots = @lower.fragment_pipeline_roots(
    @lower.fragment_request_pipeline(request),
  )
  let (start, end) = @lower.root_step_range(roots)
  if end != start + 1 {
    return Err(KernelMismatch)
  }
  guard @lower.sequence_step(@lower.root_sequence(roots), start)
    is Some(@lower.RowStep(kernel)) else {
    return Err(KernelMismatch)
  }
  match check_backend_capabilities(roots, physical.max_body_nodes) {
    Err(issue) => return Err(Capability(issue))
    Ok(_) => ()
  }
  Ok({
    fragment,
    kernel,
    limits,
    funded_live_ceiling: declared
    .map(value => value.max_live_value_bytes)
    .unwrap_or(9223372036854775807L),
    physical,
    root_result_bytes: None,
    all_expression_roots: false,
    query_time: None,
  })
}

///|
/// Narrow live bytes on a funded task independently of its initial quote.
/// Explicit Fragment request ceilings may further narrow the same guard.
pub fn constrain_fragment_funded_live_bytes(
  context : FragmentRuntimeContext,
  maximum : Int64,
) -> Result[FragmentRuntimeContext, FragmentRuntimeIssue] {
  if maximum < 0L {
    return Err(InvalidLimits)
  }
  Ok({
    ..context,
    funded_live_ceiling: Int64::min(context.funded_live_ceiling, maximum),
  })
}

///|
fn fragment_runtime_for_kernel(
  context : FragmentRuntimeContext,
  kernel : @lower.PreparedKernel,
  growth~ : WorkspaceGrowth? = None,
) -> Result[LogicalBudget, FragmentRuntimeIssue] {
  if !physical_equal(context.kernel, kernel) {
    return Err(KernelMismatch)
  }
  let limits = if growth is Some(working) {
    let request = context.fragment.candidate.material.request.request
    let (_, maximum) = @lower.fragment_request_ceilings(request)
    {
      ..context.limits,
      max_value_bytes: @lower.fragment_request_row_limits(request)
      .map(declared => declared.max_value_bytes)
      .unwrap_or(maximum),
      max_live_value_bytes: Int64::min(
        context.funded_live_ceiling,
        working.live_ceiling,
      ),
    }
  } else {
    context.limits
  }
  match
    logical_budget(
      limits,
      if growth is Some(_) {
        Int32::max(
          context.physical.max_body_bytes,
          Int64::min(limits.max_value_bytes, 2147483647L).to_int(),
        )
      } else {
        context.physical.max_body_bytes
      },
      context.physical.max_body_nodes,
      context.physical.max_body_depth,
      root_result_bytes=context.root_result_bytes,
      all_expression_roots=context.all_expression_roots,
      growth~,
    ) {
    Ok(budget) => Ok(budget)
    Err(issue) => Err(Logical(issue))
  }
}
