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
extern "js" fn connector_publication_has_value(
  value : ConnectorPublicationValue,
) -> Bool = "value => value !== undefined && value !== null"

///|
async fn complete_connector_publication(
  call : () -> @js_async.Promise[ConnectorPublicationValue],
) -> Result[ConnectorPublicationValue, ConnectorPublicationValue] noraise {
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
extern "js" fn connector_publication_input_limits(
  profile : Int32,
  site : Int32,
) -> ConnectorPublicationValue =
  #|(profile, site) => Object.freeze({profile, site})

///|
#export_name("clientConnectorPublicationInputLimits")
pub fn client_connector_publication_input_limits() -> ConnectorPublicationValue {
  connector_publication_input_limits(
    @installed_host.CONNECTOR_PUBLICATION_PROFILE_MAX_BYTES,
    @installed_host.CONNECTOR_PUBLICATION_SITE_MAX_BYTES,
  )
}

///|
#export_name("clientReadConnectorPublicationProfile")
pub fn client_read_connector_publication_profile(
  wire : Bytes,
  effect : Bool,
) -> Result[@installed_host.NativeLocalConnectorPublicationProfile, String] {
  @installed_host.read_native_local_connector_publication_profile(wire, effect)
}

///|
#export_name("clientConnectorPublicationProfileSitePath")
pub fn client_connector_publication_profile_site_path(
  profile : @installed_host.NativeLocalConnectorPublicationProfile,
) -> String {
  profile.site_path
}

///|
#export_name("clientConnectorPublicationProfileNeedsEnvironment")
pub fn client_connector_publication_profile_needs_environment(
  profile : @installed_host.NativeLocalConnectorPublicationProfile,
) -> Bool {
  profile.needs_check_environment()
}

///|
#export_name("clientPrepareConnectorProfilePublication")
pub fn client_prepare_connector_profile_publication(
  profile : @installed_host.NativeLocalConnectorPublicationProfile,
  site : Bytes,
  principal : String,
  environment : Bytes,
) -> Result[@installed_host.NativeLocalPreparedConnectorPublication, String] {
  profile.prepare(site, principal, environment_wire=environment)
}

///|
#export_name("clientHasRetainedConnectorPublication")
pub fn client_has_retained_connector_publication(
  directory : String,
  exists : (String) -> Bool,
) -> Bool {
  let state = directory + "/" + @host.client_local_journal_state_directory()
  // The retained opening owns the retired-root refusal too. A missing
  // database alone does not distinguish a fresh publisher from an old Host.
  exists(state + "/" + @host.client_local_journal_database_filename()) ||
  (exists(directory + "/requests") && !exists(state))
}

///|
/// A failed physical path observation cannot certify a fresh publisher.
fn fresh_connector_publication_current(
  directory : String,
  inspect_path : (String) -> Int32,
) -> Bool {
  let mut uncertain = false
  let retained = client_has_retained_connector_publication(directory, path => {
    match inspect_path(path) {
      0 => false
      1 => true
      _ => {
        uncertain = true
        false
      }
    }
  })
  !uncertain && !retained
}

///|
extern "js" fn ConnectorPublicationValue::profile_wire(self : Self) -> Bytes = "originals => originals.profile"

///|
extern "js" fn ConnectorPublicationValue::site_wire(self : Self) -> Bytes = "originals => originals.site"

///|
extern "js" fn ConnectorPublicationValue::as_bytes(self : Self) -> Bytes = "value => value"

///|
extern "js" fn ConnectorPublicationValue::commit_file(
  self : Self,
) -> @js_async.Promise[ConnectorPublicationValue] = "staged => staged()"

///|
extern "js" fn profile_publication_transport_failure(
  error : Error,
) -> ConnectorPublicationValue = "error => error"

///|
extern "js" fn parse_publication_document(
  wire : String,
) -> ConnectorPublicationValue = "wire => Object.freeze(JSON.parse(wire))"

///|
#export_name("clientPublishInstalledConnectorProfile")
pub fn client_publish_installed_connector_profile(
  prepared : @installed_host.NativeLocalPreparedConnectorPublication,
  filesystem : @local_filesystem.LocalRootPrimitives,
  crypto : @local_crypto.LocalCryptoPrimitives,
  runtime_cid : String,
  prepare : JsPrepareInstalledHttpSource,
  resolve : JsResolveInstalledHttpSource,
  has_secret_resolver : Bool,
  run_command : JsRunSourceCredentialCommand,
  decode : JsDecodeInstalledHttpSourceBody,
  open_journal : (String, String, Int64) -> Result[
    @profile_sqlite.Database,
    ConnectorPublicationValue,
  ],
  read_ca : (String, Int32) -> @js_async.Promise[ConnectorPublicationValue],
  retained : InstalledLocalRuntime?,
  state_root : String,
  inspect_path : (String) -> Int32,
  read_originals : () -> ConnectorPublicationValue,
  live : () -> Bool,
  cancellation : () -> ConnectorPublicationValue,
  on_stop : (() -> Unit) -> () -> Unit,
  stage_write : (String, Bytes) -> @js_async.Promise[ConnectorPublicationValue],
  close : () -> @js_async.Promise[ConnectorPublicationValue],
  retain : (ConnectorPublicationValue, () -> Bool) -> @js_async.Promise[
    ConnectorPublicationValue,
  ],
) -> @js_async.Promise[ConnectorPublicationValue] {
  @js_async.Promise::from_async(() => {
    guard @local_crypto.bind_local_crypto(crypto) is Ok(crypto) else {
      return reject_connector_publication(
        connector_publication_failure(
          "ConnectorPublicationCredentialUnavailable",
        ),
      )
    }
    let current = () => {
      guard live() else { return false }
      let original_owner_current = match retained {
        Some(original) =>
          check_retained_connector_publication_account(
            original,
            @utf8.encode(prepared.account_wire()),
          )
          is Ok(_)
        None => fresh_connector_publication_current(state_root, inspect_path)
      }
      guard original_owner_current else { return false }
      let observed = read_originals()
      connector_publication_has_value(observed) &&
      prepared.originals_current(observed.profile_wire(), observed.site_wire())
    }
    let check = () => {
      if !live() {
        return Err(cancellation())
      }
      if current() {
        Ok(())
      } else {
        Err(
          connector_publication_failure("InstalledConnectorPublicationChanged"),
        )
      }
    }
    let physical : @installed_host.NativeLocalConnectorPublicationHttp[
      @js_http.JsOriginalHttpIssue,
      ConnectorPublicationValue,
    ] = {
      filesystem,
      crypto,
      diagnostics: 1024,
      runtime_cid,
      open_journal,
      read_ca: async fn(path, max_bytes) noraise {
        complete_connector_publication(() => read_ca(path, max_bytes)).map(value => {
          value.as_bytes()
        })
      },
      prepare: inputs => {
        configured_http_source_transport(
          inputs,
          prepare,
          resolve,
          Some(run_command),
          decode,
        )()
      },
      has_secret_resolver,
      current,
      on_stop,
      refusal: connector_publication_failure,
      transport_failure: issue => {
        match issue {
          OriginalHttpTransport(error) =>
            profile_publication_transport_failure(error)
          _ =>
            connector_publication_failure(
              "InstalledSourcePublicationUnavailable",
            )
        }
      },
    }
    match
      prepared.publish_http(
        physical,
        _ => check(),
        (path, bytes) => {
          match complete_connector_publication(() => stage_write(path, bytes)) {
            Err(cause) => Err(cause)
            Ok(staged) =>
              match check() {
                Err(cause) => Err(cause)
                Ok(_) =>
                  complete_connector_publication(() => staged.commit_file()).map(_ => {
                      ()
                    },
                  )
              }
          }
        },
        () => complete_connector_publication(close).map(_ => ()),
        (cause, retry_http) => {
          complete_connector_publication(() => retain(cause, retry_http))
        },
      ) {
      Ok(document) => parse_publication_document(document.stringify())
      Err(cause) => reject_connector_publication(cause)
    }
  })
}
