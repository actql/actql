///|
/// Adapt the existing bounded sort, identity scan and Content encoder to one
/// registered Relation-chain child. This is not another Run or ledger owner.
/// Physical Store work is retained by its installed port while Local yields.
pub(all) struct ClientLocalContentPhysicalPort {
  cancel : () -> Bool
  stopped : () -> Bool
  cleanup : () -> Result[Bool, @connector.FixedComputeIssue]
}

///|
struct ClientLocalContentStep {
  barrier : @lower.PreparedSerialization
  sort : @local.ManagedProviderExecution?
  mut producer : @execution.ProducerRead?
  mut borrowed : @execution.SerializationInputRead?
  encoder : @publication.ContentByteEncoder
  mut workspace : ClientSerializationWorkspaceLimits
  startup_workspace : @execution.ExecutionCapacity
  sequence : @execution.GeneratedSequence
  mut measurement : (
    @execution.SerializationInputRead,
    @execution.CompletedSerializationMeasure,
  )?
  physical : ClientLocalContentPhysicalPort
  max_work : Int32
  mut input : @publication_host.ClientSerializationInput?
  mut identity : @execution.CompletedRelationIdentityScan?
  mut receipt : @execution.CompletedRelationExportReceipt?
  mut row : Int32
  mut ready : Bool
  mut piece : String?
  mut backing : @publication.GeneratedContentBacking?
  mut revision : Int32
  mut bytes : @publication.ContentByteCompletion?
  mut generation : @publication_host.ClientSerializationGeneration?
  mut output : @execution.CompletedOutput?
  mut phase : Int32
  mut cancelled : Bool
  mut cleaned : Bool
  mut physical_cleaned : Bool
  mut sort_cleaned : Bool
}

///|
fn client_content_step_matches(
  sequence : @execution.GeneratedSequence,
  barrier : @lower.PreparedSerialization,
) -> Bool {
  let step = @lower.serialization_step(barrier)
  physical_equal(
    @execution.generated_sequence_owner(sequence),
    @lower.serialization_owner(barrier),
  ) &&
  @execution.generated_sequence_step_count(sequence) == 1 &&
  @execution.generated_sequence_step_index_at(sequence, 0) == Some(step) &&
  @execution.generated_sequence_step_at(sequence, 0)
  is Some(@lower.SerializationBoundary(actual)) &&
  actual == step
}

///|
/// The original task reserves this actual family envelope before invoking
/// start. No prefix attempt or second reservation is created by this child.
pub fn client_effect_content_local_provider(
  prepared : @publication_host.PreparedClientEffectComputation,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  workspace : ClientSerializationWorkspaceLimits,
  physical : ClientLocalContentPhysicalPort,
  retain : (ClientLocalContentStep) -> Bool,
  recovery~ : ClientRetainedContentOutput? = None,
  buffer_output~ : Bool = false,
) -> @local.ManagedProvider? {
  guard prepare_client_effect_content_prefix(
      prepared, task, step, installed_contracts, values_body, fragment_body, ordered_body,
    )
    is Some((barrier, prefix)) else {
    return None
  }
  client_content_local_provider_owned(
    barrier, prefix, task, execution, measurement, workspace, physical, retain, recovery,
    buffer_output,
  )
}

///|
// The checked Pure/Model path uses the same Content child, encoder, physical
// piece ACK and cleanup Owner as Effect computation. This factory is not an
// original-Scope admission or a normal physical profile supplier.
pub fn client_content_local_provider(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  workspace : ClientSerializationWorkspaceLimits,
  physical : ClientLocalContentPhysicalPort,
  retain : (ClientLocalContentStep) -> Bool,
  recovery~ : ClientRetainedContentOutput? = None,
  buffer_output~ : Bool = false,
) -> @local.ManagedProvider? {
  guard @publication_host.prepare_client_serialization(
      prepared,
      task,
      step,
      max_work=10000,
    )
    is Ok(barrier) &&
    prepare_client_serialization_prefix_owned(
      Pure(prepared),
      task,
      step,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
    )
    is Some(prefix) else {
    return None
  }
  client_content_local_provider_owned(
    barrier, prefix, task, execution, measurement, workspace, physical, retain, recovery,
    buffer_output,
  )
}

