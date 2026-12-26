///|
/// These operations bind original physical files and the existing HTTP
/// transport. The publication supplies each signed metadata use.
pub(all) struct NativeLocalConnectorPublicationHttp[PhysicalIssue, Issue] {
  filesystem : @filesystem.LocalRootPrimitives
  crypto : @crypto.Library
  diagnostics : Int32
  runtime_cid : String
  open_journal : (String, String, Int64) -> Result[@sqlite.Database, Issue]
  read_ca : async (String, Int32) -> Result[Bytes, Issue] noraise
  prepare : (NativeLocalHttpSourcePhysical) -> NativeLocalHttpSourceTransport[
    PhysicalIssue,
  ]
  has_secret_resolver : Bool
  current : () -> Bool
  on_stop : (() -> Unit) -> () -> Unit
  refusal : (String) -> Issue
  transport_failure : (PhysicalIssue) -> Issue
}

///|
async fn[PhysicalIssue, Issue] NativeLocalPreparedConnectorPublication::send_metadata(
  self : Self,
  request : @connector_io.Request,
  occurrence : @local.InstalledHttpProfilePublicationOccurrence,
  ordinal : Int32,
  revision : String,
  command : @local.InstalledHttpSourceCommandCredential?,
  physical : NativeLocalConnectorPublicationHttp[PhysicalIssue, Issue],
  cleanup : NativeLocalHttpSourceCleanup,
  opened : Ref[@credential_resource.NativeSourceReadCredentialIssuer?],
) -> Result[@connector_io.Receipt, Issue] noraise {
  let refuse = physical.refusal
  let site = self.site
  let source = site.credential
  let current = physical.current
  guard current() &&
    (request.verb is Get || request.verb is Post) &&
    request.max_request_bytes >= request.body.length() &&
    request.max_response_bytes > 0 &&
    @connector_io.credential_request_headers(request.headers) is Ok(headers) &&
    @connector_io.credential_response_header_names(request.response_headers)
    is Some(response_headers) else {
    return Err(refuse("InvalidConnectorPublicationRequest"))
  }
  let ca = match site.ca_path {
    None => None
    Some(path) =>
      match (physical.read_ca)(path, 1024 * 1024) {
        Ok(bytes) => Some(bytes)
        Err(issue) => return Err(issue)
      }
  }
  let issuer = match opened.val {
    Some(issuer) => issuer
    None =>
      match self.open_metadata_issuer(physical, cleanup) {
        Ok(issuer) => {
          opened.val = Some(issuer)
          issuer
        }
        Err(issue) => return Err(issue)
      }
  }
  let dispatch = if ordinal == 0 {
    occurrence.dispatch_request_cid
  } else {
    http_source_binding_cid([
      occurrence.dispatch_request_cid,
      ordinal.to_string(),
      request.path,
    ])
  }
  let scope : @credential_resource.NativeCredentialScope = {
    principal: self.principal,
    namespace_id: source.namespace_id,
    environment: source.environment,
    site_key: source.site_key,
    site_generation: source.site_generation,
    runtime_bundle_cid: physical.runtime_cid,
    connector_registration: self.profile.registration,
    connector_revision: revision,
    resource_origin: site.origin,
    operation: request.operation,
    run_invocation_cid: occurrence.run_invocation_cid,
    task_attempt: 0,
    dispatch_request_cid: dispatch,
  }
  let verb : @http.NativeHttpMethod = if request.verb is Get {
    Get
  } else {
    Post
  }
  let operation : @credential_resource.NativeCredentialOperation = {
    operation: request.operation,
    resource_origin: site.origin,
    path: request.path,
    credential: match site.secret {
      File(path) => SecretFile(path)
      _ => HostResolver
    },
    verb,
    max_request_bytes: request.max_request_bytes,
    request_headers: Some(headers),
    response_headers: Some(response_headers),
  }
  guard issuer.prepare(scope, 1) is Ok(held) else {
    return Err(refuse("ConnectorPublicationCredentialUnavailable"))
  }
  let grant = held.grant()
  guard @credential_resource.install_native_remote_credential_exchange_service(
      issuer.database,
      [operation],
      _ => current(),
      (claimed, use_id, _) => {
        if !physical_equal(claimed, grant) {
          return Err(AccessDenied)
        }
        held.retain_for_use(use_id, verb=Some(verb))
      },
      _ => Ok(()),
    )
    is Ok(service) else {
    return Err(refuse("ConnectorPublicationCredentialUnavailable"))
  }
  let transport = (physical.prepare)({
    origin: site.origin,
    secret: site.secret,
    command: if site.secret is Resolver && !physical.has_secret_resolver {
      command
    } else {
      None
    },
    key_pair: None,
    authentication: @connector_io.rest_bearer_auth(),
    ca,
    max_response_bytes: request.max_response_bytes,
    max_secret_bytes: @host.client_standard_program_preparation_limits().checking.input.tree.max_string_bytes,
  })
  let access : NativeLocalHttpSourceAccess = {
    live: current,
    current,
    owner: Publication(physical.on_stop),
  }
  let token : Ref[NativeLocalHttpSourceToken?] = Ref(None)
  cleanup.retain(() => {
    clear_native_local_http_source_token(token)
    ignore(held.returned(verb))
    true
  })
  cleanup.retain(transport.close)
  let send = native_local_http_source_send(transport, scope, access, token)
  let exchange = native_local_http_source_exchange(
    service,
    grant,
    scope,
    operation,
    ExactPath,
    current,
    send,
    // A named Source observation records an absent resource in its Catalog.
    allow_missing_target=self.plan is Observed(_, None),
  )
  let response = exchange(request, 0, current, _ => ())
  if !(transport.finish)() {
    return Err(refuse("ConnectorPublicationCleanupPending"))
  }
  clear_native_local_http_source_token(token)
  response
  .map(value => value.0.response)
  .map_err(issue => {
    match issue {
      Credential(PossiblySent(issue)) | Credential(DefinitelyNotSent(issue)) =>
        match issue {
          @credential_resource.CredentialExchangePhysical(cause) =>
            (physical.transport_failure)(cause)
          _ => refuse("InstalledSourcePublicationUnavailable")
        }
      _ => refuse("InstalledSourcePublicationUnavailable")
    }
  })
}

