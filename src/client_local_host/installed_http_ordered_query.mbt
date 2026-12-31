///|
/// One terminal query owned by the same Whole Read and authorized Run.
pub struct InstalledHttpOrderedQuery {
  priv read : ClientInstalledSourceRead
  priv acquisition : @row_source_host.RowInputAcquisition
  priv original : @sourceviews.SourceAcquisition
  priv request : @publication_host.ClientRequestIdentity
  priv completion : @execution.CompletionPreparation
  priv decisions : ArrayView[@environment.SourcePushdownStepDecision]
  priv output_columns : Array[Int32]
  priv take : @planning.CheckedOrderedSourceTake
  sql : @planning.OrderedSourceSql
}

///|
/// An assessment of the same checked Source input before a warehouse request
/// is constructed. It carries neither a submitted request nor a receipt.
pub struct PreparedInstalledHttpOrder {
  priv decision : @graph.SourceDecision
  priv take : @planning.CheckedOrderedSourceTake
  priv read : ClientInstalledSourceRead
  priv original : @sourceviews.SourceAcquisition
  priv acquisition : @row_source_host.RowInputAcquisition
  priv request : @publication_host.ClientRequestIdentity
  priv limits : @planning.SourcePushdownLimits
  priv columns : Array[String]
}

///|
pub fn InstalledHttpSourceReadSelection::prepare_ordered_query(
  self : Self,
) -> Result[PreparedInstalledHttpOrder?, InstalledHttpSourceCodecIssue] {
  guard self.selected is OriginalWholeRead(read, original, acquisition, _) else {
    return Ok(None)
  }
  match check_installed_source_read_current(read) {
    Err(issue) => return Err(OrderReadRefused(issue))
    Ok(_) => ()
  }
  guard read.managed_run is Some((run, slot)) else {
    return Err(OrderReadRefused(Retired))
  }
  let graph = match run.preparation {
    Some(PlannedEffectManaged(_, plan)) => Some(plan.graph)
    _ => run.captured_preparation.map(plan => plan.graph)
  }
  guard graph is Some(graph) &&
    graph.direct_source_decision(slot) is Ok(decision) &&
    decision.matches_whole_read(original) else {
    return Err(OrderReadRefused(ForeignOriginal))
  }
  guard decision.delivery is @graph.OrderedCandidate(candidate) else {
    let reason = match decision.stopped_by {
      Residual(reason) => reason
      _ => ImplementationUnavailable
    }
    retain_installed_source_order_residual(
      read,
      decision.pushdown_steps(),
      ResidualReason(reason),
    )
    return Ok(None)
  }
  guard self.columns() is Some(columns) && !columns.is_empty() else {
    return Ok(None)
  }
  Ok(
    Some({
      decision,
      take: candidate.take,
      read,
      original,
      acquisition,
      request: run.request,
      limits: @row_source_host.row_input_pushdown_limits(acquisition),
      columns,
    }),
  )
}

///|
pub fn PreparedInstalledHttpOrder::render(
  self : Self,
  projection : String,
  dialect : @environment.OrderedSqlDialect,
  max_request_bytes : Int32,
) -> Result[InstalledHttpOrderedQuery?, InstalledHttpSourceCodecIssue] {
  let { decision, take, read, original, acquisition, request, limits, columns, } = self
  let owner = @row_source_host.row_input_bound_owner(acquisition)
  let acquire_limits = @row_source_host.row_input_acquisition_limits(
    acquisition,
  )
  let max_output_rows = Int32::min(
    acquire_limits.max_rows,
    Int32::min(
      acquire_limits.retention.max_nodes / columns.length(),
      acquire_limits.retention.max_work / columns.length(),
    ),
  )
  let decisions = decision.pushdown_steps()
  let sql = match
    @planning.render_checked_ordered_source_sql(
      take, owner, projection, columns, dialect, limits, max_output_rows, max_request_bytes,
    ) {
    Ok(sql) => sql
    Err(Ineligible(reason)) => {
      retain_installed_source_order_residual(
        read,
        decisions,
        ResidualReason(reason),
      )
      return Ok(None)
    }
    Err(OrderPlanning(issue)) => return Err(OrderPlanningRefused(issue))
  }
  // The binding may still be unable to build the query request. This reason
  // is consumed only when the original reader supplies a whole capture.
  retain_installed_source_order_residual(
    read,
    decisions,
    ResidualReason(ImplementationUnavailable),
  )
  guard @row_source_host.row_input_ordered_output_context(
      acquisition,
      take.output_step,
    )
    is Ok(completion) &&
    @planning.ordered_source_output_columns(owner, take.output_step, columns)
    is Some(output_columns) else {
    return Ok(None)
  }
  Ok(
    Some({
      read,
      acquisition,
      original,
      request,
      completion,
      decisions,
      output_columns,
      take,
      sql,
    }),
  )
}

