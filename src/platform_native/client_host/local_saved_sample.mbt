///|
fn sample_unavailable(reason : String) -> String {
  let value : Json = { "state": "unavailable", "reason": reason }
  value.stringify()
}

///|
fn NativeLocalPolicyAuthority::sample_read_allowed(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  let check = (memo : @authorization.AccountDecisionMemo) => {
    memo.evaluate({
      principal: self.principal,
      connection: self.connection,
      resource: "sample",
      operation: "read",
    })
    is Allow(_)
  }
  self.current_observation_allowed(capture, check)
}

///|
pub fn NativeLocalJournalCapture::saved_sample_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
  plan : NativeClientSavedRunPlan,
  selector : String,
  limits : (Int32, Int32, Int32),
  next_revision : Int32?,
  session : NativeLocalDebugSession?,
) -> Result[
  Result[String, @host.ClientCombinedDebugResumeIssue],
  NativeLocalAdoptionIssue,
] {
  let original = plan.original
  guard authority.belongs_to_original_run_read(self) &&
    authority.scope == original.scope else {
    return Err(CustodyLost)
  }
  let forbidden = "{\"state\":\"forbidden\"}"
  guard authority.sample_read_allowed(self) else { return Ok(Ok(forbidden)) }
  let selection = match
    @publication.select_client_run_sample_port(
      plan.view,
      selector,
      next_revision is Some(_),
    ) {
    Err("ForeignClientRunSampleOutput") => return Err(CustodyLost)
    Err(reason) => return Ok(Ok(sample_unavailable(reason)))
    Ok(value) => value
  }
  let result = self.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      let journal = host.journal
      guard journal.read_selected_saved_run_locked(host.epoch, original, reads)
        is Ok((submission, run)) else {
        return Err(CustodyLost)
      }
      let observed : @host.ClientJournalDebugObservation = {
        run: run.journal_encoding(None),
        revision: run.revision,
        intent: submission.intent,
        state: None,
      }
      let occurrence = match next_revision {
        None => None
        Some(revision) => {
          guard session is Some(live) &&
            host.epoch.debug_observed_at(reads) is Ok(at) else {
            return Ok(Err(@host.CombinedDebugResumeChanged))
          }
          match
            live.bind_sample_input(
              observed,
              selection,
              revision,
              at,
              limits.1,
              () => authority.current_in_original_run_read(self),
            ) {
            Err(NextInputWorkLimit | NextInputCapacity(_)) =>
              return Ok(Ok(sample_unavailable("capacity")))
            Err(NextInputStalePause) =>
              return Ok(Err(@host.CombinedDebugResumeChanged))
            Err(NextInputForeignOriginal) => return Err(CustodyLost)
            Ok(None) => return Ok(Ok(sample_unavailable("not_retained")))
            Ok(Some(pair)) => Some(pair)
          }
        }
      }
      guard selection.read_coordinates()
        is { "producer": { "outputPortId": String(port), .. }, .. } else {
        return Err(CustodyLost)
      }
      let key = @host.client_request_scope_cid(run.request)
      let keys = match journal.database.sample_port_keys(key, port) {
        Ok(found) => found
        Err(issue) => return Err(Journal(Physical(issue)))
      }
      guard keys is [point] else {
        return Ok(
          Ok(
            sample_unavailable(
              if keys.is_empty() {
                "not_retained"
              } else {
                "selection_required"
              },
            ),
          ),
        )
      }
      guard journal.sample_start(observed, original.reference.original, reads)
        is Ok(start) else {
        return Err(CustodyLost)
      }
      let row = match
        journal.read_bounded_journal_point(
          {
            key: {
              namespace_name: @host.CLIENT_RELATION_SAMPLE_ADOPTIONS,
              key: point,
            },
            max_body_bytes: @local.installed_sample_journal_read_bytes(
              start.original.namespace_id,
              limits.0,
            ),
          },
          Some(reads),
        ) {
        Ok(Some(row)) => row
        Err(Physical(BodyTooLarge)) =>
          return Ok(Ok(sample_unavailable("capacity")))
        _ => return Err(CustodyLost)
      }
      let bytes = row.body.length()
      guard @local.result_read_row_cost(bytes, limits.1) is Some(cost) &&
        queries.fund_read_metadata(cost, cost) is Ok(_) else {
        return Ok(Ok(sample_unavailable("capacity")))
      }
      guard row.key == point &&
        host.epoch.debug_observed_at(reads) is Ok(at) &&
        @values.timestamp_epoch_milliseconds(at) is Some(now) &&
        saved_sample_view(
          start, selection, key, row, now, limits, reads, occurrence,
        )
        is Some(reply) else {
        return Err(CustodyLost)
      }
      if next_revision is Some(_) {
        guard host.epoch.debug_observed_at(reads) is Ok(last) &&
          observed.read_park(last, () => {
            authority.current_in_original_run_read(self)
          })
          is Ok(Some(_)) else {
          return Ok(Err(@host.CombinedDebugResumeChanged))
        }
      }
      Ok(Ok(reply))
    })
  })
  if authority.sample_read_allowed(self) {
    result
  } else {
    Ok(Ok(forbidden))
  }
}

