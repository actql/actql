///|
#derive(Eq, Debug)
pub(all) enum RetentionLimit {
  InputBytes
  SourceNodes
  SourceDepth
  TreeNodes
  TreeDepth
  StringBytes
  TotalStringBytes
  Stages
}

///|
/// Retained sizes, not parsing work performed by a later reuse.
#derive(Eq, Debug)
pub(all) struct ProgramUsage {
  source : @source.ParseUsage
  tree : @wire.AdmissionUsage
  stages : Int32
}

///|
pub fn program_usage(program : Program) -> ProgramUsage {
  {
    source: program.source_usage,
    tree: @wire.admission_usage(program.body),
    stages: program.stages.length(),
  }
}

///|
/// Check current input restrictions without parsing, copying or revalidating
/// the stage envelope. Only an admitted Program can enter this path. This is
/// not semantic checking, and does not charge the original parse as new work.
pub fn validate_reuse(
  program : Program,
  limits : Limits,
) -> Result[Unit, SyntaxError] {
  check_usage(
    program_usage(program),
    limits,
    @wire.cursor_span(program.body).source_path,
  )
}

///|
fn check_usage(
  usage : ProgramUsage,
  limits : Limits,
  source_path : String,
) -> Result[Unit, SyntaxError] {
  if !valid_limits(limits) {
    return Err(InvalidLimits)
  }
  let exceeded = if usage.source.input_bytes > limits.source.max_input_bytes {
    Some(InputBytes)
  } else if usage.source.nodes > limits.source.max_nodes {
    Some(SourceNodes)
  } else if usage.source.depth > limits.source.max_depth {
    Some(SourceDepth)
  } else if usage.tree.nodes > limits.tree.max_nodes {
    Some(TreeNodes)
  } else if usage.tree.depth > limits.tree.max_depth {
    Some(TreeDepth)
  } else if usage.tree.largest_string_bytes > limits.tree.max_string_bytes {
    Some(StringBytes)
  } else if usage.tree.total_string_bytes > limits.tree.max_total_string_bytes {
    Some(TotalStringBytes)
  } else if usage.stages > limits.max_stages {
    Some(Stages)
  } else {
    None
  }
  match exceeded {
    Some(kind) => Err(RetentionLimit(kind, source_path~))
    None => Ok(())
  }
}

///|
/// Retained prefix limits use the same measurements as complete Programs.
pub fn prefix_usage(prefix : Prefix) -> ProgramUsage {
  {
    source: prefix.source_usage,
    tree: @wire.admission_usage(prefix.body),
    stages: prefix.stages.length(),
  }
}

///|
pub fn validate_prefix_reuse(
  prefix : Prefix,
  limits : Limits,
) -> Result[Unit, SyntaxError] {
  check_usage(
    prefix_usage(prefix),
    limits,
    @wire.cursor_span(prefix.body).source_path,
  )
}
