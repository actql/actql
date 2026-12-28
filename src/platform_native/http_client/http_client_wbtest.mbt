///|
test "native HTTPS loader rejects a missing runtime library" {
  guard load_library("/actql/missing/libcurl") is Err(LibraryLoad(_)) else {
    fail("missing HTTPS runtime library was accepted")
  }
}

///|
test "native HTTP gzip bounds concatenated members and checks their trailers" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) else {
    return
  }
  let http = load_library(path).unwrap()
  let has_tls_cleanup = retirement_fixture_has_tls_cleanup(http)
  let left = b"\x1f\x8b\x08\x00\x00\x00\x00\x00\x02\xff\x4b\x4c\x4a\x06\x00\xc2\x41\x24\x35\x03\x00\x00\x00"
  let right = b"\x1f\x8b\x08\x00\x00\x00\x00\x00\x02\xff\x4b\x49\x4d\x03\x00\x61\xe1\xc4\x0c\x03\x00\x00\x00"
  let joined = left + right
  assert_eq(http.decode_gzip(joined, 6).unwrap(), b"abcdef")
  assert_eq(http.decode_gzip(joined + b"\x00\x00", 6).unwrap(), b"abcdef")
  assert_true(http.decode_gzip(joined, 5) is Err(CapacityExceeded))
  assert_true(http.decode_gzip(joined + b"X", 6) is Err(InvalidRequest))
  assert_true(
    http.decode_gzip(joined[:joined.length() - 1].to_owned(), 6)
    is Err(InvalidRequest),
  )
  let altered = joined.to_array()
  altered[altered.length() - 8] = 0
  assert_true(
    http.decode_gzip(Bytes::from_array(altered), 6) is Err(InvalidRequest),
  )
  require_constructor_library_retirement(http, has_tls_cleanup)
}

///|
test "native HTTPS client validates bounded configuration in MoonBit" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) else {
    return
  }
  let library = load_library(path).unwrap()
  guard library.create_client(ca, cert, key, 2147483648L, 2000, 5000)
    is Err(InvalidConfiguration) else {
    fail("unrepresentable HTTPS response bound was accepted")
  }
  guard library.create_client(ca, cert, key, 64L, 5000, 2000)
    is Err(InvalidConfiguration) else {
    fail("HTTP operation timeout shorter than connect timeout was accepted")
  }
}