///|
fn[PhysicalIssue, Issue] NativeLocalPreparedConnectorPublication::open_metadata_issuer(
  self : Self,
  physical : NativeLocalConnectorPublicationHttp[PhysicalIssue, Issue],
  cleanup : NativeLocalHttpSourceCleanup,
) -> Result[@credential_resource.NativeSourceReadCredentialIssuer, Issue] {
  let site = self.site
  let original = site.credential
  let unavailable = () => {
    (physical.refusal)("ConnectorPublicationCredentialUnavailable")
  }
  guard site.public_key_path is None &&
    cleanup.open_named_file(
      original.signing_key_path,
      physical.diagnostics,
      true,
      Some(physical.filesystem),
    )
    is Ok((parent, file)) &&
    parent.adopt_private_file_projection(file) is Ok(key) &&
    physical.crypto.project_original_ed25519_public_spki(key, None, close => {
      cleanup.retain(close)
    })
    is Ok(public_key_pem) else {
    return Err(unavailable())
  }
  (physical.open_journal)(
    original.journal_root,
    "connector-publication.sqlite3",
    8L * 1024L * 1024L,
  ).bind(database => {
    cleanup.retain(() => database.close_checked() is Ok(_))
    guard admit_connector_publication_journal(database) is Ok(_) else {
      return Err(unavailable())
    }
    @credential_resource.bind_native_source_read_original_key(
      database,
      physical.crypto,
      {
        issuer_authority: original.issuer,
        key_id: original.signing_key,
        public_key_pem,
        admit_new_grants: true,
      },
      key,
    )
    .map(pair => {
      cleanup.retain(pair.1)
      pair.0
    })
    .map_err(_ => unavailable())
  })
}

///|
/// A dedicated publication credential Journal has no Run admission. Admit
/// the canonical catalog or initialize a pristine file in one owner Write.
fn admit_connector_publication_journal(
  database : @sqlite.Database,
) -> Result[Unit, @sqlite.NativeSqliteIssue] {
  database
  .begin_journal_write()
  .map_err(failure => failure.issue)
  .bind(_ => {
    if database.read_local_journal_catalog() is Err(_) &&
      database.initialize_local_journal_catalog() is Err(issue) {
      ignore(database.rollback_journal_write())
      return Err(issue)
    }
    database.commit_journal_write().map_err(failure => failure.primary.issue)
  })
}
