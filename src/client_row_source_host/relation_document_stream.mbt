///|
/// Admit the original declared document into this Query or Whole input. The preserving
/// parser supplies each selected item once; the enclosing grammar and declared
/// key must finish before this page can complete. No partial rows escape.
pub fn accept_charged_projected_relation_input(
  borrow : RowRunResponseBorrow,
  charge : RowPageCharge,
  max_work : Int32,
  prepared : RelationDocumentPreparedContract,
  bytes : Bytes,
  items_path : Array[String],
  key_path : Array[String]?,
  window : RowPageLimits,
  ordered_key~ : RelationDocumentPreparedKey? = None,
) -> Result[Int32, RowHostIssue] {
  if ordered_key is Some(key) && !physical_equal(key.original, prepared) {
    return Err(InvalidState)
  }
  let ordered = ordered_key.map(key => key.positions)
  let width = ordered.map(fields => fields.length().to_int64()).unwrap_or(0L)
  let (run, selection) = match row_run_response_original(borrow) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.physical is Some(physical) && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  let (source, expected, rows, budget, wire, nodes) = match
    (selection, run.attempt.preparation) {
    (InputResponse(input), InputPreparation(original)) if physical_equal(
        original,
        input.preparation,
      ) &&
      original.projected_document &&
      physical_equal(read.schema, original.schema) =>
      (
        original.facts.source_ref,
        original.view,
        original.limits.max_rows,
        original.limits.retention.max_work,
        Some(original.limits.wire),
        bytes.length(),
      )
    (QueryResponse(query), DirectPreparation(original)) if physical_equal(
        original,
        query.preparation,
      ) &&
      physical_equal(read.schema, original.schema) &&
      row_acquisition_file_page(query) == Some(window) &&
      read.page_limits == window =>
      (
        @planning.query_requirement_source(original.requirement).0,
        original.view,
        window.max_rows,
        max_work,
        None,
        Int32::min(bytes.length(), window.max_nodes),
      )
    _ => return Err(InvalidState)
  }
  guard row_declaration_view(prepared.declaration, source) is Some(view) &&
    physical_equal(view, expected) &&
    prepared.resource == view.resource &&
    run.input_progress is Some(progress) &&
    progress.materialized_rows is None &&
    read.pages == 0L &&
    read.listing is None &&
    read.keyed is None &&
    charge.received_bytes == bytes.length().to_int64() else {
    return Err(InvalidState)
  }
  match consume_row_page_charge(run, charge) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // Keep the original transport and receiver funded once. Each window
  // adds its current overlap to this base, never to a previous peak.
  let base = match
    @resources.reservation_capacity_amounts(
      physical.ledger,
      physical.reservation,
    ) {
    Ok(amounts) => amounts
    Err(issue) => return Err(Physical(issue))
  }
  let work = Ref(budget)
  let error : Ref[RowHostIssue?] = Ref(None)
  let syntax_workspace = Ref(0L)
  let syntax_nodes = Ref(0)
  let row_workspace = Ref(0L)
  let wire_current = Some(() => row_input_read_current(run, read))
  let result = try {
    let fund_window = fn(nodes, size) {
      guard nodes <= window.max_nodes && size <= window.max_bytes else {
        return false
      }
      guard relation_document_raw_construction_inventory({
          ..window,
          max_bytes: size,
          max_nodes: nodes,
          max_rows: 1,
        }).bind(@execution.preparation_representation_cost)
        is Some(needed) else {
        error.val = Some(Physical(InvalidLimits))
        return false
      }
      let prior = progress.materialized_rows.map(value => value.0).unwrap_or(0L)
      match
        fund_projected_relation_input_row(
          width,
          run,
          read,
          base,
          prior,
          0,
          read.rows,
          row_workspace.val,
          needed,
        ) {
        Ok(_) => {
          syntax_workspace.val = needed
          syntax_nodes.val = nodes
          true
        }
        Err(issue) => {
          error.val = Some(issue)
          false
        }
      }
    }
    if !fund_window(1, 1) {
      raise RelationDocumentStop(InvalidPage)
    }
    let columns = prepared.columns
    let collect_rows = columns.all(name => {
      @schema.lookup_reference(prepared.schema, name) is Some(field) &&
      @admitted.projected_source_scalar_contract(field.contract)
    })
    let parser = @source.start_json_array_projection(
      bytes,
      {
        max_input_bytes: read.page_limits.max_bytes,
        max_nodes: nodes,
        max_depth: window.max_depth,
      },
      items_path,
      1,
      1,
      fund_window=Some(fund_window),
      key_path~,
      collect_rows~,
    ).unwrap_or_else(() => raise RelationDocumentStop(InvalidPage))
    progress.parser = Some(parser)
    let identity = prepared.identity_index
    let mut contracts : Array[@contract.Contract] = []
    let mut field_order = None
    let field_slots : Map[String, Int32] = Map([])
    let positions : Array[Int32] = []
    let (indices, _) = relation_document_columns(
      read,
      columns,
      prepared.schema,
      work,
    )
    let identities : Map[RelationTargetIdentity, Int32] = Map([])
    let construction : RelationDocumentProjectionConstruction = {
      original: prepared.contract,
      items_path_depth: items_path.length(),
      key_path_depth: key_path.map(path => path.length()),
      writable_fields: 0,
    }
    let mut widest = 0
    let mut largest = 0
    let decode : @decode.Limits = {
      max_nodes: window.max_nodes,
      max_depth: window.max_depth,
      max_string_bytes: window.max_bytes,
      max_total_string_bytes: window.max_bytes,
    }
    let values : @admitted.Limits = {
      max_nodes: window.max_nodes,
      max_depth: window.max_depth,
      max_text_bytes: window.max_bytes,
    }
    let root = while true {
      let step = @source.advance_json_parse(parser, 1024).unwrap_or_else(() => {
        raise RelationDocumentStop(InvalidPage)
      })
      match step {
        JsonParseComplete(parsed, ..) => {
          progress.parser = None
          break parsed.node
        }
        JsonParseFailed(_, ..) => raise RelationDocumentStop(InvalidPage)
        // The parser consumes the charged source bytes with a bounded live
        // window. Charge the semantic nodes on delivery, not grammar turns.
        JsonParseContinue(..) => ()
      }
      let projected = @source.take_json_projected_row(parser)
      let item = @source.take_json_projected_array_item(parser)
      if projected is Some(_) || item is Some(_) {
        let span = match projected {
          Some(row) => @source.json_projected_row_span(row)
          None => item.unwrap().span
        }
        let row_bytes = span.end_byte - span.start_byte
        if !row_input_read_current(run, read) ||
          row_bytes > window.max_bytes ||
          read.rows >= rows.to_int64() {
          raise RelationDocumentStop(InvalidPage)
        }
        let cursor = item.map(value => {
          @execution.discard_admitted_input_wire_fold(read.input)
          @decode.admit(value, decode).unwrap_or_else(() => {
            raise RelationDocumentStop(InvalidPage)
          })
        })
        // A preserving grammar has already validated Unicode and duplicate
        // keys. Their decoded text cannot exceed the original row bytes.
        // The live parser bound and the actual syntax node count still apply.
        let nodes = match projected {
          Some(row) => {
            let nodes = @source.json_projected_row_nodes(row)
            if nodes > decode.max_nodes {
              raise RelationDocumentStop(InvalidPage)
            }
            nodes
          }
          None => @decode.admission_usage(cursor.unwrap()).nodes
        }
        relation_document_work(work, nodes)
        let new_rows = read.rows + 1L
        if row_bytes > widest || nodes > largest {
          widest = Int32::max(widest, row_bytes)
          largest = Int32::max(largest, nodes)
          guard relation_document_projection_construction_inventory(
              construction,
              {
                ..window,
                max_bytes: widest,
                max_nodes: Int32::max(largest, columns.length()),
                max_rows: 1,
              },
            ).bind(@execution.preparation_representation_cost)
            is Some(needed) else {
            raise RelationDocumentStop(InvalidPage)
          }
          row_workspace.val = needed
          let prior = progress.materialized_rows
            .map(value => value.0)
            .unwrap_or(0L)
          match
            fund_projected_relation_input_row(
              width,
              run,
              read,
              base,
              prior,
              largest,
              new_rows,
              row_workspace.val,
              syntax_workspace.val,
            ) {
            Ok(_) => ()
            Err(issue) => {
              error.val = Some(issue)
              raise RelationDocumentStop(InvalidPage)
            }
          }
        }
        if read.rows == 0L {
          // The first row's workspace was funded above. The layout and
          // contracts stay live only for this charged document.
          contracts = columns.map(name => {
            match @schema.lookup_reference(read.schema, name) {
              Some(field) => field.contract
              None =>
                @schema.lookup_reference(prepared.schema, name).unwrap().contract
            }
          })
          if cursor is Some(value) {
            field_order = relation_document_field_order(value, columns)
          } else {
            // A projected scalar row does not build the cursor index. The
            // canonical writer must fit in that exact prepaid inventory.
            if wire is Some(limits) &&
              relation_document_raw_index_inventory(
                syntax_nodes.val,
                window.max_depth,
              ).bind(@execution.preparation_representation_cost)
              is Some(unused_index) &&
              @execution.captured_input_wire_fold_workspace(
                @schema.field_count(read.schema),
              )
              is Some(fold_workspace) &&
              fold_workspace <= unused_index {
              @execution.start_admitted_input_wire_fold(
                read.input,
                limits,
                key_workspace=unused_index - fold_workspace,
              )
            }
            for index, name in columns {
              field_slots[name] = index
              positions.push(-1)
            }
          }
        }
        let row = match projected {
          Some(row) =>
            relation_document_projected_scalars(
              row, field_slots, positions, columns, contracts, bytes, values, work,
            )
          None =>
            relation_document_row(
              cursor.unwrap(),
              columns,
              contracts,
              field_order,
              bytes,
              values,
              work,
            )
        }
        let key = relation_document_checked_identity(
          row, identity, ordered, work,
        )
        if identities.contains(key) {
          raise RelationDocumentStop(InvalidPage)
        }
        // The original descriptor equality was established once, above.
        // Decode against the exact destination contracts and keep their proof.
        let selected = indices.map(index => row[index])
        let appended = @execution.append_admitted_input(
          read.input,
          selected,
          wire_current~,
          fund=Some(bytes => {
            match
              fund_projected_relation_input_row(
                width,
                run,
                read,
                base,
                bytes,
                nodes,
                new_rows,
                row_workspace.val,
                syntax_workspace.val,
              ) {
              Ok(_) => true
              Err(issue) => {
                error.val = Some(issue)
                false
              }
            }
          }),
        )
        match appended {
          Err(issue) => raise RelationDocumentStop(Capture(issue))
          Ok(_) => ()
        }
        identities.set(key, read.rows.to_int())
        read.rows = new_rows
      }
    } nobreak {
      raise RelationDocumentStop(InvalidPage)
    }
    @execution.seal_admitted_input_wire_fold(read.input)
    guard @source.json_projected_discarded_envelope(parser)
      is Some((discarded_nodes, discarded_text)) &&
      discarded_nodes <= decode.max_nodes &&
      discarded_text <= decode.max_total_string_bytes else {
      raise RelationDocumentStop(InvalidPage)
    }
    let envelope = @decode.admit(root, {
      ..decode,
      max_nodes: decode.max_nodes - discarded_nodes,
      max_total_string_bytes: decode.max_total_string_bytes - discarded_text,
    }).unwrap_or_else(() => raise RelationDocumentStop(InvalidPage))
    guard @decode.array_length(relation_document_path(envelope, items_path)) ==
      Some(0) else {
      raise RelationDocumentStop(InvalidPage)
    }
    if key_path is Some(path) {
      let keys = @decode.elements(relation_document_path(envelope, path)).unwrap_or_else(() => {
          raise RelationDocumentStop(InvalidPage)
        },
      )
      if !relation_target_identity_matches_path(
          identity, ordered, columns, keys, work,
        ) {
        raise RelationDocumentStop(InvalidInputSchema)
      }
    }
    if progress.materialized_rows is None {
      progress.materialized_rows = Some((0L, 0))
    }
    // A decoded field can borrow an original UTF-16 slice. Keep the backing
    // charged after the parser and physical Bytes leave the reader.
    progress.projected_backing_bytes = if read.rows > 0L {
      bytes.length().to_int64() * 2L +
      @execution.admitted_input_wire_facts_retained_bytes(read.input)
    } else {
      0L
    }
    read.pages += 1L
    Ok(read.rows.to_int())
  } catch {
    RelationDocumentStop(issue) => {
      cancel_row_input_progress(run)
      abort_row_run(run)
      Err(error.val.unwrap_or(Source(issue)))
    }
  }
  result
}

