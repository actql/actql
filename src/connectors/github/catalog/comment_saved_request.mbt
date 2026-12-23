///|
pub struct InstalledSavedCommentRequest {
  logical : LogicalComment
  dispatch_key_cid : String
  request_cid : String
  request : @http.Request
}

///|
fn comment_from_original_value(
  origin : String,
  resource : String,
  approved_value : @canonical.CanonicalValue,
) -> LogicalComment? {
  guard @canonical.object_field_count(approved_value) == Some(2) &&
    @canonical.object_field(approved_value, "subject_id")
    is Some(@canonical.String(subject_id)) &&
    @canonical.object_field(approved_value, "body")
    is Some(@canonical.String(logical_body)) else {
    return None
  }
  admit_logical_comment(origin, resource, subject_id, logical_body).to_option()
}

///|
/// Restore the exact request bytes from the saved operation. The approved
/// value and dispatch key are borrowed independently from the original Preview.
pub fn admit_installed_saved_comment_request(
  origin : String,
  resource : String,
  approved_value : @canonical.CanonicalValue,
  dispatch_key_cid : String,
  request_cid : String,
  saved : @decode.Cursor,
) -> Result[InstalledSavedCommentRequest, GraphqlResponseIssue] {
  guard comment_from_original_value(origin, resource, approved_value)
    is Some(logical) &&
    @decode.closed_object(saved, [
      "version", "origin", "method", "path", "subjectId", "logicalBody", "requestTag",
      "requestCid", "body",
    ])
    is Ok(saved) &&
    required_text(saved, "version") is Ok(version) &&
    required_text(saved, "origin") is Ok(saved_origin) &&
    required_text(saved, "method") is Ok(verb) &&
    required_text(saved, "path") is Ok(path) &&
    required_text(saved, "subjectId") is Ok(saved_subject) &&
    required_text(saved, "logicalBody") is Ok(saved_logical_body) &&
    required_text(saved, "requestTag") is Ok(request_tag) &&
    required_text(saved, "requestCid") == Ok(request_cid) &&
    required_text(saved, "body") is Ok(body) else {
    return Err(BindingChanged)
  }
  guard @scalar.admit_utf8_length(body, comment_http_request_bytes) is Ok(_) else {
    return Err(BudgetExceeded)
  }
  let body = @utf8.encode(body)
  let original : OriginalCommentBinding = {
    version,
    origin: saved_origin,
    verb,
    path,
    subject_id: saved_subject,
    logical_body: saved_logical_body,
    request_tag,
  }
  let approved : OriginalCommentBinding = {
    version: comment_request_version,
    origin,
    verb: "POST",
    path: "/graphql",
    subject_id: logical.subject_id,
    logical_body: logical.body,
    request_tag: dispatch_key_cid,
  }
  admit_bound_original_comment(
    body,
    { ..comment_page_limits, max_bytes: comment_http_request_bytes, },
    original,
    approved,
    request_cid,
  ).map(_ => {
    let request = { ..comment_http_exchange(CreateComment), body, }
    { logical, dispatch_key_cid, request_cid, request, }
  })
}

///|
fn saved_comment_header_pair(cursor : @decode.Cursor) -> (String, String)? {
  guard @decode.elements(cursor) is Ok([name, value]) &&
    @decode.text(name) is Ok(name) &&
    @decode.text(value) is Ok(value) else {
    return None
  }
  Some((name, value))
}

