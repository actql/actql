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
  cleanup
  .assemble_sources(
    capture,
    runtime.physical,
    originals,
    crypto,
    bound,
    physical => {
      // The Library is loaned from the installed Runtime. Each Source owns
      // this Client until its original transport and request both return.
      let (authentication, environment) : (
        @http.NativeHttpAuthentication,
        String?,
      ) = match physical.secret {
        File(path) => (Bearer(path), None)
        Environment(name) | AcquisitionEnvironment(name) =>
          (RequestBearer, Some(name))
        Resolver => return Err(InvalidInput)
      }
      let client = match
        library.create_authenticated_client_with_custody(
          "",
          authentication,
          physical.max_response_bytes.to_int64(),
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
      Ok(() => {
        let resolve_secret = environment.map(name => {
          local_http_environment_bearer(
            name,
            physical.max_secret_bytes,
            check=physical.secret.acquisition_check(),
          )
        })
        let exchange = @raw_resource.native_credential_http_exchange(
          client,
          physical.max_secret_bytes,
          adopted_ca=physical.ca,
          direct_origin=true,
          resolve_secret~,
          authentication=physical.authentication,
        )
        @local_host.NativeLocalHttpSourceTransport::{
          exchange: (_, source) => {
            fn(request, current) {
              let entered = Ref(false)
              match
                source.with_original_read(capture, _ => {
                  exchange(request, () => {
                    let admitted = current()
                    entered.val = entered.val || admitted
                    admitted
                  })
                }) {
                Ok(result) => result
                Err(_) if entered.val =>
                  Err(
                    @effect.PossiblySent(
                      @http.Transport("Source Read return pending"),
                    ),
                  )
                Err(_) => Err(@effect.DefinitelyNotSent(@http.Closed))
              }
            }
          },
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
      })
    },
    sources=ports,
  )
  .map(_ => @local_host.combine_native_local_site_sources(ports, None))
}

///|
fn local_http_environment_bearer(
  name : String,
  maximum_bytes : Int32,
  check~ : ((Bytes) -> Bool)? = None,
) -> () -> Bytes? {
  () => {
    guard @env.get_env_var(name) is Some(value) &&
      @scalar.admit_utf8_length(value, maximum_bytes) is Ok(_) else {
      return None
    }
    let bytes = @utf8.encode(value)
    if check is Some(current) && !current(bytes) {
      None
    } else {
      Some(bytes)
    }
  }
}