///|
fn saved_sample_view(
  start : @host.ClientRelationSampleStartFacts,
  selection : @publication.ClientRunSamplePortSelection,
  key : String,
  row : @host.ClientJournalPhysicalRow,
  now : Int64,
  limits : (Int32, Int32, Int32),
  reads : NativeClientJournalReadAccess,
  occurrence : (Int32, Int32)?,
) -> String? {
  let body = row.body
  let prefix = @host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES
  guard body.length() >= prefix &&
    @host.decode_client_relation_sample_adoption_header(
      body[:prefix],
      body.length().to_int64(),
    )
    is Some(header) else {
    return None
  }
  let item = header.adoption
  let claim = start.original
  let run : Json = {
    "namespaceId": claim.namespace_id,
    "authorityScopeCid": claim.authority_scope_cid,
    "runDefinitionCid": claim.run_definition_cid,
  }
  let mut offset = prefix
  let proof = (name : String, size : Int32) => {
    guard @local.installed_sample_proof_limits(
        name,
        start.original.namespace_id,
      )
      is Some((bound, nodes, depth)) &&
      size.to_int64() <= bound else {
      return None
    }
    let wire = @utf8.decode(body[offset:offset + size]) catch {
      _ => return None
    }
    offset += size
    guard fund_native_saved_model_leaf(reads, wire, size, nodes, depth) is Ok(_) &&
      @publication.admit_run_evidence_value(name, wire, size, nodes, depth)
      is Ok(_) else {
      return None
    }
    Some(@json.parse(wire) catch { _ => return None })
  }
  guard row.key == key + "/" + item.sample_ref_cid &&
    item.run_definition_cid == claim.run_definition_cid &&
    proof("sample_adoption_receipt", header.receipt_bytes)
    is Some(
      {
        "run_ref": receipt_run,
        "sample_ref_cid": String(ref_cid),
        "expires_at_epoch_ms": String(expiry),
        "self_cid": String(receipt),
        ..
      },
    ) &&
    receipt_run == run &&
    ref_cid == item.sample_ref_cid &&
    expiry == item.expires_at.to_string() &&
    start.lookup_expires_at is Some(deadline) &&
    @values.timestamp_epoch_milliseconds(deadline) is Some(lookup) &&
    @values.timestamp_epoch_milliseconds(start.valid_until) is Some(until) &&
    item.expires_at <= lookup &&
    item.expires_at <= until else {
    return None
  }
  if now >= item.expires_at {
    return Some("{\"state\":\"expired\"}")
  }
  let sizes = header.payload_bytes
  guard row.revision == 0L &&
    sizes[0] > 0 &&
    proof("sample_source_generation", sizes[0]) is Some(source) &&
    proof("sample_original_capture", sizes[1]) is Some(capture) &&
    proof("sample_emission_provenance", sizes[2]) is Some(emission) &&
    proof("sample_reference", sizes[3]) is Some(reference) else {
    return None
  }
  let field = (value : Json, name : String) => {
    guard value is Object(fields) else { return Json::null() }
    fields.get(name).unwrap_or(Json::null())
  }
  let generation = Json::string(item.source_generation_cid)
  let original = Json::string(item.original_capture_cid)
  let emitted = Json::string(item.emission_provenance_cid)
  let coordinates = selection.read_coordinates()
  let producer = field(coordinates, "producer")
  let port = Json::string(item.output_port_id)
  let plan = Json::string(start.compiled_plan_cid)
  guard field(source, "run_ref") == run &&
    field(reference, "run_ref") == run &&
    field(source, "compiled_plan_cid") == plan &&
    field(coordinates, "compiledPlanCid") == plan &&
    field(source, "logical_map_cid") == field(coordinates, "logicalMapCid") &&
    field(source, "step_id") == field(producer, "stepId") &&
    field(source, "carrier_contract_cid") ==
    field(producer, "carrierContractCid") &&
    field(source, "output_port_id") == port &&
    field(producer, "outputPortId") == port &&
    field(reference, "output_port_id") == port &&
    field(field(source, "producer_occurrence"), "start_revision") ==
    Json::string(claim.start_revision.to_string()) &&
    field(capture, "control_admission_cid") ==
    Json::string(claim.control_admission_cid) &&
    field(capture, "resolved_profile_cid") ==
    Json::string(claim.resolved_profile_cid) &&
    field(source, "self_cid") == generation &&
    field(capture, "source_generation_cid") == generation &&
    field(emission, "source_generation_cid") == generation &&
    field(capture, "self_cid") == original &&
    field(emission, "original_capture_cid") == original &&
    field(reference, "original_capture_cid") == original &&
    field(emission, "self_cid") == emitted &&
    field(reference, "emission_provenance_cid") == emitted &&
    field(reference, "self_cid") == Json::string(ref_cid) &&
    field(emission, "relation_prefix_cid") ==
    Json::string("sha256:" + @sha.hex(body[offset:].to_owned())) else {
    return None
  }
  if occurrence is Some((generation, attempt)) {
    guard field(source, "committed_generation") ==
      Json::string(generation.to_string()) &&
      field(field(source, "producer_occurrence"), "attempt_sequence") ==
      Json::string(attempt.to_string()) else {
      return Some(sample_unavailable("not_retained"))
    }
  }
  guard field(capture, "max_items") is Number(max_items, ..) &&
    field(capture, "max_bytes") is String(bytes) else {
    return None
  }
  let max_bytes = @string.parse_int64(bytes) catch { _ => return None }
  guard sizes[4].to_int64() <= max_bytes else { return None }
  let wire = @utf8.decode(body[offset:]) catch { _ => return None }
  let relation = @json.parse(wire) catch { _ => return None }
  guard relation is { "kind": "relation", "rows": Array(rows), .. } &&
    rows.length().to_double() <= max_items &&
    field(emission, "sampled_items") == Json::string(rows.length().to_string()) &&
    field(emission, "ordering_evidence_cid") ==
    field(relation, "ordering_evidence_cid") &&
    selection.view_metadata({
      "source": source,
      "capture": capture,
      "emission": emission,
      "reference": reference,
      "receipt": { "receiptCid": receipt },
    })
    is Some(Object(fields)) else {
    return None
  }
  fields["data"] = relation
  try {
    let writer = @encode.writer(limits.0, limits.1, limits.2)
    @encode.emit_json(Json::object(fields), writer)
    Some(@encode.document_text(@encode.finish_document(writer)))
  } catch {
    _ => Some(sample_unavailable("capacity"))
  }
}
