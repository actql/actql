///|
fn LocalCommandPreparationOriginal::prepare_http_source_ports(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : LocalPackagedRuntime,
  originals : Array[@local_host.NativeLocalHttpSourceOriginal],
) -> Result[
  @local_host.NativeLocalSiteSources?,
  @local_host.NativeLocalAdoptionIssue,
] {
  if originals.is_empty() {
    return Ok(None)
  }
  let bound = self.profile.diagnostic_ceiling
  let library = match runtime.physical.borrow_model_http_library(bound) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let crypto = match self.library(true) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let cleanup = self.http_sources
  let ports = []
  for original in originals {
    let definition = original.physical_configuration()
    guard definition.public_key_path is Some(public_key) &&
      definition.secret_path is Some(token) else {
      return Err(InvalidInput)
    }
    let pem = match
      cleanup.read_configured_file(capture, public_key, 8192, bound) {
      Ok(value) => @utf8.decode(value) catch { _ => return Err(InvalidInput) }
      Err(issue) => return Err(issue)
    }
    let issuer = match cleanup.bind_key(capture, original, crypto, pem, bound) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // The Library is loaned from the installed Runtime. Each Source owns
    // this Client until its original transport and request both return.
    let ca = match definition.ca_path {
      None => None
      Some(path) =>
        match
          cleanup.read_configured_file(
            capture,
            path,
            definition.max_ca_bytes,
            bound,
          ) {
          Ok(value) if !value.is_empty() => Some(value)
          Ok(_) => return Err(InvalidInput)
          Err(issue) => return Err(issue)
        }
    }
    let client = match
      library.create_authenticated_client_with_custody(
        "",
        Bearer(token),
        definition.bounds.page.max_bytes.to_int64(),
        5000,
        30000,
        system_roots=true,
      ) {
      Ok(value) => value
      Err(CleanupRequired(pending)) => {
        cleanup.retain(() => pending.retry_cleanup() is Ok(_))
        return Err(CustodyLost)
      }
      Err(RefusedBeforeAcquisition(_)) => return Err(CustodyLost)
    }
    cleanup.retain(() => client.close_checked() is Ok(_))
    let material : @local_host.NativeLocalHttpSourceTransport[
      @http.NativeHttpIssue,
    ] = {
      exchange: @raw_resource.native_credential_http_exchange(
        client,
        definition.max_secret_bytes,
        adopted_ca=ca,
        direct_origin=true,
      ),
      close: () => true,
      failure: issue => {
        match issue {
          CapacityExceeded => ResponseLimit
          CredentialUnavailable | DeadlineExpired => CredentialDenied
          InvalidRequest => InvalidResponse
          _ => Unavailable
        }
      },
      wait: async fn(delay) -> Result[Unit, @http.NativeHttpIssue] noraise {
        if delay < 0L || delay > 2147483647L {
          return Err(DeadlineExpired)
        }
        @async.sleep(delay.to_int())
        Ok(())
      },
    }
    match
      original.site_source(runtime.physical, issuer, token, _ => material, async fn() -> Bool noraise {
        @async.sleep(0)
        true
      }) {
      Ok(source) => ports.push(source)
      Err(issue) => return Err(issue)
    }
  }
  Ok(@local_host.combine_native_local_site_sources(ports, None))
}