///|
test "native HTTPS client verifies mTLS and bounds response bytes" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL") is Some(url) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) else {
    return
  }
  let library = load_library(path).unwrap()
  assert_true(!library.version().is_empty())
  let client = library.create_client(ca, cert, key, 64L, 2000, 5000).unwrap()
  let response = client.post_json(url + "/probe", b"{\"probe\":true}").unwrap()
  assert_eq(response.status, 200)
  assert_eq(response.body, b"{\"accepted\":true}")
  let uploaded = client
    .request(
      Put,
      url + "/generic-put",
      [
        { name: "content-type", value: "application/octet-stream", },
        { name: "x-actql-test", value: "bounded-chunk", },
      ],
      b"chunk-a",
    )
    .unwrap()
  assert_eq(uploaded.status, 200)
  assert_eq(uploaded.body, b"{\"stored\":7}")
  let downloaded = client
    .request(
      Get,
      url + "/generic-get",
      [{ name: "accept", value: "application/octet-stream", }],
      b"",
    )
    .unwrap()
  assert_eq(downloaded.status, 200)
  assert_eq(downloaded.body, b"chunk-b")
  let empty = client
    .request(
      Post,
      url + "/generic-post-empty",
      [{ name: "content-type", value: "application/json", }],
      b"",
    )
    .unwrap()
  assert_eq(empty.status, 200)
  assert_eq(empty.body, b"{\"empty\":true}")
  guard client.request(
      Put,
      url + "/generic-put",
      [{ name: "Invalid Header", value: "value", }],
      b"chunk-a",
    )
    is Err(InvalidRequest) else {
    fail("invalid physical header was accepted")
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_SECRET") is Some(secret) else {
    return
  }
  let authorized = client
    .get_bearer_file(url + "/credential", secret, 9223372036854775807L)
    .unwrap()
  assert_eq(authorized.status, 200)
  assert_eq(authorized.body, b"{\"authorized\":true}")
  let request_target = "/original/../credential?cursor=%2f%2B"
  let exact = client
    .request_bearer_file(
      Get,
      url + request_target,
      [{ name: "accept", value: "application/json", }],
      b"",
      secret,
      9223372036854775807L,
      request_target=@io.credential_request_target(request_target),
    )
    .unwrap()
  assert_eq(exact.status, 200)
  assert_eq(exact.body, b"{\"authorized\":true}")
  let declared = @io.credential_response_header_names([
    "retry-after", "x-ratelimit-remaining", "etag", "x-proof", "x-interim", "x-trailing",
  ]).unwrap()
  let limited = client
    .request_bearer_file(
      Get,
      url + "/declared-response-headers",
      [{ name: "x-request-proof", value: "bounded", }],
      b"",
      secret,
      9223372036854775807L,
      response_headers=Some(declared),
    )
    .unwrap()
  assert_eq(limited.status, 429)
  assert_eq(limited.body, b"{\"limited\":true}")
  assert_eq(
    limited.headers.map(field => (field.name, field.value, field.occurrences)),
    [
      ("retry-after", "30", 1),
      ("x-ratelimit-remaining", "0", 1),
      ("etag", "first", 2),
      ("x-proof", "first, second", 2),
    ],
  )
  guard client.request_bearer_file(
      Get,
      url + "/oversized-response-header",
      [],
      b"",
      secret,
      9223372036854775807L,
      response_headers=Some(declared),
    )
    is Err(CapacityExceeded) else {
    fail("oversized response header was accepted")
  }
  let without_headers = client
    .get_bearer_file(
      url + "/oversized-response-header",
      secret,
      9223372036854775807L,
    )
    .unwrap()
  assert_true(without_headers.headers.is_empty())
  guard client.get_bearer_file(url + "/credential", secret, 1L)
    is Err(DeadlineExpired) else {
    fail("expired credential deadline started an HTTPS request")
  }
  assert_true(client.close())
  assert_true(!client.close())
  guard client.post_json(url + "/probe", b"{}") is Err(Closed) else {
    fail("closed HTTPS client accepted another request")
  }
  guard client.get_bearer_file(
      url + "/credential",
      secret,
      9223372036854775807L,
    )
    is Err(Closed) else {
    fail("closed HTTPS client accepted a credential request")
  }
  let bounded = library.create_client(ca, cert, key, 4L, 2000, 5000).unwrap()
  guard bounded.post_json(url + "/probe", b"{}") is Err(CapacityExceeded) else {
    fail("oversized HTTPS response was accepted")
  }
  ignore(bounded.close())
  let cancelled = library.create_client(ca, cert, key, 64L, 2000, 5000).unwrap()
  assert_true(cancelled.cancel())
  guard cancelled.post_json(url + "/probe", b"{}") is Err(Cancelled) else {
    fail("cancelled HTTPS client started a request")
  }
  ignore(cancelled.close())
  let disconnected = library
    .create_client(ca, cert, key, 64L, 2000, 5000)
    .unwrap()
  guard disconnected.post_json(url + "/disconnect", b"{}") is Err(Transport(_)) else {
    fail("disconnected HTTPS exchange was accepted")
  }
  ignore(disconnected.close())
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BAD_CERT") is Some(bad_cert) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BAD_KEY") is Some(bad_key) else {
    return
  }
  let untrusted = library
    .create_client(ca, bad_cert, bad_key, 64L, 2000, 5000)
    .unwrap()
  guard untrusted.post_json(url + "/probe", b"{}") is Err(Transport(_)) else {
    fail("untrusted client certificate was accepted")
  }
  ignore(untrusted.close())
}