///|
fn matches_saved_comment_declaration(
  binding : @decode.Cursor,
  origin : String,
  resource : String,
  boundary_cid : String,
) -> Bool {
  let exchange = comment_http_exchange(CreateComment)
  guard @decode.elements(binding)
    is Ok(
      [
        registration,
        kind,
        boundary,
        operation,
        saved_origin,
        verb,
        path,
        headers,
        response_headers,
        request_bytes,
        response_bytes,
        saved_resource,
        stamp,
      ],
    ) &&
    @decode.text(registration) == Ok("github") &&
    @decode.text(kind) == Ok("issue_comment") &&
    @decode.text(boundary) == Ok(boundary_cid) &&
    @decode.text(operation) == Ok(exchange.operation) &&
    @decode.text(saved_origin) == Ok(origin) &&
    @decode.text(verb) == Ok(exchange.verb.name()) &&
    @decode.text(path) == Ok(exchange.path) &&
    @decode.elements(headers) is Ok(headers) &&
    headers.length() == exchange.headers.length() &&
    @decode.elements(response_headers) is Ok(response_headers) &&
    response_headers.length() == exchange.response_headers.length() &&
    @decode.int32(request_bytes) == Ok(exchange.max_request_bytes) &&
    @decode.int32(response_bytes) == Ok(exchange.max_response_bytes) &&
    @decode.text(saved_resource) == Ok(resource) &&
    @decode.closed_object(stamp, ["separator", "prefix", "suffix"]) is Ok(stamp) &&
    required_text(stamp, "separator") == Ok(COMMENT_STAMP_SEPARATOR) &&
    required_text(stamp, "prefix") == Ok(COMMENT_STAMP_PREFIX) &&
    required_text(stamp, "suffix") == Ok(COMMENT_STAMP_SUFFIX) else {
    return false
  }
  for index, header in headers {
    if saved_comment_header_pair(header) != Some(exchange.headers[index]) {
      return false
    }
  }
  for index, header in response_headers {
    if @decode.text(header) != Ok(exchange.response_headers[index]) {
      return false
    }
  }
  true
}

///|
/// Select one original connector row from the funded standard Create
/// recovery. The caller supplies the independently admitted Preview row in
/// dispatch order and the provider boundary from the adopted publication.
pub fn admit_installed_saved_comment_row(
  origin : String,
  resource : String,
  boundary_cid : String,
  recovery : @decode.Cursor,
  source_index : Int32,
  row_count : Int32,
  approved_value : @canonical.CanonicalValue,
  dispatch_key_cid : String,
) -> Result[InstalledSavedCommentRequest, GraphqlResponseIssue] {
  let (binding, original_rows) = match @decode.elements(recovery) {
    Ok([binding, original_rows, runtime]) if @decode.text(runtime) is Ok(cid) &&
      @connector.valid_content_cid(cid) => (binding, original_rows)
    _ => return Err(BindingChanged)
  }
  guard matches_saved_comment_declaration(
      binding, origin, resource, boundary_cid,
    ) &&
    @decode.array_length(original_rows) == Some(row_count) &&
    @decode.element_at(original_rows, source_index) is Some(row) &&
    @decode.elements(row) is Ok([request_cid, saved_value, saved_request]) &&
    @decode.text(request_cid) is Ok(request_cid) &&
    @decode.closed_object(saved_value, ["subject_id", "body"])
    is Ok(saved_value) &&
    @canonical.object_field(approved_value, "subject_id")
    is Some(@canonical.String(subject_id)) &&
    @canonical.object_field(approved_value, "body")
    is Some(@canonical.String(logical_body)) &&
    required_text(saved_value, "subject_id") == Ok(subject_id) &&
    required_text(saved_value, "body") == Ok(logical_body) else {
    return Err(BindingChanged)
  }
  admit_installed_saved_comment_request(
    origin, resource, approved_value, dispatch_key_cid, request_cid, saved_request,
  )
}

///|
pub fn InstalledSavedCommentRequest::target_read(
  self : Self,
) -> Result[@http.Request, CommentRequestIssue] {
  comment_subject_request(self.logical.subject_id).map(body => {
    ..comment_http_exchange(CheckSubject),
    body: @utf8.encode(body),
  })
}

///|
pub fn InstalledSavedCommentRequest::target_current(
  self : Self,
  reply : @http.Response,
  repository : GraphqlRepository,
) -> Bool? {
  installed_comment_target_current(self.logical, reply, repository)
}

