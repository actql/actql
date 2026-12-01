///|
struct ClientNodeLocalPublicationCommit {
  mut original : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
  )?
  schemas : Array[String]
}

///|
fn node_local_commit_originals_match(
  preparation : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  bindings : Array[@publication.PublicationContract],
) -> Bool {
  for ordinal, binding in bindings {
    guard preparation.view_binding(view, ordinal) is Ok(original) &&
      physical_equal(original, binding) else {
      return false
    }
  }
  preparation.view_binding(view, bindings.length()) is Err(_)
}

///|
/// Keep the existing funded live Program validation open while the same view
/// supplies the Store Write and, if needed, one exact read-only confirmation.
#export_name("clientWithNodeLocalPublicationCommit")
pub fn client_with_node_local_publication_commit(
  validation : @client_local_host.ClientProgramValidation,
  schemas : Array[String],
  sealed_bindings : Array[@publication.PublicationContract],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  consume : (
    ClientNodeLocalPublicationCommit,
    String,
    String,
    String,
    String,
    String,
    Bytes,
    String,
  ) -> Bool,
) -> Result[Unit, @client_local_host.ClientProgramValidationIssue] {
  @client_local_host.with_program_commit_checker(validation, preparation => {
    let view = match preparation.finish_view() {
      Ok(view) => view
      Err(issue) => return Err(issue)
    }
    let plan = { original: Some((preparation, view)), schemas: schemas.copy(), }
    let accepted = schemas.length() == sealed_bindings.length() &&
      node_local_commit_originals_match(preparation, view, sealed_bindings) &&
      preparation.view_contract(view, 7) is Ok(index) &&
      @publication.project_public_index_read(index) is Ok(scope) &&
      @publication.publication_store_index_row(
        index, max_wire_bytes, max_nodes, max_depth,
      )
      is Ok((key, pointer)) &&
      consume(
        plan,
        key,
        scope.namespace_id,
        scope.authority_scope_cid,
        scope.run_definition_cid,
        @publication.publication_contract_identity(index),
        pointer,
        @publication.publication_contract_json(index),
      )
    plan.original = None
    let release = preparation.release_view(view)
    if accepted {
      release
    } else {
      Err(@publication.CommitReferenceMismatch("store.original_commit"))
    }
  })
}

///|
/// The same admitted view supplies both Write and exact read-back rows. The
/// borrowed Host callback does not keep a second metadata array or re-issue it.
#export_name("clientVisitNodeLocalPublicationCommitRows")
pub fn client_visit_node_local_publication_commit_rows(
  original : ClientNodeLocalPublicationCommit,
  visit : (String, String, Bytes, Bool) -> Bool,
) -> Result[Unit, @publication.PublicationCommitIssue] {
  guard original.original is Some((preparation, view)) else {
    return Err(@publication.CommitEncoding)
  }
  preparation.visit_store_commit_rows(view, original.schemas, visit)
}
