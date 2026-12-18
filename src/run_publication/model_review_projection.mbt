///|
/// Project only the ordered call identities of the bound Model invocation.
/// The review carries no input values and grants no dispatch permission.
pub fn project_model_invocation_review(
  scope : BoundModelInvocationScope,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  guard contract_string_from_value(scope.input.value, "program_definition_cid")
    is Some(program) else {
    return Err(
      RunEvidenceReferenceMismatch("model_review.program_definition_cid"),
    )
  }
  let authoring_body = match
    write_model_review_body(max_wire_bytes, max_nodes, max_depth, fund, writer => {
      @encode.begin_object(writer)
      review_text(writer, "version", "actql-authoring-context/0.1")
      review_text(writer, "program_definition_cid", program)
      @encode.key(writer, "annotations")
      @encode.begin_array(writer)
      @encode.end_array(writer)
      @encode.end_object(writer)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let authoring = match
    seal_run_evidence_value(
      "authoring_context", authoring_body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let review_body = match
    write_model_review_body(max_wire_bytes, max_nodes, max_depth, fund, writer => {
      @encode.begin_object(writer)
      review_text(writer, "version", "actql-run-review-projection/0.1")
      review_text(
        writer,
        "prepared_invocation_cid",
        scope.admission.prepared.identity,
      )
      review_text(
        writer,
        "execution_context_cid",
        scope.admission.authorization_context_cid,
      )
      review_text(
        writer,
        "host_policy_cid",
        run_publication_host_policy(scope.admission),
      )
      @encode.key(writer, "approval_claims")
      @encode.begin_array(writer)
      @encode.string_value(writer, "invocation_scope_approved")
      @encode.end_array(writer)
      review_text(writer, "authoring_context_cid", authoring.identity)
      review_text(writer, "redaction_policy_cid", model_review_redaction_cid)
      review_text(writer, "sensitivity", "restricted")
      review_text(writer, "retention_class", "approval-evidence")
      @encode.key(writer, "encryption_required")
      @encode.bool_value(writer, true)
      review_text(
        writer,
        "expires_at",
        model_invocation_scope_valid_until(scope),
      )
      @encode.key(writer, "displayed_scope")
      @encode.begin_object(writer)
      review_text(writer, "model_invocation_scope_cid", scope.scope.identity)
      @encode.key(writer, "model_call_slot_cids")
      @encode.begin_array(writer)
      for slot in scope.slots {
        @encode.string_value(writer, slot.identity)
      }
      @encode.end_array(writer)
      @encode.end_object(writer)
      @encode.key(writer, "displayed_authoring_context")
      @encode.begin_array(writer)
      @encode.end_array(writer)
      @encode.end_object(writer)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  seal_run_evidence_value(
    "run_review_projection", review_body, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
fn write_model_review_body(
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund : ((Int32, Int32, Int32) -> Bool)?,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Result[String, RunEvidenceValueIssue] {
  try {
    if fund is Some(reserve) {
      let meter = @encode.measuring_writer(max_wire_bytes, max_nodes, max_depth)
      emit(meter)
      let (bytes, nodes, depth) = @encode.observed_writer_usage(meter)
      // The exact review body and its sealed copy overlap during admission.
      if bytes > (2147483647 - 128) / 2 ||
        nodes > (2147483647 - 2) / 2 ||
        !reserve(bytes * 2 + 128, nodes * 2 + 2, depth) {
        return Err(RunEvidenceEncoding)
      }
    }
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    emit(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(RunEvidenceEncoding)
  }
}

///|
let model_review_redaction_cid : String = "sha256:" +
  @sha.hex(
    b"{\"disclose\":\"scope-identities\",\"version\":\"actql-installed-model-review-redaction/0.1\"}",
  )
