///|
fn model_journal_array(
  value : Json,
  key : String,
) -> Array[Json] raise @checkpoint.ModelOriginalFailure {
  guard @checkpoint.model_original_field(value, key) is Array(items) else {
    raise @checkpoint.ModelOriginalFailed("InvalidModelJournalArray:" + key)
  }
  items
}

///|
/// Project the registered six-field cut data from actual journal originals.
/// Nominal Resource park/Store custody and journal COMMIT are separate issuers.
/// This pure codec never freezes a Ledger or grants restoration/send.
#export_name("modelOriginalJournalCutData")
pub fn model_original_journal_cut_data(facts_wire : String) -> String {
  try {
    let facts = @checkpoint.parse_model_original(facts_wire)
    let identity = @checkpoint.model_original_field(facts, "identity")
    let scope_cid = @checkpoint.model_original_text(identity, "scopeCid")
    let scopes = model_journal_array(facts, "scopes")
    let mut selected : Json? = None
    for row in scopes {
      if @checkpoint.model_original_text(row, "scope_cid") == scope_cid {
        if selected is Some(_) {
          raise @checkpoint.ModelOriginalFailed("DuplicateModelJournalScope")
        }
        selected = Some(row)
      }
    }
    guard selected is Some(scope_row) else {
      raise @checkpoint.ModelOriginalFailed("MissingModelJournalScope")
    }
    let request_wire = @checkpoint.model_original_text(
      scope_row, "originals_json",
    )
    let request = @checkpoint.parse_model_original(request_wire)
    let scope = @checkpoint.read_model_scope_originals(request)
    let original = @checkpoint.model_scope_fields(scope)
    for
      key in [
        "runId", "runDefinitionCid", "preparedInvocationCid", "scopeCid", "inputArtifactCid",
        "providerBindingCid", "taskIndex", "strategyRevision",
      ] {
      model_journal_match(identity, key, original[key])
    }
    let fixed = @checkpoint.parse_model_original(
      @checkpoint.model_original_text(request, "fixedInputReceiptWire"),
    )
    let run = @checkpoint.model_original_field(facts, "run")
    model_journal_match(
      run,
      "run_id",
      @checkpoint.model_original_field(identity, "runId"),
    )
    let version = @checkpoint.model_original_integer(run, "version")
    if version < 1L {
      raise @checkpoint.ModelOriginalFailed("InvalidModelJournalRunVersion")
    }
    let all_slots = model_journal_array(facts, "slots")
    let all_attempts = model_journal_array(facts, "attempts")
    let slots : Array[@publication.ModelJournalCutSlot] = []
    for row in all_slots {
      if @checkpoint.model_original_text(row, "scope_cid") != scope_cid {
        continue
      }
      let ordinal = slots.length()
      model_journal_match(row, "ordinal", Json::number(ordinal.to_double()))
      guard @publication.model_invocation_scope_slot(scope, ordinal)
        is Some((slot_cid, _, _)) else {
        raise @checkpoint.ModelOriginalFailed("ExtraModelJournalSlot")
      }
      model_journal_match(row, "slot_cid", Json::string(slot_cid))
      let index = @checkpoint.model_original_integer(row, "attempt_index")
      let state = @checkpoint.model_original_text(row, "state")
      let mut last : Json? = None
      let mut count = 0L
      for attempt in all_attempts {
        if @checkpoint.model_original_text(attempt, "scope_cid") != scope_cid ||
          @checkpoint.model_original_integer(attempt, "ordinal") !=
          ordinal.to_int64() {
          continue
        }
        count += 1L
        model_journal_match(
          attempt,
          "attempt_index",
          Json::number(count.to_double()),
        )
        if count == index {
          last = Some(attempt)
        }
      }
      if count != index || index < 0L {
        raise @checkpoint.ModelOriginalFailed(
          "InvalidModelJournalAttemptHistory",
        )
      }
      let cut_slot : @publication.ModelJournalCutSlot = if index == 0L {
        if state != "Unsent" || last is Some(_) {
          raise @checkpoint.ModelOriginalFailed("InvalidModelJournalUnsentSlot")
        }
        CutUnsent
      } else {
        guard last is Some(attempt) else {
          raise @checkpoint.ModelOriginalFailed("MissingModelJournalAttempt")
        }
        model_journal_match(attempt, "state", Json::string(state))
        let entry = @checkpoint.parse_model_original(
          @checkpoint.model_original_text(attempt, "entry_json"),
        )
        let originals = if @checkpoint.model_original_text(entry, "provenance") ==
          "deferred" &&
          @checkpoint.model_original_text(scope_row, "registration_kind") ==
          "immediate" {
          @checkpoint.model_original_text(
            scope_row, "checkpoint_originals_json",
          )
        } else {
          request_wire
        }
        let projected = @checkpoint.parse_model_original(
          model_original_journal_identity(originals, attempt.stringify()),
        )
        model_journal_match(projected, "ok", Json::boolean(true))
        let entry_cid = @checkpoint.model_original_text(projected, "entryCid")
        if state == "EnteredUnknown" {
          model_journal_match(projected, "settlementCid", Json::null())
          CutEntered(index, entry_cid)
        } else {
          let settlement_state : @publication.ModelJournalSettlementState = match
            state {
            "SavedSuccess" => SavedSuccess
            "SavedFailure" => SavedFailure
            _ =>
              raise @checkpoint.ModelOriginalFailed(
                "InvalidModelJournalSettlement",
              )
          }
          CutSettled(
            index,
            entry_cid,
            settlement_state,
            @checkpoint.model_original_text(projected, "settlementCid"),
          )
        }
      }
      slots.push(cut_slot)
    }
    if slots.length() !=
      @publication.model_invocation_scope_slots(scope).length() {
      raise @checkpoint.ModelOriginalFailed("MissingModelJournalSlot")
    }
    let mut continuation : @publication.ModelJournalCutContinuation? = None
    let intent = @checkpoint.model_original_field(facts, "currentIntent")
    if @checkpoint.model_original_text(run, "status") == "resuming" {
      model_journal_match(
        intent,
        "run_id",
        @checkpoint.model_original_field(identity, "runId"),
      )
      model_journal_match(intent, "state", Json::string("claimed"))
      let generation = @checkpoint.model_original_integer(intent, "generation")
      if generation < 1L {
        raise @checkpoint.ModelOriginalFailed("InvalidModelJournalGeneration")
      }
      continuation = Some({
        checkpoint_cid: @checkpoint.model_original_text(
          intent, "checkpoint_cid",
        ),
        intent_id: @checkpoint.model_original_text(intent, "intent_id"),
        claimant: @checkpoint.model_original_text(intent, "claimant"),
        generation,
        resolution_cid: @checkpoint.model_original_text(
          intent, "resolution_cid",
        ),
      })
    }
    // Use the original held fixed-input identity from the selected receipt.
    guard @publication.model_journal_cut_json(
        scope,
        @checkpoint.model_original_text(fixed, "cid"),
        version,
        continuation,
        FixedArray::from_array(slots),
      )
      is Some(cut) else {
      raise @checkpoint.ModelOriginalFailed("InvalidModelJournalCutProjection")
    }
    ok({ "cut": cut })
  } catch {
    @checkpoint.ModelOriginalFailed(issue) =>
      fail_detail("InvalidModelJournalCut", issue)
  }
}