///|
fn installed_comment_target_current(
  comment : LogicalComment,
  reply : @http.Response,
  repository : GraphqlRepository,
) -> Bool? {
  match
    observe_comment_subject(
      reply,
      comment_page_limits,
      comment.subject_id,
      repository,
    ) {
    Ok(_) => Some(true)
    Err(issue) if issue.definitive() => Some(false)
    Err(_) => None
  }
}

///|
pub struct InstalledSavedCommentConfirmation {
  request : @http.Request
  priv comment_id : Int64
  priv node_id : String
  priv original : InstalledSavedCommentRequest
}

///|
pub(all) enum InstalledSavedCommentReply {
  Terminal(Json)
  Confirm(InstalledSavedCommentConfirmation)
  Unresolved
}

///|
pub fn InstalledSavedCommentRequest::observe(
  self : Self,
  status : Int32,
  headers : Array[(String, String)]?,
  body : Bytes,
) -> InstalledSavedCommentReply {
  let outcome = classify_comment_response(
    status,
    headers.map(entries => { entries, }),
    body,
    comment_page_limits,
    self.logical.subject_id,
  )
  match outcome {
    Created(id~, node_id~) =>
      match comment_confirmation_request(node_id) {
        Ok(body) =>
          Confirm({
            request: {
              ..comment_http_exchange(CheckSubject),
              body: @utf8.encode(body),
            },
            comment_id: id,
            node_id,
            original: self,
          })
        Err(_) => Unresolved
      }
    Refused(_) | Rejected(_) =>
      match comment_effect_outcome(status, outcome) {
        Object(projection) if projection.get("outcome") is Some(wire) =>
          Terminal(wire)
        _ => Unresolved
      }
    Unknown => Unresolved
  }
}

///|
pub fn InstalledSavedCommentConfirmation::outcome(
  self : Self,
  reply : @http.Response,
  repository : GraphqlRepository,
) -> Json? {
  guard reply.accepted &&
    reply.status == 200 &&
    project_comment_confirmation_response(
      reply.body,
      comment_page_limits,
      self.comment_id,
      self.node_id,
      self.original.logical.subject_id,
      repository,
      self.original.logical.body,
      self.original.dispatch_key_cid,
    )
    is Ok(confirmed) &&
    confirmed_comment_effect_outcome(confirmed) is Object(projection) &&
    projection.get("outcome") is Some(outcome) else {
    return None
  }
  Some(outcome)
}

///|
fn comment_recovery_binding(
  registration : String,
  origin : String,
  resource : String,
  boundary : String,
  exchange : @http.Request,
) -> Json {
  [
    Json(registration),
    "issue_comment",
    Json(boundary),
    Json(exchange.operation),
    Json(origin),
    Json(exchange.verb.name()),
    Json(exchange.path),
    Json::array(exchange.headers.map(pair => [Json(pair.0), Json(pair.1)])),
    Json(exchange.response_headers),
    Json(exchange.max_request_bytes),
    Json(exchange.max_response_bytes),
    Json(resource),
    {
      "separator": Json(COMMENT_STAMP_SEPARATOR),
      "prefix": Json(COMMENT_STAMP_PREFIX),
      "suffix": Json(COMMENT_STAMP_SUFFIX),
    },
  ]
}

///|
fn prepare_installed_comment_row(
  origin : String,
  resource : String,
  boundary : String,
  repository : GraphqlRepository,
  value : @canonical.CanonicalValue,
) -> @installed_effect.InstalledHttpEffectCreateRow? {
  guard comment_from_original_value(origin, resource, value) is Some(comment) &&
    comment_subject_request(comment.subject_id) is Ok(body) &&
    comment_logical_request_cid(comment, boundary, resource)
    is Some(logical_request_cid) else {
    return None
  }
  Some({
    logical_request_cid,
    target_resource: CheckSubject.resource(),
    target_read: {
      ..comment_http_exchange(CheckSubject),
      body: @utf8.encode(body),
    },
    target_current: response => {
      installed_comment_target_current(comment, response, repository)
    },
    finalize: tag => {
      finalize_comment_request(origin, comment.subject_id, comment.body, tag)
      .to_option()
      .map(request => {
        (
          request.request_cid,
          {
            "version": Json(comment_request_version),
            "origin": Json(origin),
            "method": "POST",
            "path": "/graphql",
            "subjectId": Json(comment.subject_id),
            "logicalBody": Json(comment.body),
            "requestTag": Json(tag),
            "requestCid": Json(request.request_cid),
            "body": Json(request.body),
          },
        )
      })
    },
  })
}

