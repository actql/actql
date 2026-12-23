///|
pub type JsPrepareInstalledHttpSource = (
  Bytes?,
  Int32,
  Int32,
  String,
  String,
  String,
  Double,
  String,
  FixedArray[String],
  FixedArray[String],
  String,
  @credential_resource.NativeCredentialScope,
  String,
) -> @js_async.Promise[@js_http.JsOriginalHttpTransport]

///|
pub type JsPrepareSourcePublicKey = (String) -> @js_async.Promise[String]

///|
async fn InstalledLocalRuntime::bind_configured_http_sources(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  originals : Array[@installed_host.NativeLocalHttpSourceOriginal],
  runtime : @installed_host.NativeLocalPackagedRuntime,
  prepare : JsPrepareInstalledHttpSource,
  public_key_from_original : JsPrepareSourcePublicKey,
) -> Result[Unit, @installed_host.NativeLocalAdoptionIssue] noraise {
  self.http_source_cleanup
  .assemble_sources(
    journal,
    runtime,
    originals,
    self.crypto,
    self.diagnostic_ceiling,
    physical => Ok(configured_http_source_transport(physical, prepare)),
    result => @js_async.Promise::from_async(() => result),
    sources=self.http_sources,
    resolver_material="resolve-source-secret",
    project_public_key=(path, continue_) => {
      @js_async.Promise::from_async(() => {
        let pem = public_key_from_original(path).wait() catch {
          _ => return continue_(Err(InvalidInput)).wait()
        }
        continue_(Ok(pem)).wait()
      })
    },
    primitives=self.root_primitives,
  )
  .wait() catch {
    _ => Err(InvalidInput)
  }
}

///|
fn configured_http_source_transport(
  physical : @installed_host.NativeLocalHttpSourcePhysical,
  prepare : JsPrepareInstalledHttpSource,
) -> (@credential_resource.NativeCredentialScope) -> @installed_host.NativeLocalHttpSourceTransport[
  @js_http.JsOriginalHttpIssue,
] {
  let max_response = physical.max_response_bytes
  let quantum = Int32::min(4096, max_response)
  let reads = (max_response - 1) / quantum + 2
  scope => {
    let pending : Ref[@js_http.JsOriginalHttpTransport?] = Ref(None)
    let close = retry_site_physical_close(() => {
      @js_async.Promise::from_async(() => {
        match pending.val {
          None => true
          Some(transport) => transport.stop()
        }
      })
    })
    let exchange = original_credential_http_exchange(
      (request, verb, names, values, body) => {
        prepare(
          physical.ca,
          max_response,
          physical.max_secret_bytes,
          physical.origin,
          request.url,
          request.secret_path,
          request.expires_at_milliseconds.to_double(),
          verb,
          names,
          values,
          body,
          scope,
          request.grant_cid,
        )
      },
      transport => pending.val = Some(transport),
      max_response,
      quantum,
      reads,
    )
    @installed_host.NativeLocalHttpSourceTransport::{
      exchange,
      close: () => pending.val is None || close(),
      failure: issue => {
        match issue {
          OriginalHttpBody(BodyByteLimit | BodyReadLimit) => ResponseLimit
          OriginalHttpBody(InvalidBodyRead) | InvalidOriginalHttpRequest =>
            InvalidResponse
          _ => Unavailable
        }
      },
      wait: async fn(
        delay,
      ) -> Result[Unit, @js_http.JsOriginalHttpIssue] noraise {
        if delay < 0L || delay > 2147483647L {
          return Err(InvalidOriginalHttpRequest)
        }
        @async.sleep(delay.to_int())
        Ok(())
      },
    }
  }
}

///|
fn InstalledLocalRuntime::site_source_ports(
  self : Self,
  site : NodeConfiguredHttpsSite,
) -> @installed_host.NativeLocalSiteSources? {
  self.combine_site_source_ports(site.physical_ports())
}

///|
fn InstalledLocalRuntime::combine_site_source_ports(
  self : Self,
  fallback : @installed_host.NativeLocalSiteSources?,
) -> @installed_host.NativeLocalSiteSources? {
  @installed_host.combine_native_local_site_sources(self.http_sources, fallback)
}