///|
fn client_content_local_provider_owned(
  barrier : @lower.PreparedSerialization,
  prefix : @execution.GeneratedSequence,
  task : Int32,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  workspace : ClientSerializationWorkspaceLimits,
  physical : ClientLocalContentPhysicalPort,
  retain : (ClientLocalContentStep) -> Bool,
  recovery : ClientRetainedContentOutput?,
  buffer_output : Bool,
) -> @local.ManagedProvider? {
  let step = @lower.serialization_step(barrier)
  if recovery is Some(metadata) {
    guard client_content_completion_binding(
        metadata.generation,
        metadata.run,
        metadata.definition,
        metadata.store_cid,
      ) ==
      Some(metadata.binding) &&
      @publication_host.client_compiled_run_serialization(metadata.run)
      is Some(component) &&
      component.task == task &&
      component.step == step &&
      physical_equal(
        @lower.serialization_owner(component.barrier),
        @lower.serialization_owner(barrier),
      ) &&
      client_retained_content_capacity() is Some(capacity) else {
      return None
    }
    let opened = Ref(false)
    return Some(
      @local.managed_provider_with_inputs(
        sequence => client_content_step_matches(sequence, barrier),
        sequence => {
          if client_content_step_matches(sequence, barrier) {
            Some(capacity)
          } else {
            None
          }
        },
        (sequence, inputs, max_rows, _, limits) => {
          if opened.val ||
            !client_content_step_matches(sequence, barrier) ||
            max_rows < 1 {
            return Err(@connector.ComputeUnsupported)
          }
          guard inputs is [@local.RelationInput(read)] &&
            @execution.producer_read_matches_operation_input(
              read,
              @lower.serialization_owner(barrier),
              step,
              0,
            ) else {
            return Err(@connector.Execution(@execution.InputSet))
          }
          match
            client_retained_content_execution(
              metadata,
              prefix,
              barrier,
              physical,
              limits.max_work,
            ) {
            Ok(value) => {
              opened.val = true
              Ok(value)
            }
            Err(issue) => Err(issue)
          }
        },
      ),
    )
  }
  let content_rows = workspace.export_limits.max_rows
  let sort = if @pipeline.serialization_sort(
      @lower.serialization_checked(barrier),
    )
    is Some(_) {
    let sort_execution = {
      ..execution,
      rows: { ..execution.rows, max_rows: content_rows, },
    }
    guard @execution.select_generated_sequence_step(prefix, step)
      is Some(sequence) &&
      @local.local_bounded_relation_provider(
        sort_execution, measurement, sequence,
      )
      is Some(provider) &&
      @local.managed_provider_capacity(provider, sequence) is Some(capacity) else {
      return None
    }
    Some((sequence, provider, capacity))
  } else {
    None
  }
  let sort_capacity = match sort {
    Some((_, _, capacity)) => capacity
    None => @execution.execution_capacity(0L, 0L).unwrap()
  }
  guard client_serialization_start_capacity(workspace)
    is Some(workspace_capacity) &&
    @execution.add_execution_capacity(sort_capacity, workspace_capacity)
    is Some(capacity) else {
    return None
  }
  // Explicit envelope for this adapter's roots, pending-piece slot and phase
  // handles, in addition to the existing sort/identity/encoder allowances.
  guard @execution.execution_capacity(32L * 256L, 32L * 256L) is Some(handles) &&
    @execution.add_execution_capacity(capacity, handles) is Some(capacity) &&
    client_content_completion_export_capacity() is Some(completion_export) &&
    @execution.add_execution_capacity(capacity, completion_export)
    is Some(capacity) else {
    return None
  }
  let opened = Ref(false)
  Some(
    @local.managed_provider_with_inputs(
      sequence => client_content_step_matches(sequence, barrier),
      sequence => {
        if client_content_step_matches(sequence, barrier) {
          Some(capacity)
        } else {
          None
        }
      },
      (sequence, inputs, max_rows, max_value_bytes, limits) => {
        if opened.val ||
          !client_content_step_matches(sequence, barrier) ||
          max_rows < 1 {
          return Err(@connector.ComputeUnsupported)
        }
        guard inputs is [@local.RelationInput(read)] &&
          @execution.producer_read_matches_operation_input(
            read,
            @lower.serialization_owner(barrier),
            step,
            0,
          ) else {
          return Err(@connector.Execution(@execution.InputSet))
        }
        // Dispatch can impose a narrower input ceiling on this original
        // Reader. The row-preserving sort and Content share the prepared
        // Content ceiling once that Reader has been admitted.
        let received_rows = @execution.producer_read_row_count(read)
        if received_rows > max_rows ||
          (sort is Some(_) && received_rows > content_rows) {
          return Err(@connector.SerializationRowLimit)
        }
        let encoder = match
          @publication_host.start_client_serialization_encoder(
            barrier,
            max_rows=content_rows,
            max_bytes=workspace.generation_bytes,
            max_value_nodes=workspace.generation_nodes,
            max_value_depth=workspace.generation_depth,
            max_frames=workspace.generation_frames,
          ) {
          Ok(value) => value
          Err(_) => return Err(@connector.Execution(@execution.InputLimit))
        }
        let (child, borrowed) = match sort {
          Some((sequence, provider, _)) => {
            let sort_execution = {
              ..limits,
              rows: { ..limits.rows, max_rows: content_rows, },
            }
            match
              @local.start_managed_provider_with_inputs_and_execution(
                provider, sequence, inputs, content_rows, max_value_bytes, sort_execution,
              ) {
              Ok(value) => (Some(value), None)
              Err(issue) => return Err(issue)
            }
          }
          None => {
            guard @execution.borrow_serialization_input_read(
                barrier, read, sequence,
              )
              is Some(input) else {
              return Err(@connector.Execution(@execution.InputSet))
            }
            (None, Some(input))
          }
        }
        opened.val = true
        let active : ClientLocalContentStep = {
          barrier,
          sort: child,
          producer: Some(read),
          borrowed,
          encoder,
          workspace,
          startup_workspace: workspace_capacity,
          sequence,
          measurement: None,
          physical,
          max_work: limits.max_work,
          input: None,
          identity: None,
          receipt: None,
          row: 0,
          ready: false,
          piece: None,
          backing: if buffer_output {
            Some(@publication.start_generated_content_backing(encoder))
          } else {
            None
          },
          revision: 0,
          bytes: None,
          generation: None,
          output: None,
          phase: 0,
          cancelled: false,
          cleaned: false,
          physical_cleaned: false,
          sort_cleaned: false,
        }
        if !retain(active) {
          // No allocated child is discarded. The same returned execution retains
          // stop and cleanup responsibility even when Host handoff is refused.
          active.cancelled = true
          (physical.cancel)() |> ignore
          if child is Some(child) {
            @local.cancel_managed_provider(child) |> ignore
          }
        }
        Ok(
          @local.managed_provider_execution(
            quantum => advance_client_content_step(active, quantum),
            () => {
              active.cancelled = true
              @publication.cancel_content_byte_encoder(active.encoder)
              if active.sort is Some(child) {
                @local.cancel_managed_provider(child) |> ignore
              }
              (active.physical.cancel)()
            },
            () => {
              active.sort.map(@local.managed_provider_stopped).unwrap_or(true) &&
              (active.physical.stopped)() &&
              (active.cancelled || active.phase >= 4)
            },
            () => cleanup_client_content_step(active),
          ),
        )
      },
    ),
  )
}

