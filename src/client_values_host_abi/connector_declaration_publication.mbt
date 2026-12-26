///|
#external
pub type ConnectorPublicationValue

///|
extern "js" fn complete_connector_publication_call(
  run : () -> @js_async.Promise[ConnectorPublicationValue],
  completed : (ConnectorPublicationValue) -> Unit,
  rejected : (ConnectorPublicationValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(run, completed, rejected) => Promise.resolve().then(run).then(completed, rejected)

///|
extern "js" fn connector_publication_failure(
  code : String,
) -> ConnectorPublicationValue =
  #|code => Object.assign(new Error(code), {code})

///|
extern "js" fn reject_connector_publication(
  cause : ConnectorPublicationValue,
) -> ConnectorPublicationValue = "cause => Promise.reject(cause)"

///|
extern "js" fn connector_publication_has_grant(
  value : ConnectorPublicationValue,
) -> Bool = "value => value !== undefined && value !== null"

///|
fn connector_publication_grant(
  value : ConnectorPublicationValue,
) -> ConnectorPublicationValue? {
  if connector_publication_has_grant(value) {
    Some(value)
  } else {
    None
  }
}

///|
async fn complete_connector_publication(
  call : () -> @js_async.Promise[ConnectorPublicationValue],
) -> Result[ConnectorPublicationValue, ConnectorPublicationValue] {
  let no_outcome = () => {
    connector_publication_failure("ConnectorPublicationPortWithoutOutcome")
  }
  let result = Ref(None)
  complete_connector_publication_call(
    call,
    value => result.val = Some(Ok(value)),
    cause => result.val = Some(Err(cause)),
  ).wait() catch {
    _ => return Err(no_outcome())
  }
  result.val.unwrap_or_else(() => Err(no_outcome()))
}

///|
/// Run a registered publisher over its original Site ports. The caller
/// supplies reviewed provider IO and receives the saved document only
/// after ownership has been returned or attached to the cleanup error.
#export_name("clientPublishConnectorDeclaration")
pub fn client_publish_connector_declaration(
  targets : FixedArray[String],
  authorize : (String) -> @js_async.Promise[ConnectorPublicationValue],
  send : (String, ConnectorPublicationValue) -> @js_async.Promise[
    ConnectorPublicationValue,
  ],
  observe : (String, ConnectorPublicationValue) -> @js_async.Promise[
    ConnectorPublicationValue,
  ],
  current : () -> @js_async.Promise[ConnectorPublicationValue],
  save : (FixedArray[ConnectorPublicationValue]) -> @js_async.Promise[
    ConnectorPublicationValue,
  ],
  close : () -> @js_async.Promise[ConnectorPublicationValue],
  retain : (ConnectorPublicationValue) -> @js_async.Promise[
    ConnectorPublicationValue,
  ],
) -> @js_async.Promise[ConnectorPublicationValue] {
  @js_async.Promise::from_async(() => {
    let plan : @source_publication.HttpDeclarationPublicationPorts[
      String,
      ConnectorPublicationValue,
      ConnectorPublicationValue,
      ConnectorPublicationValue,
      ConnectorPublicationValue,
      ConnectorPublicationValue,
    ] = {
      authorize: target => {
        complete_connector_publication(() => authorize(target)).map(
          connector_publication_grant,
        )
      },
      send: (target, grant) => {
        complete_connector_publication(() => send(target, grant))
      },
      observe: (target, receipt) => {
        complete_connector_publication(() => observe(target, receipt))
      },
      current: () => complete_connector_publication(current).map(_ => ()),
      save: observed => {
        complete_connector_publication(() => {
          save(FixedArray::from_array(observed))
        })
      },
      close: () => complete_connector_publication(close).map(_ => ()),
      retain: cause => complete_connector_publication(() => retain(cause)),
    }
    match
      @source_publication.publish_http_declaration(
        Array::from_fixed_array(targets)[:],
        plan,
        () => connector_publication_failure("ExecutionAuthorizationDenied"),
        (primary, _) => primary,
      ) {
      Ok(document) => document
      Err(cause) => reject_connector_publication(cause)
    }
  })
}
