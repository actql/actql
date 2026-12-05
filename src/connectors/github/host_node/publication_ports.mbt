///|
#external
pub type PublicationPorts

///|
#external
pub type PublicationOutput

///|
#external
priv type OriginalDecision

///|
#external
priv type CleanupHandle

///|
type PublicationRefusal = (@journal.HostError) -> Unit

///|
// Try the physical port once. A rejection supplies its original value,
// including a deliberate null or undefined rejection.
async fn[T] await_publication(
  port : ((T) -> Unit, PublicationRefusal) -> @js_async.Promise[Unit],
) -> T raise PublicationFailure {
  // await_host reports both settlements through its Result. Each port reports
  // the rejection to it before its own Promise settles.
  let result = try! @journal.await_host(
    port,
    cause => HostFailure(cause),
    PortWithoutOutcome,
  )
  match result {
    Ok(value) => value
    Err(failure) => raise failure
  }
}

///|
extern "js" fn PublicationPorts::authorize(
  self : Self,
  version : String,
  owner : String,
  repo : String,
  done : (String, OriginalDecision) -> Unit,
  refused : PublicationRefusal,
) -> @js_async.Promise[Unit] =
  #|(ports, version, owner, repo, done, refused) =>
  #|  Promise.resolve().then(() => ports.authorize(version, owner, repo))
  #|    .then(decision => done(decision?.action, decision)).catch(refused)

///|
extern "js" fn PublicationPorts::send(
  self : Self,
  decision : OriginalDecision,
  body : String,
  headers : FixedArray[FixedArray[String]],
  max_request_bytes : Int32,
  max_response_bytes : Int32,
  done : (Bool, Int32, Bytes, String) -> Unit,
  refused : PublicationRefusal,
) -> @js_async.Promise[Unit] =
  #|(ports, decision, body, headers, maxRequestBytes, maxResponseBytes, done, refused) =>
  #|  Promise.resolve().then(() => ports.send(decision, body, headers, maxRequestBytes, maxResponseBytes))
  #|    .then(({response, nonce}) => done(response.accepted, response.statusCode, response.body, nonce)).catch(refused)

///|
extern "js" fn PublicationPorts::save(
  self : Self,
  bytes : Bytes,
  nonce : String,
  done : (Unit) -> Unit,
  refused : PublicationRefusal,
) -> @js_async.Promise[Unit] =
  #|(ports, bytes, nonce, done, refused) => Promise.resolve()
  #|  .then(() => ports.save(bytes, nonce)).then(done, refused)

///|
extern "js" fn PublicationPorts::close(
  self : Self,
  done : (Unit) -> Unit,
  refused : PublicationRefusal,
) -> @js_async.Promise[Unit] = "(ports, done, refused) => Promise.resolve().then(() => ports.close()).then(done, refused)"

///|
extern "js" fn PublicationPorts::retain(
  self : Self,
  cause : @journal.HostError,
  done : (@journal.HostError) -> Unit,
  refused : PublicationRefusal,
) -> @js_async.Promise[Unit] = "(ports, cause, done, refused) => Promise.resolve().then(() => ports.retain(cause)).then(done, refused)"

///|
struct DecodedPublication {
  outcome : Result[PublicationOutput, PublicationFailure]
}

///|
pub type PublicationRead = (String, Int32, (String) -> DecodedPublication) -> @js_async.Promise[
  DecodedPublication,
]

///|
extern "js" fn read_publication_original(
  read : PublicationRead,
  path : String,
  max_bytes : Int32,
  decode : (String) -> DecodedPublication,
  done : (DecodedPublication) -> Unit,
  refused : PublicationRefusal,
) -> @js_async.Promise[Unit] = "(read, path, maxBytes, decode, done, refused) => read(path, maxBytes, decode).then(done, refused)"

///|
extern "js" fn reject_publication(
  cause : @journal.HostError,
) -> PublicationOutput = "(cause) => Promise.reject(cause)"

///|
extern "js" fn is_nullish_cause(cause : @journal.HostError) -> Bool = "(cause) => cause == null"

///|
extern "js" fn absent_cause() -> @journal.HostError = "() => undefined"

///|
extern "js" fn original_cleanup_handle(
  cause : @journal.HostError,
) -> CleanupHandle = "(cause) => cause?.cleanupHandle"

///|
extern "js" fn original_cleanup_pending(cause : @journal.HostError) -> Bool = "(cause) => cause?.cleanupPending"

///|
extern "js" fn has_cleanup_handle(handle : CleanupHandle) -> Bool = "(handle) => handle !== undefined"

///|
extern "js" fn coded_publication_error(
  code : String,
  cause : @journal.HostError,
) -> @journal.HostError = "(code, cause) => Object.assign(new Error(code, {cause}), {code})"

///|
extern "js" fn attach_publication_cleanup(
  error : @journal.HostError,
  handle : CleanupHandle,
  pending : Bool,
) -> Unit = "(error, cleanupHandle, cleanupPending) => { Object.assign(error, {cleanupHandle, cleanupPending}); }"

///|
extern "js" fn publication_syntax_error(message : String) -> @journal.HostError = "(message) => new SyntaxError(message)"

///|
extern "js" fn unexpected_publication_error(
  message : String,
) -> @journal.HostError = "(message) => new Error(message)"

///|
fn publication_error_value(failure : PublicationFailure) -> @journal.HostError {
  let code = match failure {
    AuthorizationDenied => "ExecutionAuthorizationDenied"
    RepositoryUnavailable => "GitHubRepositoryUnavailable"
    RepositoryUnverified => "GitHubRepositoryUnverified"
    BindingChanged => "GitHubRepositoryBindingChanged"
    InvalidPublication => "InvalidGitHubPublication"
    InvalidPublicationText => "InvalidCanonicalText"
    MissingPublication(cause) => {
      let error = coded_publication_error("GitHubPublicationMissing", cause)
      let handle = original_cleanup_handle(cause)
      if has_cleanup_handle(handle) {
        attach_publication_cleanup(
          error,
          handle,
          original_cleanup_pending(cause),
        )
      }
      return error
    }
    HostFailure(cause) => return cause
    PortWithoutOutcome =>
      return unexpected_publication_error(
        "GitHub publication port did not report an outcome",
      )
    PublicationEncodingFailure(failure) =>
      return unexpected_publication_error(@debug.to_string(failure))
  }
  coded_publication_error(code, absent_cause())
}
