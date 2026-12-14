///|
#external
pub type JsSnowflakeValue

///|
priv struct Settings {
  request_id : String
  warehouse : String
  role : String
  timeout : Int32
  max_requests : Int32
  max_request_bytes : Int32
  max_decoded_bytes : Int32
  poll_delay_ms : Int32
  authentication_type : String
}

///|
priv struct RecordedFailure {
  cause : @journal.HostError
}

///|
priv struct ManagedRead {
  settings : Settings
  mut read : @snowflake.Read?
  mut statement : @snowflake.StatementRead?
  mut started : Bool
  mut attempted : Bool
  mut pending : Bool
  mut last_response : JsSnowflakeValue?
  mut recording_failure : RecordedFailure?
}

///|
fn[T] unwrap(result : Result[T, @journal.HostError]) -> T {
  match result {
    Ok(value) => value
    Err(cause) => {
      @journal.abort_write(cause)
      panic()
    }
  }
}

///|
fn[T, Issue] checked(result : Result[T, Issue]) -> T {
  unwrap(result.map_err(issue => host_failure(erase(issue))))
}

///|
async fn[T] await_port(
  action : () -> @js_async.Promise[T],
) -> Result[T, @journal.HostError] noraise {
  let interrupted = @journal.coded_error("SnowflakeReadInterrupted")
  @journal.await_value(action, error => error, interrupted) catch {
    _ => Err(interrupted)
  }
}

///|
fn ManagedRead::consume(
  self : Self,
  read : @snowflake.Read,
  statement : @snowflake.StatementRead,
  request : @snowflake.StatementRequest,
  response : JsSnowflakeValue,
  status : Int32,
  charge : @rows.RowPageCharge,
  ports : JsSnowflakeValue,
) -> Int32 {
  let adopt : (
    @snowflake.StatementRead,
    @snowflake.StatementRequest,
    Int32,
    @rows.RowPageCharge,
  ) -> @snowflake.StatementResponse = port(ports, "adopt")
  let ticket = adopt(statement, request, status, charge)
  let gunzip : (Bytes, Int32) -> Bytes = port(ports, "gunzip")
  let decoded = unwrap(
    match
      @journal.attempt(() => {
        let wire = response_body(response)
        match @http.http_read_coding(response_encoding(response)) {
          Some(Identity) => wire
          Some(Gzip) => gunzip(wire, self.settings.max_decoded_bytes)
          None =>
            unwrap(
              Err(@journal.coded_error("UnsupportedSnowflakeResponseEncoding")),
            )
        }
      }) {
      Ok(decoded) => Ok(decoded)
      Err(cause) => {
        let refuse : (@snowflake.StatementRead, @snowflake.StatementResponse) -> Unit = port(
          ports, "refuse",
        )
        if @journal.attempt(() => refuse(statement, ticket)) is Err(error) {
          self.recording_failure = Some({ cause: error, })
        }
        Err(cause)
      }
    },
  )
  let (_, before) = @snowflake.result_read_usage(read)
  checked(
    @snowflake.accept_charged_statement_response(statement, ticket, decoded),
  )
  let (_, after) = @snowflake.result_read_usage(read)
  (after - before).to_int()
}

///|
async fn ManagedRead::exchange(
  self : Self,
  read : @snowflake.Read,
  statement : @snowflake.StatementRead,
  request : @snowflake.StatementRequest,
  ports : JsSnowflakeValue,
) -> Result[@http.AsyncQueryObservation, @journal.HostError] noraise {
  let send : (() -> JsSnowflakeValue) -> @js_async.Promise[JsSnowflakeValue] = port(
    ports, "send",
  )
  let request_attempted = Ref(false)
  let result = await_port(() => {
    send(() => {
      let descriptor = make_request(
        request,
        @snowflake.statement_request_method(request),
        @snowflake.statement_request_path(request),
        @snowflake.statement_request_body(request),
        self.settings.authentication_type,
      )
      checked(@snowflake.attempt_statement_request(statement, request))
      request_attempted.val = true
      self.attempted = true
      descriptor
    })
  })
  let response = match result {
    Ok(response) => response
    Err(cause) => {
      if request_attempted.val {
        match @snowflake.mark_statement_response_unknown(statement, request) {
          Ok(_) | Err(TransportUnknown) => ()
          Err(issue) =>
            self.recording_failure = Some({ cause: host_failure(erase(issue)), })
        }
      }
      return Err(cause)
    }
  }
  self.last_response = Some(response)
  let status = response_status(response)
  if status == 202 {
    self.pending = true
  }
  let consume : ((@rows.RowPageCharge) -> Int32) -> @js_async.Promise[Unit] = port(
    ports, "consume",
  )
  match
    await_port(() => {
      consume(charge => {
        self.consume(read, statement, request, response, status, charge, ports)
      })
    }) {
    Ok(_) =>
      Ok(
        if status == 202 {
          @http.ProviderPending
        } else {
          @http.ProviderReceived
        },
      )
    Err(cause) => Err(cause)
  }
}