///|
test "native HTTPS client sends a per-request bearer credential file" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BEARER_URL") is Some(url) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BEARER_FOREIGN_URL")
    is Some(foreign) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BEARER_ROOT") is Some(root) else {
    return
  }
  let library = load_library(path).unwrap()
  let bearer = fn(name : String) {
    library
    .create_authenticated_client(
      ca,
      Bearer(root + "/" + name),
      256L,
      2000,
      5000,
    )
    .unwrap()
  }
  let control = bearer("control")
  let probes = fn() -> String {
    @utf8.decode_lossy(
      control.post_json(url + "/bearer/probes", b"{}").unwrap().body,
    )
  }
  // Neither a client certificate nor a bearer file is not a configuration.
  guard library.create_authenticated_client(
      ca,
      MutualTls("", ""),
      64L,
      2000,
      5000,
    )
    is Err(InvalidConfiguration) else {
    fail("a client with no authentication was accepted")
  }
  let rotating = bearer("rotating")
  let credential_file = root + "/rotating"
  assert_true(
    rotating.read_http_credential_file(credential_file, 1)
    is Err(CredentialUnavailable),
  )
  // The adopted Source policy can lend a larger bound for reading this file.
  let original = rotating
    .read_http_credential_file(credential_file, 65536)
    .unwrap()
  let request_original = () => {
    rotating.request_with_bearer(
      Post,
      url + "/bearer/probe",
      [],
      b"{}",
      AcquiredHeaderValue(original),
      9223372036854775807L,
    )
  }
  assert_eq(request_original().unwrap().status, 200)
  let put = rotating
    .request(
      Put,
      url + "/bearer/put",
      [{ name: "content-type", value: "application/octet-stream", }],
      b"chunk",
    )
    .unwrap()
  assert_eq(put.status, 200)
  assert_eq(put.body, b"{\"stored\":5}")
  // The configured credential is the only Authorization header.
  guard rotating.request(
      Post,
      url + "/bearer/probe",
      [{ name: "authorization", value: "Bearer other", }],
      b"{}",
    )
    is Err(InvalidRequest) else {
    fail("a caller Authorization header replaced the bearer credential")
  }
  assert_eq(probes(), "{\"probes\":2}")
  // An atomic replacement is used by the very next request.
  assert_eq(
    control.post_json(url + "/bearer/rotate-to-b", b"{}").unwrap().status,
    200,
  )
  assert_eq(request_original().unwrap().status, 401)
  assert_eq(probes(), "{\"probes\":3}")
  clear_native_http_credential(original)
  assert_eq(original, Bytes::make(original.length(), b'\x00'))
  assert_eq(
    rotating.post_json(url + "/bearer/probe", b"{}").unwrap().status,
    200,
  )
  // A replacement that is readable by others stops the request; the earlier
  // credential is not reused and nothing is sent.
  assert_eq(
    control.post_json(url + "/bearer/rotate-to-shared-mode", b"{}").unwrap().status,
    200,
  )
  guard rotating.post_json(url + "/bearer/probe", b"{}")
    is Err(CredentialUnavailable) else {
    fail("a shared-mode bearer credential was sent")
  }
  guard rotating.request(Put, url + "/bearer/put", [], b"chunk")
    is Err(CredentialUnavailable) else {
    fail("a shared-mode bearer credential was sent by request")
  }
  assert_eq(probes(), "{\"probes\":4}")
  for
    name in [
      "group-readable", "empty", "oversized", "invalid-characters", "two-newlines",
      "symlink", "missing",
    ] {
    guard bearer(name).post_json(url + "/bearer/probe", b"{}")
      is Err(CredentialUnavailable) else {
      fail("bearer credential file \{name} was sent")
    }
  }
  assert_eq(probes(), "{\"probes\":4}")
  // The size bound admits exactly 4096 token bytes.
  assert_eq(
    bearer("max").post_json(url + "/bearer/max", b"{}").unwrap().status,
    200,
  )
  // The adopted incremental path has its own 8192-byte file ceiling,
  // including the admitted LF, and uses the exact selected descriptor.
  if library.incremental_bearer_post_supported() {
    let directory = @filesystem.open_private_root(root).unwrap()
    let headers = projected_json_post_headers("authorization", "Bearer ", None).unwrap()
    let start_projected = (client : Client, name : String) => {
      let credential = directory.adopt_private_file_projection(name).unwrap()
      client.start_projected_json_post(
        url + "/bearer/projected-probe",
        headers,
        b"{}",
        credential,
        9223372036854775807L,
      )
    }
    assert_true(
      directory.adopt_private_file_projection("projected-oversized")
      is Err(GenerationMismatch),
    )
    for name in ["projected-invalid-padding", "two-newlines"] {
      let client = library
        .create_projected_bearer_client_with_custody(ca, 256L, 2000, 5000)
        .unwrap()
      assert_true(start_projected(client, name) is Err(CredentialUnavailable))
      assert_true(client.poll_bearer_post() is Err(Closed))
      client.close_bearer_post_in_original_scope().unwrap()
    }
    assert_eq(probes(), "{\"probes\":4}")
    let projected = library
      .create_projected_bearer_client_with_custody(ca, 256L, 2000, 5000)
      .unwrap()
    start_projected(projected, "projected-max").unwrap()
    let mut reply = None
    for _ in 0..<100 {
      if projected.poll_bearer_post(wait_milliseconds=50).unwrap()
        is Some(found) {
        reply = Some(found)
        break
      }
    }
    assert_eq(reply.unwrap().status, 200)
    assert_eq(reply.unwrap().body, b"{\"projected\":true}")
    projected.close_bearer_post_in_original_scope().unwrap()
    assert_true(projected.poll_bearer_post() is Err(Closed))
    assert_eq(probes(), "{\"probes\":5}")
    directory.close().unwrap()
  }
  // Redirects are not followed, so no credential reaches another origin.
  let redirected = control.post_json(url + "/bearer/redirect", b"{}").unwrap()
  assert_eq(redirected.status, 307)
  assert_eq(
    control.post_json(foreign + "/foreign/landing-count", b"{}").unwrap().body,
    b"{\"requests\":0,\"authorized\":0}",
  )
  // A plain-HTTP origin is refused before any request.
  guard control.post_json("http://127.0.0.1:1/bearer/probe", b"{}")
    is Err(InvalidRequest) else {
    fail("a bearer credential was offered to a plain-HTTP origin")
  }
  ignore(control.close())
  ignore(rotating.close())
}