///|
fn fail_client_content_step(
  active : ClientLocalContentStep,
  issue : @connector.FixedComputeIssue,
  work : Int64,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  active.phase = 9
  @publication.cancel_content_byte_encoder(active.encoder)
  Ok(@local.managed_provider_failed(issue, work, work))
}

///|
/// Only confirmed bounds have the existing output-quota classification.
fn client_content_input_failure(
  issue : @execution.ClientSerializationInputIssue,
) -> @connector.FixedComputeIssue {
  match issue {
    RowLimit | Encoding(ContentRowLimit) => @connector.SerializationRowLimit
    Encoding(ContentByteLimit) => @connector.SerializationByteLimit
    original => @connector.Execution(@execution.SerializationInput(original))
  }
}

///|
fn advance_client_content_measurement(
  active : ClientLocalContentStep,
  original : @execution.SerializationInputRead,
  measure : @execution.CompletedSerializationMeasure,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  let (result, units) = @execution.advance_completed_serialization_measure(
    measure, quantum,
  )
  let work = units.to_int64()
  let geometry = match result {
    Ok(None) => return Ok(@local.managed_provider_continue(work, work))
    Ok(Some(value)) => value
    Err(@execution.ClosedCapture) =>
      return fail_client_content_step(
        active,
        @connector.Execution(@execution.InputSet),
        work,
      )
    Err(_) =>
      return fail_client_content_step(
        active,
        @connector.Execution(@execution.InputLimit),
        work,
      )
  }
  guard original.geometry_usage(geometry) is Some((usage, wires)) &&
    original.row_count() is Some(rows) &&
    size_measured_serialization_workspace(
      active.barrier,
      rows,
      active.workspace,
      usage,
      wires,
    )
    is Some(limits) &&
    client_serialization_workspace_growth(limits, active.startup_workspace)
    is Some((workspace, additional)) &&
    @execution.fund_generated_serialization_workspace(
      active.sequence,
      additional,
      () => original.available(),
    ) else {
    return fail_client_content_step(active, @connector.InvalidLimits, work)
  }
  let input = match
    @publication_host.bind_client_serialization_input_read(
      active.barrier,
      original,
      active.encoder,
      active.producer,
    ) {
    Ok(value) => value
    Err(issue) =>
      return fail_client_content_step(
        active,
        client_content_input_failure(issue),
        work,
      )
  }
  let limits = workspace.export_limits
  let scan = match
    @publication_host.start_client_serialization_input_identity(
      input,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      active.max_work,
      workspace.identity_slots,
    ) {
    Ok(value) => value
    Err(_) =>
      return fail_client_content_step(
        active,
        @connector.Execution(@execution.InputLimit),
        work,
      )
  }
  active.workspace = workspace
  active.input = Some(input)
  active.measurement = None
  active.producer = None
  active.borrowed = None
  active.identity = Some(scan)
  active.phase = 1
  if work > 0L {
    Ok(@local.managed_provider_continue(work, work))
  } else {
    advance_client_content_step(active, quantum)
  }
}