///|
/// The installed reader can provide validation and a bounded slice. The
/// attempt still checks actual comparability, rows, allowance and SQL.
fn installed_validated_source_pushdown(
  source : @sourceviews.SourceAcquisition,
  acquisition : @row_source_host.RowInputAcquisition,
) -> @planning.SourcePushdownCapability {
  let input = @sourceviews.mode_input(
    @sourceviews.source_acquisition_mode(source),
  )
  {
    declaration: @context.program_identity_source_pushdown(
      @row_source_host.row_input_program(acquisition),
      @sourceviews.selected_contract(input),
    ),
    assess: requirement => {
      match requirement {
        OrderKeys(_) | LimitRows(..) => Exact
        _ => Residual(SemanticMismatch)
      }
    },
  }
}

///|
fn retain_installed_source_order_residual(
  read : ClientInstalledSourceRead,
  decisions : ArrayView[@environment.SourcePushdownStepDecision],
  stopped_by : InstalledSourceOrderStop,
) -> Unit {
  guard decisions.any(step => {
    step.operation is OrderBy || step.operation is Limit
  }) else {
    return
  }
  read.order_residual = Some({ steps: decisions, stopped_by, })
}

///|
/// Keep the optional companion's refusal on the actual Read. Public
/// residual steps use the existing implementation availability reason.
pub fn retain_installed_source_order_companion_refusal(
  read : ClientInstalledSourceRead,
  run : @row_source_host.RowRun,
  decisions : ArrayView[@environment.SourcePushdownStepDecision],
  issue : @row_source_host.RowHostIssue,
) -> Result[Unit, ClientInstalledSourceReadIssue] {
  require_installed_source_read_current(read).bind(_ => {
    guard read.run is Some(original) &&
      physical_equal(original, run) &&
      read.whole_input is Some(input) &&
      @row_source_host.check_native_row_input_original(run, input.acquisition)
      is Ok(_) &&
      read.order_residual is None else {
      return Err(ForeignOriginal)
    }
    retain_installed_source_order_residual(
      read,
      decisions,
      OrderedCompanionCapacity(issue),
    )
    Ok(())
  })
}

///|
pub fn installed_http_order_witness_columns(
  number~ : @contract.Contract = @contract.primitive(
    Signed64Type,
    nullable=false,
  ),
) -> Array[(String, @contract.Contract)] {
  [
    ("__actql_order_probe", @contract.primitive(BooleanType, nullable=false)),
    ("__actql_order_full", number),
    ("__actql_order_invalid", number),
    ("__actql_order_position", number),
  ]
}

///|
/// The sentinel may place NULL in a required output column. Only the wire
/// decoder accepts these NULLs; ordinary slice admission rechecks the exact
/// checked contract before the output can be sealed.
pub fn installed_http_ordered_column_contracts(
  columns : Array[@contract.Contract],
  witness~ : Array[(String, @contract.Contract)] = installed_http_order_witness_columns(),
) -> Array[@contract.Contract]? {
  let result = []
  for contract in columns {
    match contract.shape {
      @contract.Signed64 | @contract.Boolean | @contract.Decimal(..) =>
        result.push(@contract.with_nullability(contract, true))
      _ => return None
    }
  }
  result.append(witness.map(field => field.1))
  Some(result)
}

///|
priv struct InstalledHttpOrderedRows {
  plan : InstalledHttpOrderedQuery
  mut full : Int64?
  mut received : Int32
  mut output : (@execution.AdmittedOutput, @row_source_host.RowInputCompanion)?
}

