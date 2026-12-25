///|
#external
pub type NodeSourceDeclarationSelection

///|
extern "js" fn node_source_declaration_profile_wire(
  selection : NodeSourceDeclarationSelection,
) -> String = "selection => selection.profileWire"

///|
extern "js" fn node_source_declaration_binding(
  selection : NodeSourceDeclarationSelection,
) -> NodeRunRequestValue = "selection => selection.binding"

///|
extern "js" fn node_source_declaration_own_fields(
  value : NodeRunRequestValue,
) -> NodeRunRequestValue = "value => value === null || typeof value !== 'object' ? undefined : Object.getOwnPropertyDescriptors(value)"

///|
extern "js" fn node_source_declaration_field_matches(
  binding : NodeRunRequestValue,
  fields : NodeRunRequestValue,
  name : String,
) -> Bool =
  #|(binding, fields, name) => {
  #|  const observed = fields[name];
  #|  const original = binding.originals[name];
  #|  return observed === undefined ? original === undefined
  #|    : Object.hasOwn(observed, 'value') && observed.value === original;
  #|}

///|
fn node_source_declaration_issue(
  issue : @source_publication.SourceDeclarationPublicationIssue,
) -> String {
  match issue {
    Closed => "InstalledSourcePublicationClosed"
    ForeignBinding => "ForeignInstalledSourcePublicationBinding"
    ChangedProfile => "InstalledSourcePublicationChanged"
  }
}

///|
#export_name("clientOpenSourceDeclarationPublication")
pub fn client_open_source_declaration_publication(
  request_id : String,
) -> @source_publication.SourceDeclarationPublication[NodeRunRequestValue] {
  @source_publication.new_source_declaration_publication(request_id)
}

///|
#export_name("clientSourceDeclarationPublicationId")
pub fn client_source_declaration_publication_id(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
) -> String {
  request.request_id()
}

///|
#export_name("clientRequireSourceDeclarationPublication")
pub fn client_require_source_declaration_publication(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
  before_check : () -> Unit,
  observed : NodeRunRequestValue,
) -> String {
  let current = request.require_current(before_check, binding => {
    let fields = node_source_declaration_own_fields(observed)
    !node_run_request_missing(fields) &&
    @source_publication.source_declaration_bindings_match(name => {
      node_source_declaration_field_matches(binding, fields, name)
    })
  })
  match current {
    Ok(_) => ""
    Err(issue) => node_source_declaration_issue(issue)
  }
}

///|
#export_name("clientObserveSourceDeclarationProfile")
pub fn client_observe_source_declaration_profile(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
  profile_wire : String,
) -> String {
  match request.observe_profile(profile_wire) {
    Ok(_) => ""
    Err(issue) => node_source_declaration_issue(issue)
  }
}

///|
#export_name("clientInvalidateSourceDeclarationObservation")
pub fn client_invalidate_source_declaration_observation(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
) -> Unit {
  request.observation_failed()
}

///|
#export_name("clientRetireSourceDeclarationPublication")
pub fn client_retire_source_declaration_publication(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
) -> Unit {
  request.retire()
}

///|
async fn[T] await_node_source_declaration(
  action : () -> @js_async.Promise[T],
) -> Result[T, @node_journal.HostError] noraise {
  let unavailable = @node_journal.coded_error(
    node_source_declaration_issue(Closed),
  )
  @node_journal.await_value(action, error => error, unavailable) catch {
    _ => Err(unavailable)
  }
}

///|
extern "js" fn reject_node_source_declaration(
  cause : @node_journal.HostError,
) -> NodeRunRequestValue = "cause => Promise.reject(cause)"

///|
#export_name("clientRunSourceDeclarationPublication")
pub fn client_run_source_declaration_publication(
  request : @source_publication.SourceDeclarationPublication[
    NodeRunRequestValue,
  ],
  prepare : () -> @js_async.Promise[NodeSourceDeclarationSelection],
  publish : (NodeRunRequestValue) -> @js_async.Promise[NodeRunRequestValue],
  observe : (NodeRunRequestValue) -> @js_async.Promise[Unit],
) -> @js_async.Promise[NodeRunRequestValue] {
  @js_async.Promise::from_async(() => {
    let outcome = request.execute(
      () => {
        await_node_source_declaration(prepare).map(selection => {
          (
            node_source_declaration_profile_wire(selection),
            node_source_declaration_binding(selection),
          )
        })
      },
      binding => await_node_source_declaration(() => publish(binding)),
      binding => await_node_source_declaration(() => observe(binding)),
      () => @node_journal.coded_error(node_source_declaration_issue(Closed)),
    )
    match outcome {
      Ok(value) => value
      Err(cause) => reject_node_source_declaration(cause)
    }
  })
}