///|
fn advance_client_content_step(
  active : ClientLocalContentStep,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  if quantum <= 0 || active.cleaned {
    return Err(@connector.InvalidLimits)
  }
  if active.cancelled {
    if active.sort is Some(child) && !@local.managed_provider_stopped(child) {
      @local.cancel_managed_provider(child) |> ignore
      let poll = match @local.advance_managed_provider(child, 1) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      return match poll {
        Complete(_, progress~, work~)
        | Failed(_, progress~, work~)
        | Stopped(progress~, work~) =>
          if (active.physical.stopped)() {
            Ok(@local.managed_provider_stopped_poll(progress, work))
          } else {
            Ok(@local.managed_provider_waiting(progress, work))
          }
        value => Ok(value)
      }
    }
    return if (active.physical.stopped)() {
      Ok(@local.managed_provider_stopped_poll(0L, 0L))
    } else {
      Ok(@local.managed_provider_waiting(0L, 0L))
    }
  }
  if active.phase >= 4 {
    return Err(@connector.InvalidLimits)
  }
  // Zero-work phase transitions never become an invented Continue(1).
  // The next actual bounded cursor runs in this same call instead.
  for _ in 0..<4 {
    match active.phase {
      0 => {
        if active.measurement is Some((output, measure)) {
          return advance_client_content_measurement(
            active, output, measure, quantum,
          )
        }
        let poll = match active.sort {
          Some(child) =>
            match @local.advance_managed_provider(child, quantum) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
          None => {
            guard active.borrowed is Some(original) else {
              return Err(@connector.Execution(@execution.InputSet))
            }
            @local.managed_provider_complete(original.output(), 0L, 0L)
          }
        }
        match poll {
          Complete(output, progress~, work~) => {
            let input = match active.borrowed {
              Some(original) => Some(original)
              None =>
                @execution.prepare_serialization_input_read(
                  active.barrier,
                  output,
                ).to_option()
            }
            guard input is Some(original) &&
              original.measure(active.workspace.export_limits.values)
              is Ok(measure) else {
              return fail_client_content_step(
                active,
                @connector.Execution(@execution.InputSet),
                work,
              )
            }
            active.measurement = Some((original, measure))
            if work > 0L {
              return Ok(@local.managed_provider_continue(progress, work))
            }
            return advance_client_content_measurement(
              active, original, measure, quantum,
            )
          }
          Failed(_, ..) | Stopped(..) => {
            active.phase = 9
            return Ok(poll)
          }
          value => return Ok(value)
        }
      }
      1 => {
        let scan = active.identity.unwrap()
        let before = @execution.completed_relation_identity_scan_work(scan)
        let (complete, work) = match
          @execution.advance_completed_relation_identity_scan(scan, quantum) {
          Ok(value) => value
          Err(_) =>
            return fail_client_content_step(
              active,
              @connector.Execution(@execution.InputSet),
              @execution.completed_relation_identity_scan_work(scan) - before,
            )
        }
        if complete {
          match
            @execution.finish_completed_relation_identity_scan(
              active.identity.unwrap(),
            ) {
            Ok(receipt) => active.receipt = Some(receipt)
            Err(_) =>
              return fail_client_content_step(
                active,
                @connector.Execution(@execution.InputSet),
                work.to_int64(),
              )
          }
          active.identity = None
          active.phase = 2
        }
        if work > 0 {
          return Ok(
            @local.managed_provider_continue(work.to_int64(), work.to_int64()),
          )
        }
      }
      2 => {
        if active.piece is Some(_) {
          return Ok(@local.managed_provider_settling(0, 0L, 0L))
        }
        if active.ready {
          let input = active.input.unwrap()
          if active.row ==
            @publication_host.client_serialization_input_rows(input) {
            match @publication.finish_content_bytes(active.encoder) {
              Ok(value) => active.bytes = Some(value)
              Err(issue) =>
                return fail_client_content_step(
                  active,
                  client_content_input_failure(Encoding(issue)),
                  0L,
                )
            }
            active.phase = 3
            return Ok(@local.managed_provider_settling(1, 0L, 0L))
          }
          if @publication_host.start_client_serialization_input_row(
              input,
              active.row,
            )
            is Err(issue) {
            return fail_client_content_step(
              active,
              client_content_input_failure(issue),
              0L,
            )
          }
          active.row += 1
          active.ready = false
        }
        let granted = Int32::min(quantum, 64)
        let (piece, work, ready) = match active.backing {
          Some(backing) =>
            match backing.advance(granted) {
              (Ok(ready), work) => ("", work, ready)
              (Err(issue), work) =>
                return fail_client_content_step(
                  active,
                  client_content_input_failure(Encoding(issue)),
                  work.to_int64(),
                )
            }
          None =>
            match @publication.advance_content_bytes(active.encoder, granted) {
              @publication.ContentBytesContinue(piece, work~) =>
                (piece, work, false)
              @publication.ContentBytesReady(piece, work~) =>
                (piece, work, true)
              @publication.ContentBytesFailed(issue, work~) =>
                return fail_client_content_step(
                  active,
                  client_content_input_failure(Encoding(issue)),
                  work.to_int64(),
                )
            }
        }
        active.ready = ready
        if !piece.is_empty() {
          if active.revision == 2147483647 {
            return fail_client_content_step(
              active,
              @connector.InvalidLimits,
              work.to_int64(),
            )
          }
          active.revision += 1
          active.piece = Some(piece)
          return Ok(
            @local.managed_provider_settling(
              0,
              work.to_int64(),
              work.to_int64(),
            ),
          )
        }
        if work > 0 {
          return Ok(
            @local.managed_provider_continue(work.to_int64(), work.to_int64()),
          )
        }
      }
      3 => {
        if active.output is Some(output) {
          active.phase = 4
          return Ok(@local.managed_provider_complete(output, 0L, 0L))
        }
        return Ok(@local.managed_provider_settling(1, 0L, 0L))
      }
      _ => return Err(@connector.InvalidLimits)
    }
  }
  Err(@connector.InvalidLimits)
}

