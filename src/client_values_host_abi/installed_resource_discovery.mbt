///|
#external
pub type InstalledResourceDiscoveryAuthority

///|
extern "js" fn installed_resource_discovery_authority(
  principal : String,
  visible : (String, String) -> Result[Bool, String],
  select : (String, FixedArray[String?]) -> Int32,
  peek : (InstalledResourcePeekRequest) -> @js_async.Promise[
    InstalledResourcePeekReply,
  ],
) -> InstalledResourceDiscoveryAuthority =
  #|(principal, visible, select, peek) => ({principal, visible, select, peek})

///|
priv enum InstalledResourceDiscoveryCaller {
  Local(@host.ClientLocalConnectionLease)
  Https(String, () -> Bytes?)
}

///|
fn InstalledLocalRuntime::resource_discovery_authority(
  self : Self,
  caller : InstalledResourceDiscoveryCaller,
) -> Result[InstalledResourceDiscoveryAuthority, String] {
  guard self.journal is Some(journal) else {
    return Err("ClientConnectionDenied")
  }
  let principal = match caller {
    Local(connection) => {
      guard connection.is_open() &&
        journal.with_original_read(_ => {
          journal.local_resource_principal_in_original_read()
        })
        is Ok(Some(principal)) else {
        return Err("ClientConnectionDenied")
      }
      principal
    }
    Https(principal, _) => {
      guard self.configured_https_scope is Some(_) &&
        journal.accepts_configured_https_peer("remote", principal) else {
        return Err("ClientConnectionDenied")
      }
      principal
    }
  }
  let authorize = (connection, resource) => {
    match caller {
      Local(lease) => {
        guard lease.is_open() else { return Err("ClientConnectionDenied") }
        journal
        .authorize_in_original_read({
          principal,
          connection,
          resource,
          operation: "read",
        })
        .map(outcome => outcome is @authorization.Allow(_))
        .map_err(_ => "ResourceDiscoveryDenied")
      }
      Https(_, account) =>
        journal
        .configured_https_check_subject_in_original_read(principal, account())
        .map(subject => (subject.visible)(connection, resource))
        .map_err(_ => "ResourceDiscoveryDenied")
    }
  }
  Ok(
    installed_resource_discovery_authority(
      principal,
      (connection, resource) => {
        journal
        .with_original_read(_ => authorize(connection, resource))
        .map_err(_ => "ResourceDiscoveryDenied")
        .bind(value => value)
      },
      @installed_host.native_local_discovery_source_index,
      request => {
        @js_async.Promise::from_async(() => {
          self.peek_resource(principal, authorize, request)
        })
      },
    ),
  )
}

///|
#export_name("clientInstalledLocalResourceDiscovery")
pub fn client_installed_local_resource_discovery(
  lease : InstalledLocalSdkLease,
) -> Result[InstalledResourceDiscoveryAuthority, String] {
  lease.original.resource_discovery_authority(Local(lease.connection))
}

///|
#export_name("clientInstalledConfiguredHttpsResourceDiscovery")
pub fn client_installed_configured_https_resource_discovery(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
) -> Result[InstalledResourceDiscoveryAuthority, String] {
  original.resource_discovery_authority(Https(principal, account))
}

///|
#external
priv type InstalledResourcePeekRequest

///|
#external
priv type InstalledResourcePeekReply

///|
extern "js" fn InstalledResourcePeekRequest::read(
  self : Self,
  decode : (String, String, FixedArray[String], Double, Double) -> Unit,
) -> Unit =
  #|(input, decode) => decode(input.resourceConnection, input.resource, input.fields, input.maxRows, input.maxBytes)

///|
extern "js" fn InstalledResourcePeekRequest::live(self : Self) -> Bool =
  #|input => !input.signal?.aborted

///|
extern "js" fn InstalledResourcePeekRequest::on_stop(
  self : Self,
  stop : () -> Unit,
) -> () -> Unit =
  #|(input, stop) => {
  #|  const signal = input.signal;
  #|  if (signal?.aborted) stop();
  #|  else signal?.addEventListener('abort', stop, {once: true});
  #|  return () => signal?.removeEventListener('abort', stop);
  #|}

///|
extern "js" fn installed_resource_peek_ok(
  connection : String,
  resource : String,
  fields : FixedArray[String],
  observation_cid : String,
  rows_json : String,
  limited : Bool,
) -> InstalledResourcePeekReply =
  #|(resourceConnection, resource, fields, observationCid, rowsJson, limited) =>
  #|  ({ok: true, value: {resourceConnection, resource, fields, observationCid, rowsJson, limited}})

///|
extern "js" fn installed_resource_peek_refused(
  code : String,
  violation : String?,
) -> InstalledResourcePeekReply =
  #|(code, violation) => ({ok: false, code, violation})

///|
async fn InstalledLocalRuntime::peek_resource(
  self : Self,
  principal : String,
  authorize : (String, String) -> Result[Bool, String],
  request : InstalledResourcePeekRequest,
) -> InstalledResourcePeekReply {
  let decoded : Ref[(String, @client.InstalledDiscoveryQueryRequest)?] = Ref(
    None,
  )
  request.read((connection, resource, fields, rows, bytes) => {
    if rows.to_int().to_double() == rows && bytes.to_int().to_double() == bytes {
      decoded.val = Some(
        (
          connection,
          {
            resource,
            fields: Array::from_fixed_array(fields),
            max_rows: rows.to_int(),
            max_bytes: bytes.to_int(),
            max_nodes: 10000,
          },
        ),
      )
    }
  })
  guard decoded.val is Some((connection, input)) else {
    return installed_resource_peek_refused("InvalidClientRequest", None)
  }
  match
    @installed_host.native_local_peek_http_resource(
      self.http_discoveries[:],
      principal,
      connection,
      input,
      size => self.crypto.random_bytes(size).to_option(),
      (connection, resource) => authorize(connection, resource) is Ok(true),
      () => request.live(),
      stop => request.on_stop(stop),
    ) {
    Ok(display) =>
      installed_resource_peek_ok(
        connection,
        input.resource,
        FixedArray::from_array(input.fields),
        display.observation_cid,
        display.rows_json,
        display.limited,
      )
    Err(refusal) =>
      installed_resource_peek_refused(refusal.code, refusal.violation)
  }
}
