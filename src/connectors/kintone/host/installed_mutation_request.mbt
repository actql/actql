///|
let kintone_mutation_recovery_bytes : Int32 = 1000000

///|
priv struct KintoneInstalledMutationLimits {
  request : @catalog.RecordMutationLimits
  response : @catalog.RecordMutationLimits
  write : @catalog.RecordWriteLimits
  lookup : @catalog.RecordLookupLimits
  pages : @catalog.RecordPageLimits
}

///|
fn KintoneInstalledMutationOriginal::limits(
  self : Self,
) -> KintoneInstalledMutationLimits {
  let profile = self.profile
  let request : @catalog.RecordMutationLimits = {
    max_records: 1,
    max_identity_bytes: profile.form.max_bytes,
    max_comparison_work: 20000,
    max_output_bytes: profile.max_request_bytes,
    max_output_nodes: profile.form.max_nodes,
    max_output_depth: profile.form.max_depth,
  }
  {
    request,
    response: { ..request, max_output_bytes: profile.form.max_bytes, },
    write: {
      max_fields: profile.form.max_fields,
      max_name_bytes: profile.values.max_name_bytes,
      max_nodes: profile.values.max_nodes,
      max_depth: profile.values.max_depth,
      max_text_bytes: profile.values.max_text_bytes,
      max_output_bytes: profile.max_request_bytes,
    },
    lookup: {
      max_key_bytes: profile.form.max_bytes,
      max_columns: Int32::min(998, profile.values.max_columns),
      max_comparison_work: request.max_comparison_work,
      max_request_bytes: profile.max_request_bytes,
      max_request_nodes: request.max_output_nodes,
      max_request_depth: request.max_output_depth,
    },
    pages: { ..profile.page, max_rows: 1, },
  }
}

///|
priv enum KintoneInstalledMutationProposal {
  Update(RecordUpdateProposal)
  Delete(RecordDeleteMapping, String)
  Upsert(RecordKeyUpsertProposal)
}

///|
priv enum KintoneInstalledMutationWrite {
  Update(@catalog.RecordUpdateRequest)
  Delete(@catalog.RecordDeleteRequest)
  Upsert(@catalog.RecordKeyUpsertRequest)
}

///|
priv struct KintoneInstalledMutationTarget {
  before_wire : String?
  version_cid : String?
  recovery_wire : String
}

///|
fn KintoneInstalledMutationOriginal::request(
  self : Self,
  route : KintoneHttpRoute,
  body : String,
) -> @io.Request {
  let target = kintone_http_target(route, self.guest_space)
  let headers = [("accept", "application/json")]
  if target.method_override is Some(value) {
    headers.push(("x-http-method-override", value))
  }
  {
    operation: target.operation,
    verb: target.verb,
    path: target.path,
    headers,
    response_headers: [],
    body: @utf8.encode(body),
    max_request_bytes: self.profile.max_request_bytes,
    max_response_bytes: self.profile.form.max_bytes,
  }
}

///|
fn KintoneInstalledMutationOriginal::form_request(self : Self) -> @io.Request? {
  record_form_body(self.profile.app_id, self.profile.max_request_bytes)
  .to_option()
  .map(body => self.request(FormRead, body))
}

///|
fn KintoneInstalledMutationOriginal::verify_form(
  self : Self,
  response : @io.Response,
) -> Bool {
  response.accepted &&
  response.status == 200 &&
  @catalog.recheck_original_record_form(
    self.original.catalog,
    response.body,
    self.profile.form,
  )
  is Ok(_)
}

///|
fn KintoneInstalledMutationOriginal::propose(
  self : Self,
  identity : String,
  value : String,
  limits : KintoneInstalledMutationLimits,
) -> (KintoneInstalledMutationProposal, @io.Request)? {
  let maximum = self.profile.max_request_bytes
  guard @scalar.admit_utf8_length(value, maximum) is Ok(_) else { return None }
  let (proposal, body) = match self.mapping {
    Delete(mapping) => {
      guard value == "" &&
        record_delete_target_read_body(
          mapping,
          identity,
          self.profile.form.max_fields,
          limits.request,
        )
        is Ok(body) else {
        return None
      }
      (KintoneInstalledMutationProposal::Delete(mapping, identity), body)
    }
    Update(mapping) => {
      guard prepare_record_update_proposal(
          mapping,
          identity,
          @utf8.encode(value),
          maximum,
          limits.write,
          limits.request,
        )
        is Ok(proposal) &&
        record_update_target_read_body(
          proposal,
          self.profile.form.max_fields,
          maximum,
          limits.request.max_output_nodes,
          limits.request.max_output_depth,
        )
        is Ok(body) else {
        return None
      }
      (Update(proposal), body)
    }
    Upsert(mapping) => {
      guard prepare_record_key_upsert_proposal(
          mapping,
          identity,
          @utf8.encode(value),
          maximum,
          limits.write,
          limits.lookup,
        )
        is Ok(proposal) else {
        return None
      }
      let lookup = record_key_upsert_proposal_lookup(proposal)
      (Upsert(proposal), @catalog.record_lookup_request_body(lookup))
    }
  }
  Some((proposal, self.request(TargetRead, body)))
}

