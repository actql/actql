///|
#export_name("clientNodeValuesPublicationOriginal")
pub fn client_node_values_publication_original(
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
) -> ClientNodeValuesPublication {
  {
    accepted: first.publication_original(),
    prepare_terminal: (_, _) => Ok(None),
  }
}

///|
#export_name("clientInstallNodeValuesPublisher")
pub fn client_install_node_values_publisher(
  publication : ClientNodeValuesPublication,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> AuthorizationAccount,
  current : () -> Bool,
  authorize : (String, String, String, String, String, String?) -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  @publication_host.install_client_local_node_values_publisher(
    publication.accepted,
    store,
    request,
    attempt,
    principal,
    connection,
    () => {
      match read_account().state {
        @authorization.Admitted(account) => Some(account)
        _ => None
      }
    },
    current,
    fact => {
      authorize(
        fact.stage,
        fact.namespace_id,
        fact.authority_scope_cid,
        fact.run_definition_cid,
        fact.publication_request_cid,
        fact.public_index_entry_cid,
      )
    },
  )
}

///|
#export_name("clientNodeEffectCaptureOriginal")
pub fn client_node_effect_capture_original(
  claim : ClientNodeValuesPhysicalClaim,
) -> @publication_host.ClientEffectCaptureOriginal? {
  claim.step.effect_capture_original()
}

///|
#export_name("clientInstallNodeEffectCapturePublisher")
pub fn client_install_node_effect_capture_publisher(
  capture : @publication_host.ClientEffectCaptureOriginal,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  principal : String,
  connection : String,
  read_account : () -> AuthorizationAccount,
  current : () -> Bool,
  authorize : (String, String, String, String, String, String?) -> Bool,
) -> Result[
  @publication.PublicationPublisherPort,
  @publication.PublicationPublisherIssue,
] {
  capture.install_publisher(
    store,
    request,
    attempt,
    principal,
    connection,
    () => {
      match read_account().state {
        @authorization.Admitted(account) => Some(account)
        _ => None
      }
    },
    current,
    fact => {
      authorize(
        fact.stage,
        fact.namespace_id,
        fact.authority_scope_cid,
        fact.run_definition_cid,
        fact.publication_request_cid,
        fact.public_index_entry_cid,
      )
    },
  )
}

///|
#export_name("clientCheckNodeValuesPublication")
pub fn client_check_node_values_publication(
  port : @publication.PublicationPublisherPort,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  authority : String,
  stage : String,
  index : @publication.PublicationContract?,
) -> Result[Unit, @publication.PublicationPublisherIssue] {
  let stage : @publication.PublicationPublisherStage = match stage {
    "request" => Request
    "commit" => Commit
    "return_committed" => ReturnCommitted
    _ => return Err(@publication.WrongContract)
  }
  port.check(request, attempt, authority, stage, index)
}