///|
pub fn client_local_content_pending_piece(
  active : ClientLocalContentStep,
) -> (Int32, String)? {
  if active.cancelled || active.cleaned {
    None
  } else {
    active.piece.map(piece => (active.revision, piece))
  }
}

///|
/// The physical writer confirms this exact volatile piece only after append.
/// An unknown append must retain its original Store handle, not acknowledge it.
pub fn acknowledge_client_local_content_piece(
  active : ClientLocalContentStep,
  revision : Int32,
) -> Bool {
  if active.cancelled ||
    active.cleaned ||
    active.piece is None ||
    revision != active.revision {
    return false
  }
  active.piece = None
  true
}

///|
pub fn client_local_content_generation_input(
  active : ClientLocalContentStep,
) -> (
  @publication_host.ClientSerializationInput,
  @execution.CompletedRelationExportReceipt,
  @publication.ContentByteEncoder,
)? {
  if active.cancelled ||
    active.cleaned ||
    active.phase != 3 ||
    active.piece is Some(_) {
    return None
  }
  Some((active.input.unwrap(), active.receipt.unwrap(), active.encoder))
}

///|
pub fn client_local_content_byte_completion(
  active : ClientLocalContentStep,
) -> @publication.ContentByteCompletion? {
  if active.cancelled || active.cleaned || active.phase != 3 {
    None
  } else {
    active.bytes
  }
}

