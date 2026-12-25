///|
#external
pub type PublicationOutput

///|
extern "js" fn absent_cause() -> @journal.HostError = "() => undefined"

///|
extern "js" fn coded_publication_error(
  code : String,
  cause : @journal.HostError,
) -> @journal.HostError = "(code, cause) => Object.assign(new Error(code, {cause}), {code})"

///|
extern "js" fn unexpected_publication_error(
  message : String,
) -> @journal.HostError = "(message) => new Error(message)"

///|
fn publication_error_value(failure : PublicationFailure) -> @journal.HostError {
  let code = match failure {
    RepositoryUnavailable => "GitHubRepositoryUnavailable"
    RepositoryUnverified => "GitHubRepositoryUnverified"
    BindingChanged => "GitHubRepositoryBindingChanged"
    InvalidPublicationText => "InvalidCanonicalText"
    PublicationEncodingFailure(failure) =>
      return unexpected_publication_error(@debug.to_string(failure))
  }
  coded_publication_error(code, absent_cause())
}
