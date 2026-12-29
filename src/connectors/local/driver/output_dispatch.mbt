///|
pub fn configure_local_retained_output(
  installed : LocalDispatchModule,
  limits : @local.LocalExportLimits,
  milliseconds : Int64?,
) -> Result[Unit, LocalDispatchIssue] {
  if installed.policy_sealed ||
    installed.output_policy is Some(_) ||
    installed.import_policy is None ||
    @strategy.strategy_history_count(installed.run) != 0 ||
    !local_retained_output_policy_valid(limits, milliseconds) {
    return Err(Configuration(InvalidLimits))
  }
  installed.preparation = local_dispatch_preparation_policies(
    installed.preparation,
    installed.import_policy,
    installed.import_metadata,
    Some((limits, milliseconds)),
  )
  installed.output_policy = Some((limits, milliseconds))
  Ok(())
}

///|
pub struct LocalRetainedRepresentation {
  material : @execution.RetainedOutputMaterial
  readable : (@execution.ProducerRead) -> Bool
}

///|
pub struct LocalExportContent {
  cid : String
  bytes : Int32
  rows : Int32
  tail : String
  bind : (() -> Bool) -> Result[LocalRetainedRepresentation, LocalDispatchIssue]
}

///|
pub struct LocalOutputTransfer {
  key : String
  limits : @local.LocalExportLimits
  install : (() -> Bool) -> Result[Unit, LocalDispatchIssue]
  begin : () -> Result[Unit, LocalDispatchIssue]
  prepare : (Int32) -> Result[(Bool, Int32), LocalDispatchIssue]
  next : () -> Result[String?, LocalDispatchIssue]
  advance : (Int32) -> Result[
    @execution.CompletedOutputExportAdvance,
    LocalDispatchIssue,
  ]
  finish : () -> Result[LocalExportContent, LocalDispatchIssue]
  refresh : () -> Result[Bool, LocalDispatchIssue]
}

