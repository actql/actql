///|
/// Generated from retained checked evidence, never from supplied artifact JSON.
/// Identity alone does not prove complete fragment admission.
priv struct RootArtifact {
  // Retain the checked owner, not only its serialized identity.
  _evidence : @lower.RootEvidence
  value : @identity.CanonicalValue
  cid : String
  bytes : Int32
  nodes : Int32
}

///|
pub(all) enum RootArtifactIssue {
  InvalidLimits
  OutputLimit
  GeneratedDecodeFailure
  CanonicalizationFailure
}

///|
fn prepare_root_artifact(
  evidence : @lower.RootEvidence,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RootArtifact, RootArtifactIssue] {
  if max_bytes < 0 || max_nodes < 1 || max_depth < 0 {
    return Err(InvalidLimits)
  }
  // Only our own bounded encoder output enters this codec adapter. The
  // temporary JSON is not used to resolve source, types, references or demand.
  let document = try {
    let out = @encode.writer(max_bytes, max_nodes, max_depth)
    @lower.emit_root_evidence(evidence, out)
    @encode.finish_document(out)
  } catch {
    _ => return Err(OutputLimit)
  }
  let artifact = match
    canonicalize_generated_artifact(document, max_bytes, max_nodes, max_depth) {
    Ok(artifact) => artifact
    Err(issue) => return Err(issue)
  }
  Ok({
    _evidence: evidence,
    value: artifact.value,
    cid: artifact.cid,
    bytes: artifact.bytes,
    nodes: artifact.nodes,
  })
}

///|
priv struct GeneratedArtifact {
  value : @identity.CanonicalValue
  cid : String
  bytes : Int32
  nodes : Int32
}

///|
/// Private adapter for bounded output of our typed emitters only. Never an
/// admission API for caller-supplied JSON or a replacement semantic checker.
fn canonicalize_generated_artifact(
  document : @encode.EncodedDocument,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[GeneratedArtifact, RootArtifactIssue] {
  // The writer already enforced depth while constructing this document.
  let json = @json.parse(@encode.document_text(document)) catch {
    _ => return Err(GeneratedDecodeFailure)
  }
  // UTF-16 units of strings/keys cannot exceed the already bounded UTF-8 JSON
  // bytes. The typed emitter has already checked identifier fields, while
  // JSON payload keys are exact data. Re-normalizing this mixed artifact would
  // collapse distinct payload keys or change the value bound by its identity.
  let value = @identity.from_json(
    json,
    max_nodes,
    max_depth,
    max_bytes,
    data_keys=true,
  ) catch {
    _ => return Err(CanonicalizationFailure)
  }
  let usage = try {
    let out = @encode.hashing_writer(max_bytes, max_nodes, max_depth)
    @identity.emit_value(value, out)
    @encode.finish_hash_usage(out)
  } catch {
    _ => return Err(OutputLimit)
  }
  Ok({ value, cid: "sha256:" + usage.0, bytes: usage.1, nodes: usage.2, })
}