///|
test "native HTTPS client combines a client certificate and a bearer credential" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL") is Some(url) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BEARER_ROOT") is Some(root) else {
    return
  }
  let library = load_library(path).unwrap()
  let both = library
    .create_authenticated_client(
      ca,
      MutualTlsAndBearer(cert, key, root + "/control"),
      64L,
      2000,
      5000,
    )
    .unwrap()
  let response = both.post_json(url + "/both", b"{}").unwrap()
  assert_eq(response.status, 200)
  assert_eq(response.body, b"{\"both\":true}")
  ignore(both.close())
  // Without the client certificate the mutual TLS server refuses the
  // connection, even with a valid bearer credential.
  let bearer_only = library
    .create_authenticated_client(ca, Bearer(root + "/control"), 64L, 2000, 5000)
    .unwrap()
  guard bearer_only.post_json(url + "/both", b"{}") is Err(Transport(_)) else {
    fail("a bearer credential replaced the required client certificate")
  }
  ignore(bearer_only.close())
  let mutual_only = library
    .create_authenticated_client(ca, MutualTls(cert, key), 64L, 2000, 5000)
    .unwrap()
  assert_eq(mutual_only.post_json(url + "/both", b"{}").unwrap().status, 401)
  ignore(mutual_only.close())
}

///|
fn adopted_mtls_fixture_pem(
  root : @filesystem.Root,
  name : String,
) -> Bytes raise {
  let generation = root.inspect_file_generation(name).unwrap().unwrap()
  let reader = root.open_file_reader_with_custody(name, generation).unwrap()
  defer reader.close().unwrap()
  let chunk = reader.next(16384).unwrap()
  let end = reader.next(1).unwrap()
  assert_true(end.eof && end.bytes.is_empty())
  chunk.bytes
}

///|
test "adopted mTLS borrows PEM and pins the leaf before one HTTP send" {
  guard @env.get_env_var("ACTQL_TEST_ADOPTED_MTLS_ROOT") is Some(directory) else {
    return
  }
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY").unwrap()
  let url = @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL").unwrap()
  let peer_fingerprint = @env.get_env_var("ACTQL_TEST_ADOPTED_MTLS_PIN").unwrap()
  let same_key_pin = @env.get_env_var("ACTQL_TEST_ADOPTED_MTLS_SAME_KEY_PIN").unwrap()
  let root = @filesystem.open_root(directory).unwrap()
  defer root.close().unwrap()
  let library = load_library(path).unwrap()
  defer library.close_checked().unwrap()
  let client = library
    .create_adopted_mtls_client_with_custody(64L, 2000, 5000)
    .unwrap()
  defer client.close_checked().unwrap()
  let original : NativeHttpAdoptedMtls = {
    ca_pem: adopted_mtls_fixture_pem(root, "ca.crt"),
    certificate_pem: adopted_mtls_fixture_pem(root, "client.crt"),
    key_pem: adopted_mtls_fixture_pem(root, "client.key"),
    peer_fingerprint,
  }
  let request_url = url + "/adopted-mtls"
  let request = credentials => {
    client.request_with_adopted_mtls(
      credentials,
      Post,
      request_url,
      [],
      b"original",
    )
  }
  assert_true(
    client.request(Post, request_url, [], b"original") is Err(InvalidRequest),
  )
  assert_true(
    request({ ..original, peer_fingerprint: "invalid", }) is Err(InvalidRequest),
  )
  // This alternate leaf was signed by the same CA for the same public key.
  assert_true(
    request({ ..original, peer_fingerprint: same_key_pin, })
    is Err(Transport(_)),
  )
  assert_true(
    request({
      ..original,
      ca_pem: adopted_mtls_fixture_pem(root, "foreign-ca.crt"),
    })
    is Err(Transport(_)),
  )
  let response = request(original).unwrap()
  assert_eq(response.status, 307)
  assert_eq(response.body, b"accepted")
  assert_true(
    request({ ..original, peer_fingerprint: same_key_pin, })
    is Err(Transport(_)),
  )
  assert_true(
    client.request_with_adopted_mtls(
      original,
      Post,
      url + "/adopted-mtls-disconnect",
      [],
      b"original",
    )
    is Err(Transport(_)),
  )
}

