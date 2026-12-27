///|
fn LocalCommandPreparationOriginal::prepare_http_source_ports(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  originals : Array[@local_host.NativeLocalHttpSourceOriginal],
) -> Result[
  @local_host.NativeLocalSiteSources?,
  @local_host.NativeLocalAdoptionIssue,
] {
  if originals.is_empty() {
    return Ok(None)
  }
  let bound = self.profile.diagnostic_ceiling
  let library = match runtime.borrow_model_http_library(bound) {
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
    runtime,
    originals,
    crypto,
    bound,
    physical => {
      // The Library is loaned from the installed Runtime. Each Source owns
      // this Client until its original transport and request both return.
      if physical.secret is Resolver &&
        physical.command is None &&
        physical.key_pair is None {
        return Err(InvalidInput)
      }
      let client = match
        library.create_authenticated_client_with_custody(
          "",
          RequestBearer,
          physical.max_response_bytes.to_int64(),
          5000,
          @local_values.INSTALLED_HTTP_SOURCE_REQUEST_TIMEOUT_MS,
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
      let command = physical.command.map(plan => {
        @local_host.native_local_http_source_command_credential(
          plan,
          physical.max_secret_bytes,
          () => local_monotonic_now().to_double(),
          async fn(executable, arguments, environment) noraise {
            @credential_command.run(
              executable,
              arguments,
              environment,
              @local_host.SOURCE_CREDENTIAL_COMMAND_OUTPUT_BYTES,
              @local_host.SOURCE_CREDENTIAL_COMMAND_TIMEOUT_MS,
            ).to_option()
          },
          @http.clear_native_http_credential,
        )
      })
      Ok(() => @local_host.NativeLocalHttpSourceTransport::{
        gzip: (body, maximum) => {
          library
          .decode_gzip(body, maximum)
          .map_err(issue => {
            if issue is CapacityExceeded {
              @local_values.InstalledHttpSourceCodecIssue::ResponseCapacity
            } else {
              @local_values.InstalledHttpSourceCodecIssue::InvalidResponse
            }
          })
        },
        resolve: async fn(_, source, _) noraise {
          if command is Some(resolve) {
            guard resolve() is Some(token) else {
              return Err(@http.CredentialUnavailable)
            }
            return Ok(token)
          }
          let acquired : Ref[Bytes?] = Ref(None)
          match
            source.with_original_read(capture, _ => {
              let found = match physical.key_pair {
                Some(plan) =>
                  local_http_key_pair_credential(
                    crypto,
                    plan,
                    physical.max_secret_bytes,
                  )
                None =>
                  (match physical.secret {
                    File(path) =>
                      client.read_http_credential_file(
                        path,
                        physical.max_secret_bytes,
                      )
                    Environment(name) =>
                      match
                        local_http_environment_bearer(
                          name,
                          physical.max_secret_bytes,
                        )() {
                        Some(token) => Ok(token)
                        None => Err(@http.CredentialUnavailable)
                      }
                    Resolver => Err(@http.CredentialUnavailable)
                  }).map(bytes => (bytes, None))
              }
              found.map(value => {
                let (bytes, expiry) = value
                acquired.val = Some(bytes)
                @local_host.NativeLocalHttpSourceToken::{
                  bytes,
                  expires_at_milliseconds: expiry,
                  clear: () => @http.clear_native_http_credential(bytes),
                  authentication_refused: () => (),
                }
              })
            }) {
            Ok(result) => result
            Err(_) => {
              if acquired.val is Some(bytes) {
                @http.clear_native_http_credential(bytes)
              }
              Err(@http.Closed)
            }
          }
        },
        exchange: (_, source) => {
          fn(request, token, max_response_bytes, current, keyed_deadline) {
            let exchange = @raw_resource.native_credential_http_exchange(
              client,
              physical.max_secret_bytes,
              adopted_ca=physical.ca,
              max_response_bytes=Some(max_response_bytes),
              direct_origin=true,
              authentication=physical.authentication,
              acquired_secret=Some(token),
              keyed_deadline~,
            )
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
        close: () => client.credential_file_returned(),
        finish: () => client.credential_file_returned(),
        failure: issue => {
          match issue {
            CapacityExceeded => ResponseLimit
            KeyedRequestDeadline => KeyedDeadline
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
      })
    },
    sources=ports,
  )
  .map(_ => @local_host.combine_native_local_site_sources(ports, None))
}

///|
fn local_http_key_pair_credential(
  crypto : @local_crypto.Library,
  plan : @local_values.InstalledHttpSourceKeyPair,
  maximum : Int32,
) -> Result[(Bytes, Int64?), @http.NativeHttpIssue] {
  guard local_http_environment_bearer(plan.private_key_environment, maximum)()
    is Some(pem) else {
    return Err(CredentialUnavailable)
  }
  defer @http.clear_native_http_credential(pem)
  let passphrase = match plan.passphrase_environment {
    None => b""
    Some(name) => {
      guard local_http_environment_bearer(name, maximum)() is Some(value) else {
        return Err(CredentialUnavailable)
      }
      value
    }
  }
  defer @http.clear_native_http_credential(passphrase)
  let now = @env.now().reinterpret_as_int64()
  let issued = now / 1000L
  guard now >= 0L &&
    plan.lifetime_seconds > 0L &&
    plan.lifetime_seconds <= 9223372036854775L - issued else {
    return Err(DeadlineExpired)
  }
  let expires = issued + plan.lifetime_seconds
  guard crypto.rs256_spki_sha256(pem, passphrase, maximum) is Ok(fingerprint) &&
    (plan.unsigned)(fingerprint, issued, expires, maximum) is Some(unsigned) &&
    crypto.sign_rs256(pem, passphrase, unsigned, maximum) is Ok(signature) else {
    return Err(CredentialUnavailable)
  }
  let encoded = @base64.encode(
    signature.exact_view(),
    url_safe=true,
    padding=false,
  )
  guard unsigned.length() < maximum &&
    encoded.length() <= maximum - unsigned.length() - 1 else {
    return Err(CredentialUnavailable)
  }
  let token = unsigned + @utf8.encode("." + encoded)
  Ok((token, Some(expires * 1000L)))
}

///|
fn local_http_environment_bearer(
  name : String,
  maximum_bytes : Int32,
) -> () -> Bytes? {
  () => {
    guard @env.get_env_var(name) is Some(value) &&
      @scalar.admit_utf8_length(value, maximum_bytes) is Ok(_) else {
      return None
    }
    Some(@utf8.encode(value))
  }
}
