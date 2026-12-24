///|
fn[T] LocalCommandPreparationOriginal::require_model_step(
  self : Self,
  result : Result[T, @local_host.NativeClientMockModelIssue],
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandBusinessModel(issue))
      stop("LocalOriginalModelExecutionUnavailable")
    }
  }
}

///|
// One durable settlement shared by the standalone Model loop and its
// configured Local task boundary. The existing Store and Journal ACKs
// must both precede the next Core step.
fn LocalCommandBusinessPreparation::settle_original_model_step(
  self : Self,
  work : @local_host.NativeClientMockModelWork,
  store : @local_store.Store,
  installation : LocalRunInstallation,
  model_max_work : Int32,
) -> Unit raise ClientStop {
  let settle = work.settle_original_model_step(
    store,
    @model.model_call_settlement_export_limits(
      native_mock_effect_record_bytes(installation),
      model_max_work,
    ),
    step => {
      Ok(
        self.original.with_business_request(self.capture, () => {
          match step() {
            Ok(value) => value
            Err(message) => stop(message)
          }
        }),
      ) catch {
        ClientStop(message) => Err(message)
      }
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelExecutionUnavailable"
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelSettlementExportUnavailable"
    },
  )
  if settle is Err(message) {
    stop(message)
  }
}

///|
fn LocalCommandBusinessPreparation::drive_original_model_io(
  self : Self,
  work : @local_host.NativeClientMockModelWork,
  store : @local_store.Store,
  require_call~ : Bool = false,
  record_dispatch_refusal~ : ((@local_values.LocalModelDispatchRefusal) -> Unit)? = None,
) -> Unit raise ClientStop {
  let transport_unavailable = "LocalOriginalModelTransportUnavailable"
  let dispatch_refused = Ref(false)
  let result = work.drive_native_model_http_step(
    self.original.runtime,
    store,
    issue => {
      if record_dispatch_refusal is Some(record) &&
        issue.native_http_dispatch_refusal() is Some(refusal) {
        dispatch_refused.val = true
        record(refusal)
        return transport_unavailable
      }
      self.original.retain_primary(CommandBusinessModel(issue))
      transport_unavailable
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelRawUnavailable"
    },
    issue => {
      self.original.retain_primary(CommandBusinessModel(issue))
      "LocalOriginalModelExecutionUnavailable"
    },
    missing_call=if require_call {
      Some(() => transport_unavailable)
    } else {
      None
    },
  )
  if result is Err(message) {
    if !dispatch_refused.val {
      stop(message)
    }
  }
}