///|
fn installed_http_ordered_output(
  plan : InstalledHttpOrderedQuery,
  run : @row_source_host.RowRun,
  expected : Int32,
) -> Result[
  (@execution.AdmittedOutput, @row_source_host.RowInputCompanion),
  @row_source_host.RowHostIssue,
] {
  let acquisition = plan.acquisition
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  let width = plan.output_columns.length()
  let cells = expected.to_int64() * width.to_int64()
  // Only Decimal cells carry retained spelling. Charge the declared bound
  // for those cells, including sign, scale separator, and a leading zero.
  let mut spelling = 0L
  for column in plan.output_columns {
    if @row_source_host.row_input_acquisition_column_contract(
        acquisition, column,
      )
      is Some({ shape: @contract.Decimal(precision~, ..), .. }) {
      spelling += precision.to_int64() + 3L
    }
  }
  guard @execution.execution_capacity_inventory(
      [
        { unit: ValueNodeSlots, count: cells, copies: 1, },
        {
          unit: CursorRootSlots,
          count: cells + expected.to_int64() + width.to_int64(),
          copies: 1,
        },
        {
          unit: CanonicalWireBytes,
          count: spelling * expected.to_int64(),
          copies: 1,
        },
      ],
      [{ unit: CursorRootSlots, count: width.to_int64() + 1L, copies: 1, }],
      RetainedAlongsideExecution,
    )
    is Some(quote) else {
    return Err(Physical(InvalidLimits))
  }
  let retained = Ref(None)
  @row_source_host.reserve_row_input_companion(run, acquisition, quote, () => {
    retained.val.map_or(true, output => {
      if !@execution.finish_admitted_output_reclamation(output) {
        return false
      }
      retained.val = None
      true
    })
  }).bind(companion => {
    @execution.prepare_bounded_admitted_output(
      @row_source_host.row_input_bound_owner(acquisition),
      @pipeline.Step(plan.take.output_step),
      expected,
      limits.retention,
    )
    .map_err(_ => @row_source_host.RowHostIssue::InvalidSpecification)
    .map(output => {
      retained.val = Some(output)
      (output, companion)
    })
  })
}

///|
fn ordered_http_witness_integer(value : @admitted.Value) -> Int64? {
  match value {
    @admitted.Signed64(number) => Some(number)
    @admitted.Decimal(decimal) if decimal.scale == 0 =>
      match @scalar.read_decimal_int64(decimal.coefficient) {
        Ok(number) => Some(number)
        Err(_) => None
      }
    _ => None
  }
}