///|
pub fn admit_installed_comment_create(
  input : @installed_effect.InstalledHttpEffectCreateInput,
) -> @installed_effect.InstalledHttpEffectCreate? {
  let resource = CreateComment.resource()
  guard selected_installed_comment_site(
      input.profile,
      input.site,
      input.account,
    )
    is Some((site, profile)) &&
    input.selected_target ==
    "connector://" + profile.connector_id + "/" + resource &&
    profile.owns_create_mapping(resource, input.mapping) &&
    read_installed_repository_publication(
      input.publication,
      site.origin,
      site.owner,
      site.repo,
      profile.connector_id,
    )
    is Ok(publication) &&
    @installed_effect.installed_http_effect_site_context_cid(
      input.installation_root,
      input.principal,
      input.registration,
    )
    is Some(context_cid) &&
    comment_binding_cids({
      context_cid,
      origin: site.origin,
      repository_node_id: publication.node_id,
      repository_id: publication.database_id,
      owner: site.owner,
      repo: site.repo,
      site_key: site.credential.site_key,
      site_generation: site.credential.site_generation.to_int64(),
      namespace_id: site.credential.namespace_id,
      environment: site.credential.environment,
      credential_authority_id: site.authority,
      credential_key_id: site.credential.signing_key,
    })
    is Some((binding_cid, boundary)) else {
    return None
  }
  guard installed_standard_create_confirmed_construction_profile()
    is Some(constructors) else {
    return None
  }
  guard @decode.lookup_original_field(input.mapping, "minimum_approval").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(approval) &&
    @decode.lookup_original_field(input.mapping, "primary_identity").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(primary_identity) &&
    @decode.lookup_original_field(input.mapping, "permission_rules").bind(value => {
      @decode.elements(value).to_option()
    })
    is Some(rules) &&
    rules
    .iter()
    .find_first(rule => {
      @decode.lookup_original_field(rule, "effect_kind").bind(value => {
        @decode.text(value).to_option()
      }) ==
      Some("create")
    })
    is Some(rule) &&
    @decode.lookup_original_field(rule, "permissions").bind(value => {
      @decode.elements(value).to_option()
    })
    is Some(required) &&
    @installed_effect.installed_http_effect_value_cid({
      "version": "actql-installed-row-effect-identity-scheme/0.1",
      "connector_registration": Json(input.registration),
      "resource": Json(resource),
      "primary_identity": Json(primary_identity),
    })
    is Some(identity_scheme_cid) else {
    return None
  }
  let permissions = Array(capacity=required.length())
  for permission in required {
    guard @decode.text(permission) is Ok(permission) else { return None }
    permissions.push(permission)
  }
  let write = comment_http_exchange(CreateComment)
  let target_read = comment_http_exchange(CheckSubject)
  let repository : GraphqlRepository = {
    node_id: publication.node_id,
    database_id: publication.database_id,
    name_with_owner: site.owner + "/" + site.repo,
  }
  Some({
    revision: "github/0.1",
    binding_cid,
    resource,
    authority: site.authority,
    connection: site.connection,
    origin: site.origin,
    credential_environment: site.token_environment,
    credential_site: site.credential,
    permissions,
    approval,
    footprint: {
      "kind": "opaque",
      "provider_boundary_cid": Json(boundary),
      "provider_namespace": Json(input.registration),
      "resource_kind": "issue_comment",
      "resource_identity_scheme_cid": Json(identity_scheme_cid),
      "provider_object_identity_cids": [],
    },
    ca_path: site.ca_path,
    recipe: {
      constructors,
      write,
      target_read,
      metadata_units: comment_saved_metadata_units(
        site, profile, boundary, write, target_read,
      ),
    },
    recovery_binding: comment_recovery_binding(
      input.registration,
      site.origin,
      resource,
      boundary,
      write,
    ),
    prepare_row: value => {
      prepare_installed_comment_row(
        site.origin,
        resource,
        boundary,
        repository,
        value,
      )
    },
    restore_row: (recovery, row_count, source_index, value, dispatch_key_cid) => {
      guard admit_installed_saved_comment_row(
          site.origin,
          resource,
          boundary,
          recovery,
          source_index,
          row_count,
          value,
          dispatch_key_cid,
        )
        is Ok(original) &&
        original.target_read() is Ok(target_read) &&
        comment_logical_request_cid(original.logical, boundary, resource)
        is Some(logical_request_cid) else {
        return None
      }
      Some({
        request_cid: original.request_cid,
        logical_request_cid,
        request: original.request,
        target_resource: CheckSubject.resource(),
        target_read,
        target_current: response => {
          original.target_current(response, repository)
        },
        project: (status, headers, body) => {
          match original.observe(status, headers, body) {
            Terminal(wire) => @installed_effect.Terminal(wire)
            Unresolved => @installed_effect.Unresolved
            Confirm(confirmation) =>
              @installed_effect.Confirm({
                resource,
                request: confirmation.request,
                project: response => confirmation.outcome(response, repository),
              })
          }
        },
      })
    },
  })
}