///|
test "native HTTPS client borrows resolved bearer only for the current send" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_URL") is Some(url) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CERT") is Some(cert) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_KEY") is Some(key) else {
    return
  }
  let library = load_library(path).unwrap()
  let has_tls_cleanup = retirement_fixture_has_tls_cleanup(library)
  let client = library.create_client(ca, cert, key, 64L, 2000, 5000).unwrap()
  let resolved = client
    .request_with_bearer(
      Get,
      url + "/credential",
      [],
      b"",
      ResolvedBearer(b"native-secret"),
      9223372036854775807L,
    )
    .unwrap()
  assert_eq(resolved.status, 200)
  assert_eq(resolved.body, b"{\"authorized\":true}")
  let checks = Ref(0)
  let invalid_secret = client.request_with_bearer(
    Get,
    url + "/credential",
    [],
    b"",
    ResolvedBearer(b"native-secret\nother"),
    9223372036854775807L,
    before_send=() => {
      checks.val += 1
      true
    },
  )
  assert_true(invalid_secret is Err(CredentialUnavailable))
  assert_eq(checks.val, 0)
  let refused = client.request_with_bearer(
    Get,
    url + "/credential",
    [],
    b"",
    ResolvedBearer(b"native-secret"),
    9223372036854775807L,
    before_send=() => {
      checks.val += 1
      false
    },
  )
  assert_true(refused is Err(Cancelled))
  assert_eq(checks.val, 1)
  assert_true(client.close())
  require_constructor_library_retirement(library, has_tls_cleanup)
}

///|
test "native HTTPS bearer client requires a credential from the current request" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_LIBRARY") is Some(path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_BEARER_URL") is Some(origin) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_HTTP_CA") is Some(ca) else {
    return
  }
  let url = origin + "/bearer/current"
  let library = load_library(path).unwrap()
  let has_tls_cleanup = retirement_fixture_has_tls_cleanup(library)
  let client = library
    .create_authenticated_client(ca, RequestBearer, 64L, 2000, 5000)
    .unwrap()
  assert_true(client.request(Get, url, [], b"") is Err(InvalidRequest))
  assert_true(client.post_json(url, b"{}") is Err(InvalidRequest))
  let overrun = client.request_with_bearer(
    Get,
    url,
    [],
    b"",
    ResolvedBearer(b"native-secret"),
    9223372036854775807L,
    max_response_bytes=Some(4),
  )
  assert_true(overrun is Err(CapacityExceeded))
  let sent = Ref(false)
  assert_true(
    client.request_with_bearer(
      Get,
      url,
      [],
      b"",
      ResolvedBearer(b"native-secret"),
      9223372036854775807L,
      max_response_bytes=Some(65),
      before_send=() => {
        sent.val = true
        true
      },
    )
    is Err(InvalidRequest),
  )
  assert_false(sent.val)
  assert_eq(client.response_limit().unwrap(), 64L)
  let received = client
    .request_with_bearer(
      Get,
      url,
      [],
      b"",
      ResolvedBearer(b"native-secret"),
      9223372036854775807L,
      max_secret_bytes=65536,
    )
    .unwrap()
  assert_eq(received.status, 200)
  assert_eq(received.body, b"{\"authorized\":true}")
  assert_true(client.request(Get, url, [], b"") is Err(InvalidRequest))
  assert_true(client.close())
  require_constructor_library_retirement(library, has_tls_cleanup)
}