///|
fn[CodecIssue, ExchangeIssue] InstalledHttpOrderedRows::accept(
  self : Self,
  run : @row_source_host.RowRun,
  page : InstalledHttpSourceTypedPage,
) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] {
  let names = @row_source_host.row_input_acquisition_columns(
    self.plan.acquisition,
  )
  let width = names.length()
  let witness = installed_http_order_witness_columns()
  guard page.columns.length() == width + witness.length() &&
    page.row_keys is None else {
    return Err(ForeignResponse)
  }
  for i, name in names {
    guard page.columns[i] == name else { return Err(ForeignResponse) }
  }
  for i, field in witness {
    guard page.columns[width + i] == field.0 else {
      return Err(ForeignResponse)
    }
  }
  for row in page.rows {
    guard row.length() == page.columns.length() &&
      row[width].value is @admitted.Boolean(probe) &&
      ordered_http_witness_integer(row[width + 1].value) is Some(full) &&
      ordered_http_witness_integer(row[width + 2].value) is Some(invalid) &&
      ordered_http_witness_integer(row[width + 3].value) is Some(position) &&
      full >= 0L &&
      invalid >= 0L &&
      invalid <= 3L else {
      return Err(ForeignResponse)
    }
    let count = self.plan.take.count
    let offset = self.plan.take.offset
    let expected = Int64::min(count, full - Int64::min(offset, full))
    let over_limit = expected > self.plan.sql.max_output_rows.to_int64()
    let report_only = over_limit || invalid != 0L || expected == 0L
    guard probe == report_only else { return Err(ForeignResponse) }
    if probe {
      guard self.full is None && position == 0L else {
        return Err(ForeignResponse)
      }
      for i in 0..<width {
        guard row[i].value is @admitted.Null else {
          return Err(ForeignResponse)
        }
      }
    } else {
      for i in 0..<width {
        if row[i].value is @admitted.Null {
          guard @row_source_host.row_input_acquisition_column_contract(
              self.plan.acquisition,
              i,
            )
            is Some(contract) &&
            @contract.contract_nullable(contract) else {
            return Err(ForeignResponse)
          }
        }
      }
    }
    if over_limit {
      return Err(RowLimit)
    }
    if invalid >= 2L {
      return Err(DuplicateKey)
    }
    if invalid != 0L {
      return Err(ForeignResponse)
    }
    if self.full is None {
      let output = match
        installed_http_ordered_output(self.plan, run, expected.to_int()) {
        Ok(output) => output
        Err(issue) => return Err(Row(issue))
      }
      self.full = Some(full)
      self.output = Some(output)
    }
    if !probe {
      guard self.full == Some(full) &&
        self.received.to_int64() < expected &&
        position > offset &&
        position - offset == self.received.to_int64() + 1L &&
        self.output is Some((output, _)) else {
        return Err(ForeignResponse)
      }
      let plan = self.plan
      match
        @execution.append_admitted_output_cells(
          output,
          plan.output_columns.length(),
          column => {
            let i = plan.output_columns[column]
            guard @row_source_host.row_input_acquisition_column_contract(
                plan.acquisition,
                i,
              )
              is Some(contract) else {
              return None
            }
            @admitted.recheck_runtime_value(row[i].value, contract, {
              max_nodes: 1,
              max_depth: 1,
              max_text_bytes: @row_source_host.row_input_acquisition_limits(
                plan.acquisition,
              ).retention.max_text_bytes,
            })
          },
        ) {
        Ok(_) => self.received += 1
        Err(issue) => return Err(Row(Source(Capture(issue))))
      }
    }
  }
  Ok(())
}

///|
fn[CodecIssue, ExchangeIssue] InstalledHttpOrderedRows::finish(
  self : Self,
  run : @row_source_host.RowRun,
  transferred : Int64,
) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] {
  let plan = self.plan
  guard plan.read.run is Some(original) &&
    physical_equal(original, run) &&
    check_installed_source_read_current(plan.read) is Ok(_) &&
    self.full is Some(full) &&
    self.received.to_int64() ==
    Int64::min(plan.take.count, full - Int64::min(plan.take.offset, full)) &&
    self.output is Some((output, companion)) &&
    @execution.finish_admitted_output(output) is Ok(slice) &&
    @publication_host.client_request_identity_record_wire(plan.request)
    is Ok(run_wire) &&
    @sha.text_hex(plan.sql.projection.original_statement) is Ok(projection) &&
    @sha.text_hex(plan.sql.validation_statement) is Ok(validation) &&
    @sha.text_hex(plan.sql.projection.statement) is Ok(statement) else {
    return Err(ForeignResponse)
  }
  let limits = @row_source_host.row_input_acquisition_limits(plan.acquisition)
  @row_source_host.finish_ordered_row_query(
    run,
    plan.acquisition,
    companion,
    {
      fields_cid: "sha256:" + projection,
      validation_cid: "sha256:" + validation,
      result_cid: "sha256:" + statement,
      count: plan.take.count,
      offset: plan.take.offset,
      validated_rows: full,
      transfer_bytes: transferred,
    },
    run_wire,
    @publication_host.client_request_authority_scope_cid(plan.request),
    live => {
      @query.capture_trusted_ordered_query(
        plan.original,
        @row_source_host.row_input_program(plan.acquisition),
        plan.completion,
        plan.take.take_step,
        limits.retention.max_work,
        slice,
        full,
        limits.wire,
        {
          registration: @row_source_host.row_input_acquisition_registration(
            plan.acquisition,
          ),
          steps: plan.decisions,
        },
        live,
      )
    },
  ).map_err(issue => Row(issue))
}