///|
/// Project the common HTTP Site for the physical publication adapter.
#export_name("clientSourcePublicationHttpSite")
pub fn client_source_publication_http_site(
  wire : String,
  version : String,
  provider_fields : FixedArray[String],
) -> String? {
  let extent = 1024 * 1024
  let nodes = 8192
  let depth = 32
  guard @source.parse_json(wire, {
      max_input_bytes: extent,
      max_nodes: nodes,
      max_depth: depth,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: nodes,
      max_depth: depth,
      max_string_bytes: extent,
      max_total_string_bytes: extent,
    })
    is Ok(cursor) &&
    @client_local_host.admit_installed_http_source_site_with_fields(
      cursor,
      version,
      provider_fields.iter().collect(),
    )
    is Ok(site) &&
    site.secret is Environment(environment) &&
    site.public_key_path is None else {
    return None
  }
  let credential = site.credential
  let fields = Map([])
  for name in provider_fields {
    if @decode.lookup_original_field(cursor, name).bind(value => {
        @decode.text(value).to_option()
      })
      is Some(text) {
      fields[name] = Json::string(text)
    }
  }
  let document : Map[String, Json] = {
    "version": Json::string(version),
    "apiOrigin": Json::string(site.origin),
    "credentialAuthorityId": Json::string(credential.issuer),
    "credentialKeyId": Json::string(credential.signing_key),
    "credentialPrivateKeyPath": Json::string(credential.signing_key_path),
    "environment": Json::string(credential.environment),
    "journalRoot": Json::string(credential.journal_root),
    "namespaceId": Json::string(credential.namespace_id),
    "siteGeneration": Json::number(credential.site_generation.to_double()),
    "siteKey": Json::string(credential.site_key),
    "tokenEnvironment": Json::string(environment),
  }
  if site.ca_path is Some(path) {
    document["caPath"] = Json::string(path)
  }
  Some(
    Json::object({
      "document": Json::object(document),
      "fields": Json::object(fields),
    }).stringify(),
  )
}

///|
#external
pub type HttpSourcePublicationPorts

///|
#external
pub type HttpSourcePublicationValue

///|
#external
priv type HttpSourcePublicationDecision

///|
async fn[T] await_http_source_publication(
  port : ((T) -> Unit, (@node_journal.HostError) -> Unit) -> @js_async.Promise[
    Unit,
  ],
) -> Result[T, @node_journal.HostError] {
  try! @node_journal.await_host(
    port,
    cause => cause,
    @node_journal.coded_error("SourcePublicationPortWithoutOutcome"),
  )
}

///|
extern "js" fn HttpSourcePublicationPorts::authorize(
  self : Self,
  done : (Bool, HttpSourcePublicationDecision) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, done, refused) => Promise.resolve().then(() => ports.authorize())
  #|  .then(decision => done(decision?.action === "dispatch", decision)).catch(refused)

///|
extern "js" fn HttpSourcePublicationPorts::send(
  self : Self,
  decision : HttpSourcePublicationDecision,
  done : (Bool, Int32, Bytes, String) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, decision, done, refused) => Promise.resolve().then(() => ports.send(decision))
  #|  .then(({response, nonce}) => done(response.accepted, response.statusCode, response.body, nonce)).catch(refused)

///|
extern "js" fn HttpSourcePublicationPorts::save(
  self : Self,
  value : HttpSourcePublicationValue,
  nonce : String,
  done : (HttpSourcePublicationValue) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, value, nonce, done, refused) => Promise.resolve()
  #|  .then(() => ports.save(value.bytes, nonce)).then(() => done(value.document)).catch(refused)

///|
extern "js" fn HttpSourcePublicationPorts::observe(
  self : Self,
  accepted : Bool,
  status : Int32,
  body : Bytes,
  done : (HttpSourcePublicationValue) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, accepted, status, body, done, refused) => Promise.resolve()
  #|  .then(() => ports.observe(accepted, status, body)).then(done, refused)

///|
extern "js" fn HttpSourcePublicationPorts::close(
  self : Self,
  done : (Unit) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(ports, done, refused) => Promise.resolve().then(() => ports.close()).then(done, refused)"

///|
extern "js" fn HttpSourcePublicationPorts::retain(
  self : Self,
  cause : @node_journal.HostError,
  done : (@node_journal.HostError) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(ports, cause, done, refused) => Promise.resolve().then(() => ports.retain(cause)).then(done, refused)"

///|
extern "js" fn reject_http_source_publication(
  cause : @node_journal.HostError,
) -> HttpSourcePublicationValue = "cause => Promise.reject(cause)"

///|
extern "js" fn http_source_publication_primary(
  original : @node_journal.HostError,
  close : @node_journal.HostError,
) -> @node_journal.HostError = "(original, close) => original ?? close"

///|
#export_name("clientPublishHttpSource")
pub fn client_publish_http_source(
  ports : HttpSourcePublicationPorts,
) -> @js_async.Promise[HttpSourcePublicationValue] {
  @js_async.Promise::from_async(() => {
    let calls : @source_publication.HttpSourcePublicationPorts[
      HttpSourcePublicationDecision,
      (Bool, Int32, Bytes, String),
      HttpSourcePublicationValue,
      HttpSourcePublicationValue,
      @node_journal.HostError,
    ] = {
      authorize: () => {
        await_http_source_publication((done, refused) => {
          ports.authorize(
            (dispatch, original) => {
              done(if dispatch { Some(original) } else { None })
            },
            refused,
          )
        })
      },
      send: decision => {
        await_http_source_publication((done, refused) => {
          ports.send(
            decision,
            (accepted, status, body, nonce) => {
              done((accepted, status, body, nonce))
            },
            refused,
          )
        })
      },
      observe: reply => {
        await_http_source_publication((done, refused) => {
          let (accepted, status, body, _) = reply
          ports.observe(accepted, status, body, done, refused)
        })
      },
      save: (reply, value) => {
        await_http_source_publication((done, refused) => {
          ports.save(value, reply.3, done, refused)
        })
      },
      close: () => {
        await_http_source_publication((done, refused) => {
          ports.close(done, refused)
        })
      },
      retain: cause => {
        await_http_source_publication((done, refused) => {
          ports.retain(cause, done, refused)
        })
      },
    }
    match
      @source_publication.publish_http_source(
        calls,
        () => @node_journal.coded_error("ExecutionAuthorizationDenied"),
        http_source_publication_primary,
      ) {
      Ok(document) => document
      Err(cause) => reject_http_source_publication(cause)
    }
  })
}