///|
/// The existing Store custody can borrow this extent during the generation
/// barrier. The Content step still waits for the verified generation receipt.
pub fn client_local_content_generated_backing(
  active : ClientLocalContentStep,
) -> @publication.GeneratedContentBacking? {
  if client_local_content_byte_completion(active) is None {
    None
  } else {
    active.backing
  }
}

///|
pub fn client_local_content_step_generation(
  active : ClientLocalContentStep,
) -> @publication_host.ClientSerializationGeneration? {
  if active.cancelled || active.cleaned {
    None
  } else {
    active.generation
  }
}

///|
pub fn complete_client_local_content_step(
  active : ClientLocalContentStep,
  run : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  evidence : @publication_host.ClientSerializationInputEvidence,
  candidate : @publication.GeneratedContentReference,
  content : @admitted.CheckedValue,
  available : () -> Bool,
  limits : @execution.ValueLimits,
  max_name_bytes : Int32,
) -> Result[
  @publication_host.ClientSerializationGeneration,
  @publication_host.ClientSerializationGenerationIssue,
] {
  guard client_local_content_generation_input(active) is Some((input, _, _)) else {
    return Err(ForeignInput)
  }
  let generation = match
    @publication_host.complete_client_serialization_generation(
      run, definition, input, evidence, candidate, content, available, limits, max_name_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication_host.client_serialization_generation_output_for(
      generation, run,
    )
    is Some(output) else {
    return Err(ForeignRun)
  }
  active.generation = Some(generation)
  active.output = Some(output)
  // A positive generation is observed by the existing chain on its next poll.
  // No completion is synthesized from byte counts or a physical digest.
  active.phase = 3
  Ok(generation)
}

///|
fn cleanup_client_content_step(
  active : ClientLocalContentStep,
) -> Result[Bool, @connector.FixedComputeIssue] {
  if active.cleaned {
    return Ok(true)
  }
  if !active.cancelled && active.phase < 4 {
    return Ok(false)
  }
  if !active.sort.map(@local.managed_provider_stopped).unwrap_or(true) ||
    !(active.physical.stopped)() {
    return Ok(false)
  }
  if !active.physical_cleaned {
    match (active.physical.cleanup)() {
      Ok(true) => active.physical_cleaned = true
      result => return result
    }
  }
  if !active.sort_cleaned {
    if active.sort is Some(child) {
      match @local.cleanup_managed_provider(child) {
        Ok(true) => active.sort_cleaned = true
        result => return result
      }
    } else {
      active.sort_cleaned = true
    }
  }
  @publication.cancel_content_byte_encoder(active.encoder)
  if active.identity is Some(identity) {
    @execution.cancel_completed_relation_identity_scan(identity) |> ignore
  }
  active.identity = None
  active.measurement = None
  active.input = None
  active.borrowed = None
  active.producer = None
  active.receipt = None
  active.piece = None
  active.backing = None
  // The family must not retain completed output/proof/byte roots after its
  // actual physical and sort cleanup. Independently escaped generation views
  // still borrow their separate live byte holding; do not revoke that custody.
  active.bytes = None
  active.generation = None
  active.output = None
  active.cleaned = true
  Ok(true)
}
