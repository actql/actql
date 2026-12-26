///|
extern "js" fn connector_publication_test_resolve(
  value : ConnectorPublicationValue,
) -> @js_async.Promise[ConnectorPublicationValue] = "value => Promise.resolve(value)"

///|
extern "js" fn connector_publication_test_reject(
  value : ConnectorPublicationValue,
) -> @js_async.Promise[ConnectorPublicationValue] = "value => Promise.reject(value)"

///|
extern "js" fn connector_publication_test_code(
  value : ConnectorPublicationValue,
) -> String = "value => value.code"

///|
async test "the publication ABI returns the transport failure with its same pending Site" {
  let calls : Array[String] = []
  let fault = connector_publication_failure("transport lost")
  let value = client_publish_connector_declaration(
    ["account", "opportunity"],
    target => {
      calls.push("allow " + target)
      connector_publication_test_resolve(fault)
    },
    (target, _) => {
      calls.push("send " + target)
      connector_publication_test_resolve(fault)
    },
    (target, receipt) => {
      calls.push("observe " + target)
      connector_publication_test_reject(receipt)
    },
    () => abort("failed transport must not reach the commit check"),
    _ => abort("failed transport must not publish"),
    () => {
      calls.push("close")
      connector_publication_test_reject(fault)
    },
    cause => {
      calls.push("retain " + connector_publication_test_code(cause))
      connector_publication_test_resolve(cause)
    },
  )
  let failed = Ok(value.wait()) catch { _ => Err(()) }
  assert_true(failed is Err(_))
  assert_eq(calls, [
    "allow account", "allow opportunity", "send account", "observe account", "close",
    "retain transport lost",
  ])
}
