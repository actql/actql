///|
#external
pub type OAuthHostValue

///|
extern "js" fn oauth_read_clock(
  read : () -> Double,
  done : (Double) -> Unit,
  refused : (OAuthHostValue) -> Unit,
) -> Unit =
  #|(read, done, refused) => {
  #|  try { done(read()); } catch (cause) { refused(cause); }
  #|}

///|
extern "js" fn oauth_renew(
  renew : () -> @js_async.Promise[String],
  done : (String) -> Unit,
  refused : (OAuthHostValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(renew, done, refused) => Promise.resolve().then(renew).then(done, refused)

///|
extern "js" fn oauth_token(token : String) -> OAuthHostValue =
  #|token => ({ok: true, token})

///|
extern "js" fn oauth_failed(cause : OAuthHostValue) -> OAuthHostValue =
  #|cause => ({ok: false, cause})

///|
extern "js" fn oauth_issue(code : String) -> OAuthHostValue =
  #|code => Object.assign(new Error(code), {code})

///|
#export_name("credentialOauthRefreshOpen")
pub fn credential_oauth_refresh_open() -> @credential_io.OAuthRefresh[
  String,
  OAuthHostValue,
] {
  @credential_io.OAuthRefresh::new()
}

///|
#export_name("credentialOauthRefreshInvalidate")
pub fn credential_oauth_refresh_invalidate(
  cache : @credential_io.OAuthRefresh[String, OAuthHostValue],
  token : String?,
) -> Bool {
  cache.invalidate(token)
}

///|
#export_name("credentialOauthRefreshResolve")
pub fn credential_oauth_refresh_resolve(
  cache : @credential_io.OAuthRefresh[String, OAuthHostValue],
  reuse_ms : Double,
  clock : () -> Double,
  renew : () -> @js_async.Promise[String],
  clock_issue : String,
  invalidation_issue : String,
  renewal_issue : String,
) -> @js_async.Promise[OAuthHostValue] {
  @js_async.Promise::from_async(() => {
    match
      cache.resolve(
        reuse_ms,
        () => {
          let observed = Ref(None)
          oauth_read_clock(clock, value => observed.val = Some(Ok(value)), cause => {
            observed.val = Some(Err(cause))
          })
          observed.val.unwrap()
        },
        () => {
          let observed = Ref(Err(oauth_issue(renewal_issue)))
          oauth_renew(renew, value => observed.val = Ok(value), cause => {
            observed.val = Err(cause)
          }).wait() catch {
            _ => ()
          }
          observed.val
        },
      ) {
      Ok(token) => oauth_token(token)
      Err(CredentialOwner(cause)) => oauth_failed(cause)
      Err(InvalidClock) => oauth_failed(oauth_issue(clock_issue))
      Err(Invalidated) => oauth_failed(oauth_issue(invalidation_issue))
      Err(UnconfirmedRefresh) => oauth_failed(oauth_issue(renewal_issue))
    }
  })
}
