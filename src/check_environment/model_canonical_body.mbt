///|
fn read_canonical_model_body(
  bytes : Bytes,
  limits : Limits,
  max_work : Int32,
) -> Result[
  (@decode.Cursor, ModelTaskBudget, (String, Int32, Int32)),
  ModelTaskIssue,
] {
  if limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_depth < 0 ||
    max_work < 0 {
    return Err({ kind: InvalidLimits, source: None, })
  }
  if bytes.length() > limits.max_bytes {
    return Err({ kind: BodyLimit, source: None, })
  }
  if bytes.length() > max_work {
    return Err({ kind: WorkLimit, source: None, })
  }
  let tree = match
    @source.parse_json_bytes(bytes, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(issue) =>
      return Err({
        kind: match issue.issue {
          InputLimit | NodeLimit | DepthLimit => BodyLimit
          _ => InvalidBody
        },
        source: None,
      })
  }
  let root = match
    @decode.admit(tree, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    }) {
    Ok(value) => value
    Err(_) => return Err({ kind: BodyLimit, source: None, })
  }
  let budget : ModelTaskBudget = {
    limits: {
      bodies: limits,
      contracts: { max_nodes: 0, max_depth: 0, max_text_bytes: 0, },
      max_work,
    },
    work: bytes.length(),
    contract_nodes: 0,
    contract_text: 0,
  }
  try {
    model_task_charge(budget, bytes.length(), root)
    let extent = hash(root, limits, false) catch {
      _ => model_task_fail(InvalidBody, root)
    }
    if extent.0 != "sha256:" + @sha.hex(bytes) {
      model_task_fail(InvalidBody, root)
    }
    Ok((root, budget, extent))
  } catch {
    ModelTaskStop(issue) => Err(issue)
  }
}
