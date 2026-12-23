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
  let cleanup = self.http_source_cleanup
  let bound = self.diagnostic_ceiling
  let primitives = self.root_primitives
  for original in originals {
    let definition = original.physical_configuration()
    let secret_path = definition.secret_path.unwrap_or("resolve-source-secret")
    let pem = match definition.public_key_path {
      None =>
        public_key_from_original(definition.site.signing_key_path).wait() catch {
          _ => return Err(InvalidInput)
        }
      Some(public_key) =>
        match
          cleanup.read_configured_file(
            journal,
            public_key,
            8192,
            bound,
            primitives~,
          ) {
          Ok(value) =>
            @utf8.decode(value) catch {
              _ => return Err(InvalidInput)
            }
          Err(issue) => return Err(issue)
        }
    }
    let ca = match definition.ca_path {
      None => None
      Some(path) =>
        match
          cleanup.read_configured_file(
            journal,
            path,
            definition.max_ca_bytes,
            bound,
            primitives~,
          ) {
          Ok(value) => Some(value)
          Err(issue) => return Err(issue)
        }
    }
    let issuer = match
      cleanup.bind_key(journal, original, self.crypto, pem, bound, primitives~) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let max_response = definition.bounds.page.max_bytes
    let quantum = Int32::min(4096, max_response)
    let reads = (max_response - 1) / quantum + 2
    let transport = scope => {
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
            ca,
            max_response,
            definition.max_secret_bytes,
            definition.origin,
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
    match
      original.site_source(runtime, issuer, secret_path, transport, async fn() -> Bool noraise {
        @async.sleep(0)
        true
      }) {
      Ok(ports) => self.http_sources.push(ports)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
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