///|
fn KintoneInstalledMutationOriginal::mutation_from_target(
  self : Self,
  proposal : KintoneInstalledMutationProposal,
  body : Bytes,
  limits : KintoneInstalledMutationLimits,
) -> (String?, String?, KintoneInstalledMutationWrite)? {
  match proposal {
    Delete(mapping, identity) => {
      guard prepare_record_delete_target_read(
          mapping,
          identity,
          body,
          limits.pages,
          self.profile.values,
          limits.response,
        )
        is Ok((before, write)) else {
        return None
      }
      Some(
        (
          Some(record_delete_preview_before_wire(before)),
          Some(record_delete_preview_version_cid(before)),
          Delete(write),
        ),
      )
    }
    Update(proposal) => {
      guard prepare_record_update_preview(
          proposal,
          body,
          limits.pages,
          self.profile.values,
          limits.response,
        )
        is Ok(before) &&
        finalize_record_update_request(proposal, before, limits.request)
        is Ok(write) else {
        return None
      }
      Some(
        (
          Some(record_update_preview_before_wire(before)),
          Some(record_update_preview_version_cid(before)),
          Update(write),
        ),
      )
    }
    Upsert(proposal) => {
      let lookup = record_key_upsert_proposal_lookup(proposal)
      guard @catalog.project_record_key_lookup(lookup, 200, body, limits.pages)
        is Ok(observed) &&
        prepare_record_key_upsert_proposal_before(
          proposal,
          observed,
          self.profile.values,
          limits.response,
        )
        is Ok(before) &&
        prepare_record_key_upsert_request_from_before(
          proposal,
          before,
          limits.write,
          limits.request,
        )
        is Ok(write) else {
        return None
      }
      Some(
        (
          record_key_upsert_before_wire(before),
          record_key_upsert_before_version_cid(before),
          Upsert(write),
        ),
      )
    }
  }
}

///|
fn KintoneInstalledMutationOriginal::observe_target(
  self : Self,
  proposal : KintoneInstalledMutationProposal,
  response : @io.Response,
  limits : KintoneInstalledMutationLimits,
) -> KintoneInstalledMutationTarget? {
  guard response.accepted &&
    response.status == 200 &&
    @admitted.canonical_base64_wire_length(response.body.length())
    is Some(encoded_bytes) &&
    encoded_bytes <= kintone_mutation_recovery_bytes.to_int64() &&
    self.mutation_from_target(proposal, response.body, limits)
    is Some((before_wire, version_cid, _)) else {
    return None
  }
  Some({
    before_wire,
    version_cid,
    recovery_wire: @base64.encode(response.body),
  })
}

///|
fn KintoneInstalledMutationOriginal::restore_target(
  self : Self,
  proposal : KintoneInstalledMutationProposal,
  recovery : String,
  limits : KintoneInstalledMutationLimits,
) -> KintoneInstalledMutationWrite? {
  guard recovery.length() <= kintone_mutation_recovery_bytes &&
    @admitted.canonical_base64_wire_length(limits.pages.max_bytes)
    is Some(body_limit) &&
    recovery.length().to_int64() <= body_limit else {
    return None
  }
  let body = @base64.decode(recovery[:]) catch { _ => return None }
  guard @base64.encode(body) == recovery else { return None }
  self.mutation_from_target(proposal, body, limits).map(target => target.2)
}

///|
fn KintoneInstalledMutationOriginal::write_request(
  self : Self,
  write : KintoneInstalledMutationWrite,
) -> @io.Request? {
  let (route, body) = match write {
    Delete(request) =>
      (DeleteRecord, @catalog.record_delete_request_body(request))
    Update(request) =>
      (UpdateRecord, @catalog.record_update_request_body(request))
    Upsert(request) =>
      match @catalog.record_key_upsert_request_operation(request) {
        Insert => {
          guard @catalog.record_key_upsert_create_request(request)
            is Some(create) else {
            return None
          }
          (CreateRecord, @catalog.record_create_request_body(create))
        }
        Update => {
          guard @catalog.record_key_upsert_update_request(request)
            is Some(update) else {
            return None
          }
          (UpdateRecord, @catalog.record_update_request_body(update))
        }
      }
  }
  guard @scalar.admit_utf8_length(body, self.profile.max_request_bytes) is Ok(_) else {
    return None
  }
  Some(self.request(route, body))
}

///|
fn KintoneInstalledMutationWrite::project(
  self : Self,
  response : @io.Response,
  limits : @catalog.RecordMutationLimits,
) -> Json? {
  guard response.accepted && response.status == 200 else { return None }
  let wire = match self {
    Delete(request) => {
      guard @catalog.project_record_delete_acknowledgement(
          request,
          response.status,
          response.body,
          limits.max_output_bytes,
          limits.max_output_nodes,
          limits.max_output_depth,
        )
        is Ok(_) else {
        return None
      }
      return Some({ "state": "applied", "result": {} })
    }
    Update(request) => {
      guard @catalog.project_record_update_acknowledgement(
          request,
          response.status,
          response.body,
          limits,
        )
        is Ok(reply) &&
        @catalog.project_record_update_effect_outcome(request, reply, limits)
        is Ok(outcome) else {
        return None
      }
      @catalog.record_update_effect_outcome_wire(outcome)
    }
    Upsert(request) => {
      guard @catalog.project_record_key_upsert_acknowledgement(
          request,
          response.status,
          response.body,
          limits,
        )
        is Ok(reply) &&
        @catalog.project_record_key_upsert_effect_outcome(
          request, reply, limits,
        )
        is Ok(outcome) else {
        return None
      }
      @catalog.record_key_upsert_effect_outcome_wire(outcome)
    }
  }
  Some(@json.parse(wire)) catch {
    _ => None
  }
}
