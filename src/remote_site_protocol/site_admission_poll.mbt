///|
/// Identity of the installed implementation whose current admission is sought.
#derive(Eq)
pub(all) struct RemoteSiteAdmissionScope {
  coordinator_authority : String
  site_key : String
  site_generation : Int32
  runtime_bundle_cid : String
  connector_registration : String
  connector_revision : String
  strategy_revision : String
}

///|
/// The shared execution identity carried by a dispatch and an admission poll.
pub fn dispatch_request_site_admission_scope(
  request : DispatchRequest,
) -> RemoteSiteAdmissionScope {
  {
    coordinator_authority: request.coordinator_authority,
    site_key: request.site_key,
    site_generation: request.site_generation,
    runtime_bundle_cid: request.runtime_bundle_cid,
    connector_registration: request.connector_registration,
    connector_revision: request.connector_revision,
    strategy_revision: request.strategy_revision,
  }
}

///|
struct RemoteSiteAdmissionQuery {
  scope : RemoteSiteAdmissionScope
  expires_unix_ms : Int64
  wire : String
  request_cid : String
}

///|
const SITE_ADMISSION_QUERY_VERSION = "actql-remote-poll-site-admission/0.1"

///|
const SITE_ADMISSION_REPLY_VERSION = "actql-remote-site-admission-observation/0.1"

///|
pub fn prepare_remote_site_admission_query(
  scope : RemoteSiteAdmissionScope,
  query_id : String,
  expires_unix_ms : Int64,
) -> Result[RemoteSiteAdmissionQuery, DispatchIssue] {
  if scope.coordinator_authority.is_empty() ||
    scope.site_key.is_empty() ||
    scope.site_generation < 0 ||
    !valid_cid(scope.runtime_bundle_cid) ||
    scope.connector_registration.is_empty() ||
    scope.connector_revision.is_empty() ||
    scope.strategy_revision.is_empty() ||
    query_id.is_empty() ||
    expires_unix_ms <= 0L {
    return Err(InvalidDispatch)
  }
  try {
    let writer = @encode.writer(4096, 32, 2)
    @encode.begin_object(writer)
    @encode.key(writer, "connector_registration")
    @encode.string_value(writer, scope.connector_registration)
    @encode.key(writer, "connector_revision")
    @encode.string_value(writer, scope.connector_revision)
    @encode.key(writer, "coordinator_authority")
    @encode.string_value(writer, scope.coordinator_authority)
    @encode.key(writer, "expires_unix_ms")
    @encode.string_value(writer, expires_unix_ms.to_string())
    @encode.key(writer, "query_id")
    @encode.string_value(writer, query_id)
    @encode.key(writer, "runtime_bundle_cid")
    @encode.string_value(writer, scope.runtime_bundle_cid)
    @encode.key(writer, "site_generation")
    @encode.number_value(writer, scope.site_generation.to_double())
    @encode.key(writer, "site_key")
    @encode.string_value(writer, scope.site_key)
    @encode.key(writer, "strategy_revision")
    @encode.string_value(writer, scope.strategy_revision)
    @encode.key(writer, "version")
    @encode.string_value(writer, SITE_ADMISSION_QUERY_VERSION)
    @encode.end_object(writer)
    let wire = @encode.finish(writer)
    @sha.text_hex(wire)
    .map(digest => {
      scope,
      expires_unix_ms,
      wire,
      request_cid: "sha256:" + digest,
    })
    .map_err(_ => InvalidDispatch)
  } catch {
    _ => Err(InvalidDispatch)
  }
}

///|
fn admit_remote_site_admission_query_json(
  body : String,
) -> Result[RemoteSiteAdmissionQuery, DispatchIssue] {
  try {
    let object = evidence_object(evidence_root(body, 4096, 32, 2), [
      "connector_registration", "connector_revision", "coordinator_authority", "expires_unix_ms",
      "query_id", "runtime_bundle_cid", "site_generation", "site_key", "strategy_revision",
      "version",
    ])
    if evidence_text(object, "version") != SITE_ADMISSION_QUERY_VERSION {
      raise EvidenceJsonStop
    }
    let scope = {
      connector_registration: evidence_text(object, "connector_registration"),
      connector_revision: evidence_text(object, "connector_revision"),
      coordinator_authority: evidence_text(object, "coordinator_authority"),
      runtime_bundle_cid: evidence_text(object, "runtime_bundle_cid"),
      site_generation: evidence_int(object, "site_generation"),
      site_key: evidence_text(object, "site_key"),
      strategy_revision: evidence_text(object, "strategy_revision"),
    }
    match
      prepare_remote_site_admission_query(
        scope,
        evidence_text(object, "query_id"),
        evidence_text_int64(object, "expires_unix_ms"),
      ) {
      Ok(query) if query.wire == body => Ok(query)
      _ => Err(InvalidDispatch)
    }
  } catch {
    EvidenceJsonStop => Err(InvalidDispatch)
  }
}

///|
pub fn remote_site_admission_query_wire(
  query : RemoteSiteAdmissionQuery,
) -> (String, String) {
  (query.wire, query.request_cid)
}

///|
fn remote_site_admission_live(
  query : RemoteSiteAdmissionQuery,
  now_unix_ms : Int64,
) -> Bool {
  now_unix_ms >= 0L && now_unix_ms < query.expires_unix_ms
}

///|
pub fn remote_site_admission_query_current_scope(
  query : RemoteSiteAdmissionQuery,
  now_unix_ms : Int64,
) -> RemoteSiteAdmissionScope? {
  if remote_site_admission_live(query, now_unix_ms) {
    Some(query.scope)
  } else {
    None
  }
}

///|
pub fn remote_site_admission_query_matches(
  query : RemoteSiteAdmissionQuery,
  installed : RemoteSiteAdmissionScope,
  now_unix_ms : Int64,
) -> Bool {
  remote_site_admission_query_current_scope(query, now_unix_ms) ==
  Some(installed)
}

///|
pub fn remote_site_admission_observation_json(
  query : RemoteSiteAdmissionQuery,
  accepting : Bool,
) -> Result[String, DispatchIssue] {
  try {
    let writer = @encode.writer(4096, 8, 1)
    @encode.begin_object(writer)
    @encode.key(writer, "accepting")
    @encode.bool_value(writer, accepting)
    @encode.key(writer, "request_cid")
    @encode.string_value(writer, query.request_cid)
    @encode.key(writer, "version")
    @encode.string_value(writer, SITE_ADMISSION_REPLY_VERSION)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(InvalidDispatch)
  }
}

///|
/// A positive observation only applies to this exact fresh query, and grants
/// neither permission to dispatch nor permission to reserve a Site slot.
pub fn admit_remote_site_admission_observation_json(
  query : RemoteSiteAdmissionQuery,
  body : String,
  now_unix_ms : Int64,
) -> Result[Bool, DispatchIssue] {
  if !remote_site_admission_live(query, now_unix_ms) {
    return Err(InvalidDispatch)
  }
  try {
    let object = evidence_object(evidence_root(body, 4096, 8, 1), [
      "accepting", "request_cid", "version",
    ])
    let accepting = evidence_decoded(
      @decode.boolean(evidence_decoded(@decode.required(object, "accepting"))),
    )
    if remote_site_admission_observation_json(query, accepting) != Ok(body) {
      raise EvidenceJsonStop
    }
    Ok(accepting)
  } catch {
    EvidenceJsonStop => Err(InvalidDispatch)
  }
}