///|
async fn ManagedRead::execute(
  self : Self,
  ports : JsSnowflakeValue,
) -> Result[Unit, @journal.HostError] noraise {
  guard !self.started && self.read is Some(read) else {
    return Err(@journal.coded_error("ForeignSnowflakeReadPreparation"))
  }
  self.started = true
  let settings = self.settings
  let statement = match
    @snowflake.prepare_statement_read(
      read,
      settings.request_id,
      settings.warehouse,
      settings.role,
      settings.timeout,
      settings.max_requests,
      settings.max_request_bytes,
    ) {
    Ok(statement) => statement
    Err(issue) => return Err(host_failure(erase(issue)))
  }
  self.statement = Some(statement)
  let next : (@snowflake.StatementRead) -> @snowflake.StatementRequest? = port(
    ports, "next",
  )
  let wait : (Int32) -> @js_async.Promise[Unit] = port(ports, "wait")
  let exchange = async fn(request) {
    self.exchange(read, statement, request, ports)
  }
  let result = @http.drive_async_query_job(
    () => @journal.attempt(() => next(statement)),
    exchange,
    exchange,
    WhilePending,
    settings.poll_delay_ms,
    ms => await_port(() => wait(ms)),
  ) catch {
    _ => Err(@journal.coded_error("SnowflakeReadInterrupted"))
  }
  if result is Err(_) {
    return result
  }
  if !@snowflake.statement_read_complete(statement) {
    return Err(@journal.coded_error("SnowflakeReadIncomplete"))
  }
  self.pending = false
  Ok(())
}

///|
fn ManagedRead::on_error(
  self : Self,
  cause : @journal.HostError,
  retained : JsSnowflakeValue,
  confirm_stop : () -> Bool,
  make_error : (@journal.HostError, String) -> @journal.HostError,
) -> @journal.HostError {
  let observation = select_observation(retained, self.last_response)
  let mut cleanup_failure = None
  let mut outcome = if self.attempted { "unknown" } else { "not_started" }
  if self.attempted &&
    !self.pending &&
    observed_rejection(observation, self.last_response) {
    match @journal.attempt(confirm_stop) {
      Ok(true) => outcome = "stopped"
      Ok(false) => ()
      Err(error) => cleanup_failure = Some({ cause: error, })
    }
  }
  let failure = make_error(cause, outcome)
  set_observation(failure, observation)
  if cleanup_failure is Some(error) {
    set_detail(failure, "cleanupFailure", error.cause)
  }
  if self.recording_failure is Some(error) {
    set_detail(failure, "recordingFailure", error.cause)
  }
  if self.statement is Some(statement) {
    set_original(
      failure,
      @snowflake.statement_read_request_id(statement),
      @snowflake.statement_read_handle(statement),
    )
  }
  failure
}

///|
pub fn managed_read(
  read : @snowflake.Read,
  request_id : String,
  warehouse : String,
  role : String,
  timeout : Int32,
  max_requests : Int32,
  max_request_bytes : Int32,
  max_decoded_bytes : Int32,
  poll_delay_ms : Int32,
  authentication_type : String,
  retire : (@snowflake.Read) -> Bool,
) -> JsSnowflakeValue {
  let owner : ManagedRead = {
    settings: {
      request_id,
      warehouse,
      role,
      timeout,
      max_requests,
      max_request_bytes,
      max_decoded_bytes,
      poll_delay_ms,
      authentication_type,
    },
    read: Some(read),
    statement: None,
    started: false,
    attempted: false,
    pending: false,
    last_response: None,
    recording_failure: None,
  }
  bind_read(
    ports => {
      settle_read(
        @js_async.Promise::from_async(() => {
          match owner.execute(ports) {
            Ok(_) => successful_read()
            Err(cause) => failed_read(cause)
          }
        }),
      )
    },
    (cause, retained, stop, make_error) => {
      owner.on_error(cause, retained, stop, make_error)
    },
    () => {
      guard owner.read is Some(read) else { return true }
      if !retire(read) {
        return false
      }
      owner.read = None
      owner.statement = None
      owner.last_response = None
      owner.recording_failure = None
      true
    },
  )
}