///|
/// Account for the selected connector metadata, including the confirmation
/// and target paths which borrow the same declared GraphQL request.
fn comment_saved_metadata_units(
  site : InstalledSiteIdentity,
  profile : InstalledCommentProfile,
  boundary : String,
  write : @http.Request,
  read : @http.Request,
) -> Int64 {
  let use_units = (request : @http.Request) => {
    let mut units = request.operation.length() +
      site.origin.length() +
      request.verb.name().length() +
      request.path.length()
    for pair in request.headers {
      units += pair.0.length() + pair.1.length()
    }
    for name in request.response_headers {
      units += name.length()
    }
    units.to_int64()
  }
  ("github".length() +
  "issue_comment".length() +
  boundary.length() +
  profile.connector_id.length() +
  site.connection.length() +
  site.authority.length() +
  site.token_environment.length() +
  COMMENT_STAMP_SEPARATOR.length() +
  COMMENT_STAMP_PREFIX.length() +
  COMMENT_STAMP_SUFFIX.length()).to_int64() +
  use_units(write) +
  2L * use_units(read)
}

///|
fn comment_logical_request_cid(
  comment : LogicalComment,
  boundary_cid : String,
  resource : String,
) -> String? {
  let exchange = comment_http_exchange(CreateComment)
  let subject = Json(comment.subject_id)
  let body = Json(comment.body)
  let origin = Json(comment.origin)
  let verb = Json(exchange.verb.name())
  let path = Json(exchange.path)
  @installed_effect.installed_http_effect_value_cid([
    "actql-installed-row-write-request/0.1",
    {
      "connectorRegistration": "github",
      "resourceKind": "issue_comment",
      "boundaryCid": Json(boundary_cid),
      "operation": Json(exchange.operation),
      "origin": origin,
      "method": verb,
      "path": path,
      "headers": Json::array(
        exchange.headers.map(pair => [Json(pair.0), Json(pair.1)]),
      ),
      "responseHeaders": Json(exchange.response_headers),
      "resource": Json(resource),
      "value": { "subject_id": subject, "body": body },
      "request": {
        "version": Json(comment_request_version),
        "origin": origin,
        "method": verb,
        "path": path,
        "subjectId": subject,
        "logicalBody": body,
      },
      "stampRecipe": {
        "separator": Json(COMMENT_STAMP_SEPARATOR),
        "prefix": Json(COMMENT_STAMP_PREFIX),
        "suffix": Json(COMMENT_STAMP_SUFFIX),
      },
    },
  ])
}
