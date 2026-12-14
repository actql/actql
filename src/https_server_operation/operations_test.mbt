///|
test "declared and read bytes share the configured request ceiling" {
  inspect(
    @https_server_operation.declared_body_fits("65536", 65536L),
    content="true",
  )
  inspect(
    @https_server_operation.declared_body_fits("65537", 65536L),
    content="false",
  )
  inspect(
    @https_server_operation.declared_body_fits("065536", 65536L),
    content="false",
  )
  inspect(
    @https_server_operation.declared_body_fits(
      "9223372036854775808", 9223372036854775807L,
    ),
    content="false",
  )
  let body = @https_server_operation.BodyBudget::new(65536L)
  inspect(body.read_count(0L, 65536L), content="65536")
  inspect(body.accept(65531L), content="true")
  inspect(body.read_count(24L, 65536L), content="6")
  inspect(body.accept(6L), content="false")
  inspect(body.accept(5L), content="true")
  inspect(body.received(), content="65536")
  inspect(body.read_count(0L, 65536L), content="1")
  inspect(
    @https_server_operation.BodyBudget::exact("064", "64") is None,
    content="true",
  )
  inspect(
    @https_server_operation.declared_body_matches("64", 64L),
    content="true",
  )
  inspect(
    @https_server_operation.declared_body_matches("64", 63L),
    content="false",
  )
  inspect(
    @https_server_operation.declared_body_matches("064", 64L),
    content="false",
  )
  let exact = @https_server_operation.BodyBudget::exact("64", "64").unwrap()
  inspect(exact.accept(63L), content="true")
  inspect(exact.complete(), content="false")
  inspect(exact.accept(1L), content="true")
  inspect(exact.complete(), content="true")
}

///|
test "queued native requests and the streaming listener use explicit closure phases" {
  inspect(
    @https_server_operation.native_ingress_status(false, false, true),
    content="0",
  )
  inspect(
    @https_server_operation.native_ingress_status(false, true, true),
    content="429",
  )
  inspect(
    @https_server_operation.native_ingress_status(false, false, false),
    content="429",
  )
  inspect(
    @https_server_operation.native_ingress_status(true, true, false),
    content="503",
  )
  let listener = @https_server_operation.ListenerProgress::new()
  inspect(listener.draining(1), content="false")
  inspect(listener.stop_admission(), content="true")
  inspect(listener.stop_admission(), content="false")
  inspect(listener.accepting(), content="false")
  inspect(listener.draining(1), content="true")
  inspect(listener.draining(0), content="false")
  inspect(listener.listener_closed(), content="false")
  listener.record_listener_closed()
  inspect(listener.listener_closed(), content="true")
  inspect(listener.finished(), content="false")
  listener.finish()
  inspect(listener.finished(), content="true")
}

///|
test "response writes cannot begin before the head or after the end" {
  let stream = @https_server_operation.ResponseProgress::new(Some(64L))
  inspect(stream.write(1L), content="false")
  inspect(stream.may_reply(true), content="false")
  inspect(stream.start(200, false, () => ()), content="true")
  inspect(
    stream.start(201, false, () => abort("duplicate head")),
    content="false",
  )
  inspect(stream.write(65L), content="false")
  inspect(stream.write(64L), content="true")
  inspect(stream.end(), content="true")
  inspect(stream.write(0L), content="false")
  inspect(stream.end(), content="false")
  let buffered = @https_server_operation.ResponseProgress::new(Some(64L))
  inspect(buffered.buffered(65L), content="false")
  inspect(buffered.buffered(64L), content="true")
  inspect(buffered.buffered(64L), content="false")
}