///|
fn local_output_transfer(
  run : @strategy.CapturedDAG,
  ticket : @strategy.TaskExecution,
  attempt : @local.LocalMaterializingAttempt,
  index : Int32,
  limits : @local.LocalExportLimits,
  reserve~ : ((Int64, Int64) -> Result[Unit, LocalDispatchIssue])? = None,
) -> LocalOutputTransfer {
  let issue = fn(value) {
    LocalDispatchIssue::Preparation(Materializing(value))
  }
  let original : LocalOutputTransfer = {
    key: "task-" + index.to_string(),
    limits,
    install: check => {
      @local.install_local_export_retention(attempt, check).map_err(issue)
    },
    begin: () => @local.begin_local_output_export(attempt).map_err(issue),
    prepare: quantum => {
      @local.advance_local_output_export_preparation(attempt, quantum).map_err(
        issue,
      )
    },
    next: () => @local.next_local_output_export(attempt).map_err(issue),
    advance: quantum => {
      @local.advance_local_output_export(attempt, quantum).map_err(issue)
    },
    finish: () => {
      @local.finish_local_output_export(attempt)
      .map(value => {
        let (content, tail) = value
        let (cid, bytes, _, rows) = @execution.output_stream_identity(content)
        {
          cid,
          bytes,
          rows,
          tail,
          bind: available => {
            let handle = @execution.retain_admitted_output_stream(
              content,
              (),
              available,
            )
            @local.bind_local_output_export(
              attempt,
              @execution.retained_output_material(handle),
            )
            .map(_ => {
              material: @execution.retained_output_material(handle),
              readable: input => {
                @execution.retained_producer_payload(handle, input) is Some(_)
              },
            })
            .map_err(issue)
          },
        }
      })
      .map_err(issue)
    },
    refresh: () => {
      @strategy.refresh_task_execution_cleanup(run, ticket).map_err(value => {
        Execution(Physical(value))
      })
    },
  }
  guard reserve is Some(grow) else { return original }
  let emitted = Ref(0L)
  let working = Ref(0L)
  let retained = Ref(0L)
  let failed : Ref[LocalDispatchIssue?] = Ref(None)
  // Export file and reference custody overlap. Both callbacks submit the
  // combined extent to the same Task, including when a row has no payload yet.
  let inventory = Ref(0L)
  let scratch = Ref(0L)
  // Schema traversal ends before row emission. Keep its peak on the same
  // Task without adding it to the later file and reference workspace.
  let metadata_peak = Ref(0L)
  let resize = fn(w, r, roots, temporary, peak) {
    guard @execution.checked_preparation_add_product(r, roots, 1L)
      is Some(total_r) &&
      @execution.checked_preparation_add_product(w, roots, 1L) is Some(total_w) &&
      @execution.checked_preparation_add_product(total_w, temporary, 1L)
      is Some(total_w) else {
      failed.val = Some(Configuration(InvalidLimits))
      return false
    }
    match grow(Int64::max(peak, total_w), total_r) {
      Err(issue) => {
        failed.val = Some(issue)
        false
      }
      Ok(_) => {
        working.val = w
        retained.val = r
        inventory.val = roots
        scratch.val = temporary
        metadata_peak.val = peak
        true
      }
    }
  }
  let fund_metadata = fn(capacity) {
    let bytes = @execution.execution_capacity_execution_bytes(capacity)
    bytes <= metadata_peak.val ||
    resize(working.val, retained.val, inventory.val, scratch.val, bytes)
  }
  let prepare = fn(quantum) {
    @local.advance_local_output_export_preparation(
      attempt,
      quantum,
      before_metadata=Some(fund_metadata),
    ).map_err(value => failed.val.unwrap_or(issue(value)))
  }
  let fund_references = fn(additional, temporary) {
    guard @execution.checked_preparation_add_product(
        inventory.val,
        additional,
        1L,
      )
      is Some(next) else {
      failed.val = Some(Configuration(InvalidLimits))
      return false
    }
    resize(
      working.val,
      retained.val,
      next,
      Int64::max(scratch.val, temporary),
      metadata_peak.val,
    )
  }
  let fund = fn(
    pending : Int32,
  ) -> Result[Bool, @execution.CompletedExportIssue] {
    guard pending >= 0 else { return Err(Admission(InvalidCaptureLimits)) }
    guard @execution.checked_preparation_add_product(
        emitted.val,
        pending.to_int64(),
        8L,
      )
      is Some(w) &&
      @execution.checked_preparation_add_product(
        emitted.val,
        pending.to_int64(),
        1L,
      )
      is Some(r) else {
      return Err(Admission(InvalidCaptureLimits))
    }
    // The sealed file is consumed after Task completion. Its verifier and
    // frame aliases are bounded by this SAME frame policy and actual file
    // prefix, so retain that reusable window rather than ended writer E.
    guard @execution.checked_preparation_add_product(
        r,
        Int64::min(r, limits.max_batch_bytes.to_int64()),
        8L,
      )
      is Some(r) else {
      return Err(Admission(InvalidCaptureLimits))
    }
    let w = Int64::max(working.val, Int64::max(w, r))
    let r = Int64::max(retained.val, r)
    if !resize(w, r, inventory.val, scratch.val, metadata_peak.val) {
      return Err(Admission(CaptureLimit))
    }
    Ok(true)
  }
  let observe = fn(part : String) {
    match managed_row_transfer_bytes(part, limits.wire.max_bytes) {
      Err(issue) => Err(issue)
      Ok(bytes) => {
        guard @execution.checked_preparation_add_product(emitted.val, bytes, 1L)
          is Some(next) &&
          (reserve is None || next <= retained.val) else {
          return Err(Configuration(InvalidLimits))
        }
        emitted.val = next
        Ok(())
      }
    }
  }
  {
    ..original,
    prepare,
    next: () => {
      // Preserve the blocking port's metadata preparation before entering the
      // same stream with its before-commit growth callback.
      while true {
        match prepare(64) {
          Ok((true, _)) => break
          Ok((false, _)) => ()
          Err(value) => return Err(value)
        }
      }
      let mut complete = false
      let mut batch : String? = None
      while !complete && batch is None {
        let value = match
          @local.advance_local_output_export(
            attempt,
            64,
            before_batch_growth=Some(fund),
            fund_references=Some(fund_references),
          ) {
          Ok(value) => value
          Err(value) => return Err(failed.val.unwrap_or(issue(value)))
        }
        batch = value.batch
        complete = value.complete
      }
      if batch is Some(part) {
        match observe(part) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      }
      Ok(batch)
    },
    advance: quantum => {
      @local.advance_local_output_export(
        attempt,
        quantum,
        before_batch_growth=Some(fund),
        fund_references=Some(fund_references),
      )
      .map_err(value => failed.val.unwrap_or(issue(value)))
      .bind(value => {
        if value.batch is Some(part) {
          match observe(part) {
            Err(issue) => return Err(issue)
            Ok(_) => ()
          }
        }
        Ok(value)
      })
    },
    finish: () => {
      match fund(if emitted.val == 0L { 2 } else { 1 }) {
        Ok(true) => ()
        _ => return Err(failed.val.unwrap_or(Configuration(InvalidLimits)))
      }
      @local.finish_local_output_export(attempt)
      .map_err(issue)
      .bind(value => {
        let (content, tail) = value
        match observe(tail) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        let (cid, bytes, _, rows) = @execution.output_stream_identity(content)
        Ok({
          cid,
          bytes,
          rows,
          tail,
          bind: available => {
            let handle = @execution.retain_admitted_output_stream(
              content,
              (),
              available,
            )
            @local.bind_local_output_export(
              attempt,
              @execution.retained_output_material(handle),
            )
            .map(_ => {
              material: @execution.retained_output_material(handle),
              readable: input => {
                @execution.retained_producer_payload(handle, input) is Some(_)
              },
            })
            .map_err(issue)
          },
        })
      })
    },
  }
}