///|
fn fund_projected_relation_input_row(
  width : Int64,
  run : RowRun,
  read : RowSourceRead,
  base : (Int64, Int64),
  retained : Int64,
  nodes : Int32,
  count : Int64,
  workspace : Int64,
  syntax_workspace : Int64,
) -> Result[Unit, RowHostIssue] {
  guard run.input_progress is Some(progress) &&
    row_input_read_current(run, read) &&
    @shape.collection_construction_extent({
      // Each ordered key also owns an array of identity parts.
      records: count + count * width,
      record_references: count + count * width,
      record_words: count + count * width,
      reference_arrays: if width == 0L {
        0L
      } else {
        count
      },
      reference_items: count * width,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 1L,
      map_entries: count,
    })
    is Some(keys) &&
    @execution.preparation_representation_cost({
      record_headers: keys.record_headers,
      reference_slots: keys.reference_slots,
      scalar_words: keys.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(index_bytes) &&
    @execution.checked_preparation_add_product(retained, index_bytes, 1L)
    is Some(overlap) &&
    @execution.checked_preparation_add_product(overlap, workspace, 1L)
    is Some(overlap) &&
    @execution.checked_preparation_add_product(overlap, syntax_workspace, 1L)
    is Some(overlap) &&
    run.physical is Some(physical) &&
    @execution.checked_preparation_add_product(base.0, overlap, 1L)
    is Some(required_r) &&
    @execution.checked_preparation_add_product(base.1, overlap, 1L)
    is Some(required_e) else {
    return Err(Physical(InvalidLimits))
  }
  match grow_row_reservation_peak(physical, required_r, required_e) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !row_input_read_current(run, read) {
    return Err(InvalidState)
  }
  // Both axes grew by this overlap above the same pre-parser reservation.
  progress.projected_peak = Int64::max(progress.projected_peak, overlap)
  let largest = progress.materialized_rows.map(prior => prior.1).unwrap_or(0)
  progress.materialized_rows = Some((retained, Int32::max(largest, nodes)))
  Ok(())
}
