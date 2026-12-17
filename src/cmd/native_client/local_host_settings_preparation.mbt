///|
// Selected Host configuration only. These constructors use the existing
// initial Read; a parsed Cursor is DATA, never another Host or permission.
fn LocalCommandPreparationOriginal::prepare_host_metadata(
  self : Self,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.host is Some(host) &&
    self.read is Some(read) &&
    (self.phase_open || self.journal_read_open) &&
    !self.closing &&
    !self.closed &&
    self.primary is None &&
    self.read_failure is None else {
    return Err(CommandUnavailable)
  }
  // Reuse the existing Journal constructor pattern: each new retained frame
  // stays beside the next constructor; completed scratch contributes only a
  // maximum. Neither a later phase nor a failed constructor refunds a Read.
  guard retained >= 0L &&
    execution >= 0L &&
    @execution.checked_preparation_add_product(
      self.metadata_retained,
      retained,
      1L,
    )
    is Some(total_retained) &&
    @execution.checked_preparation_add_product(
      self.metadata_retained,
      execution,
      1L,
    )
    is Some(total_execution) else {
    return Err(CommandUnavailable)
  }
  let result = host
    .prepare_domain_original_read_construction(
      read,
      total_retained,
      total_execution,
      Int64::max(retained, execution),
    )
    .map_err(issue => CommandRead(issue))
  if result is Ok(_) {
    self.metadata_retained = total_retained
  }
  result
}

///|
fn local_host_metadata_prepare(
  retained : Int64,
  execution : Int64,
) -> Unit raise ClientStop {
  if command_preparation_invocation.val is Some(original) {
    let result = original.prepare_host_metadata(retained, execution)
    if result is Err(issue) {
      original.retain_primary(issue)
    }
    command_preparation_result(result, stage=Some("configuration-metadata"))
  }
}

///|
fn local_host_metadata_units(
  headers : Int64,
  references : Int64,
  words : Int64,
  text : Int64,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: headers,
    reference_slots: references,
    scalar_words: words,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  }
}

///|
fn local_host_metadata_price(
  units : @execution.PreparationRepresentationUnits,
) -> Int64 raise ClientStop {
  @execution.preparation_representation_cost(units).unwrap_or_else(() => {
    stop("LocalCommandPreparationLayoutUnavailable")
  })
}

///|
let local_host_metadata_entry_bytes : Int64 = @local_host.native_local_operator_settings_entry_bytes

///|
fn local_operator_settings_funding(
  failure : Ref[LocalCommandPreparationIssue?],
) -> ((Int64, Int64) -> Bool)? {
  command_preparation_invocation.val.map(original => {
    (retained, execution) => {
      match original.prepare_host_metadata(retained, execution) {
        Ok(_) => true
        Err(issue) => {
          original.retain_primary(issue)
          failure.val = Some(issue)
          false
        }
      }
    }
  })
}

///|
fn[T] local_operator_settings_failure(
  failure : Ref[LocalCommandPreparationIssue?],
  issue : String,
) -> T raise ClientStop {
  if failure.val is Some(original) {
    let refused : Result[Unit, LocalCommandPreparationIssue] = Err(original)
    command_preparation_result(refused, stage=Some("configuration-metadata"))
  }
  stop(issue)
}

///|
fn local_host_settings_cursor(
  text : String,
  max_input_bytes~ : Int32 = 2147483646,
  max_nodes~ : Int32 = 2147483646,
) -> @decode.Cursor raise ClientStop {
  let failure = Ref(None)
  let funding = local_operator_settings_funding(failure)
  guard funding is Some(_) else { return local_input_cursor(text) }
  @local_host.native_local_operator_settings_cursor(
    funding,
    text,
    max_input_bytes~,
    max_nodes~,
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
  }
}

///|
fn local_host_settings_object(
  cursor : @decode.Cursor,
  keys : Array[String],
  path_depth : Int32,
  invalid : String,
) -> @decode.ObjectView raise ClientStop {
  let failure = Ref(None)
  @local_host.native_local_operator_settings_object(
    local_operator_settings_funding(failure),
    cursor,
    keys,
    path_depth,
    invalid,
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
  }
}

///|
// Only the selected Host configuration uses observed-size intake. Other
// runtime/Store/Journal readers retain their independently selected contracts.
fn local_host_configuration_text_file(
  root : String,
  name : String,
) -> String raise ClientStop {
  guard command_preparation_invocation.val is Some(original) else {
    return text_file(root, name, 65536L)
  }
  match command_project_original_text(root, name) {
    Ok(text) => text
    Err(failure) => {
      // A before-Reader resource refusal has already retained its original
      // issue. Do not replace it with the Reader's consequent refusal.
      let issue = original.primary.unwrap_or_else(() => {
        CommandFilesystem(failure.issue())
      })
      original.retain_primary(issue)
      command_preparation_result(Err(issue), stage=Some("configuration-read"))
    }
  }
}
