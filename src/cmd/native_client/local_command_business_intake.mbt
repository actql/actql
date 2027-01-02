///|
// Observed producer storage in the SAME existing Request. Whole-file and
// escaped-wire bounds are checked before constructors; no policy is raised.
fn LocalCommandPreparationOriginal::reserve_business_intake(
  self : LocalCommandPreparationOriginal,
  units : Int64,
) -> Unit raise ClientStop {
  guard self.business is Some(business) &&
    business.request_input is Some(input) &&
    business.request_parent is Some(parent) &&
    business.active &&
    units >= 0L &&
    units <= (2147483518L - 1024L) / 6L - business.request_intake_units else {
    stop("LocalInputExtentUnavailable")
  }
  // Keep this original observation before a grow/current callback can fail.
  business.request_intake_units += units
  let maximum = business.request_intake_units * 6L + 1024L
  match
    @local_values.reserve_request_native_intake_wire(
      parent,
      input,
      maximum.to_int(),
    ) {
    Err(issue) => {
      self.retain_primary(CommandRequestPreparation(issue))
      stop("LocalInputCapacityUnavailable")
    }
    Ok(_) => ()
  }
}

///|
fn LocalCommandPreparationOriginal::business_input_text(
  self : LocalCommandPreparationOriginal,
  input : LocalCommandBusinessInput,
  selected : String,
  json : Bool,
) -> String raise ClientStop {
  self.business_input_text_with_limit(
    input, selected, json, native_owned_program_maximum,
  )
}

///|
fn LocalCommandPreparationOriginal::business_input_text_with_limit(
  self : LocalCommandPreparationOriginal,
  input : LocalCommandBusinessInput,
  selected : String,
  json : Bool,
  maximum : Int64,
) -> String raise ClientStop {
  guard self.business is Some(business) &&
    business.request_input is Some(original) &&
    physical_equal(original, input) &&
    business.request_read_failure is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  read_local_business_input(
    input.root,
    selected,
    json,
    self.profile.diagnostic_ceiling,
    maximum,
    units => self.reserve_business_intake(units),
    failure => business.request_read_failure = Some(failure),
  )
}

///|
fn read_local_business_input(
  root : String,
  selected : String,
  json : Bool,
  diagnostics : Int32,
  maximum : Int64,
  reserve : (Int64) -> Unit raise ClientStop,
  retain : (@files.NativeBoundedTextFailure) -> Unit,
) -> String raise ClientStop {
  // Paths are original argument DATA. The Request's fixed entry is already
  // backed; reserve their actual variable storage before path resolution.
  reserve(root.length().to_int64() + selected.length().to_int64())
  let location = local_input_file_location(root, selected)
  let text = match
    @files.read_observed_ordinary_text_file_in_current_read_context_with_custody(
      location.root,
      location.name,
      diagnostics,
      bytes => {
        if bytes > maximum {
          return false
        }
        try {
          reserve(bytes)
          true
        } catch {
          ClientStop(_) => false
        }
      },
    ) {
    Err(failure) => {
      retain(failure)
      stop("LocalInputReadUnavailable")
    }
    Ok(text) => text
  }
  if json {
    let bytes = @utf8.encode(text)
    match
      @source.parse_json_bytes_preserving(bytes, {
        max_input_bytes: bytes.length(),
        max_nodes: 8192,
        max_depth: 32,
      }) {
      Err(_) => stop("InvalidLocalInputJson")
      Ok(_) => ()
    }
  }
  text
}

///|
// One original String serialization. Unlike the old whole Map/Json capture,
// raw JSON files need no second detached native tree before intent admission.
fn local_business_quote_input(text : String) -> String raise ClientStop {
  let bound = text.length().to_int64() * 6L + 2L
  if bound >= 2147483519L {
    stop("LocalInputExtentUnavailable")
  }
  let writer = @encode.writer(bound.to_int(), 8192, 32) catch {
    _ => stop("LocalInputEncodingUnavailable")
  }
  try {
    @encode.emit_json(Json::string(text), writer)
    @encode.finish(writer)
  } catch {
    _ => stop("LocalInputEncodingUnavailable")
  }
}

///|
fn LocalCommandPreparationOriginal::construct_business_intent(
  self : LocalCommandPreparationOriginal,
) -> @run_host.ClientSubmittedIntent raise ClientStop {
  guard self.business is Some(business) &&
    business.request_input is Some(input) &&
    business.active &&
    business.request_parent is Some(_) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  match input.computation {
    PreparedRequest(intent) | SavedComputation(intent) => intent
    UnpreparedRequest =>
      construct_local_business_intent(
        input.operation,
        input.arguments,
        native_owned_program_maximum,
        (file, json) => self.business_input_text(input, file, json),
        units => self.reserve_business_intake(units),
      )
  }
}

///|
fn LocalCommandPreparationOriginal::construct_replayed_business_intent(
  self : Self,
  root : String,
  operation : String,
  child : @argparse.Matches,
) -> @run_host.ClientSubmittedIntent raise ClientStop {
  let reserve = fn(units : Int64) raise ClientStop {
    guard @execution.checked_preparation_add_product(0L, units, 6L)
      is Some(quoted_units) else {
      stop("LocalInputExtentUnavailable")
    }
    command_preparation_result(
      self.prepare_project_text_payload(quoted_units),
      stage=Some("replayed-submission-intake"),
    )
  }
  construct_local_business_intent(
    operation,
    child,
    native_owned_program_maximum,
    (file, json) => {
      read_local_business_input(
        root,
        file,
        json,
        self.profile.diagnostic_ceiling,
        native_owned_program_maximum,
        reserve,
        failure => self.read_failure = Some(failure),
      )
    },
    reserve,
  )
}

///|
fn construct_local_business_intent(
  operation : String,
  child : @argparse.Matches,
  maximum : Int64,
  read : (String, Bool) -> String raise ClientStop,
  reserve_inline : (Int64) -> Unit raise ClientStop,
) -> @run_host.ClientSubmittedIntent raise ClientStop {
  let requested_stop = native_requested_stop_before(child)
  let source = native_program_source(operation, child)
  guard @frontend.select_format(source.format) is Ok(format) else {
    stop("UnsupportedLocalSourceFormat")
  }
  source.reserve_inline_intake(reserve_inline)
  let text = source.read(maximum, path => read(path, false))
  let declarations = native_program_parameter_declarations_file(child, format)
    .map(file => ",\"parameterDeclarations\":" + read(file, true))
    .unwrap_or("")
  let parameters = match optional(child, "parameters-file") {
    Some(file) => read(file, true)
    None => "null"
  }
  let stop_before = match requested_stop {
    Some(value) => ",\"stopBefore\":" + local_business_quote_input(value)
    None => ""
  }
  let wire = "{\"kind\":\"aql\",\"input\":{\"text\":" +
    local_business_quote_input(text) +
    ",\"format\":" +
    local_business_quote_input(source.format) +
    declarations +
    "}" +
    ",\"parameters\":" +
    parameters +
    stop_before +
    (if source.read_only { ",\"readOnly\":true}" } else { "}" })
  let bound = wire.length().to_int64() * 3L
  if bound >= 2147483519L {
    stop("LocalInputExtentUnavailable")
  }
  @run_host.prepare_client_submitted_intent(wire, bound.to_int(), 8192, 64).unwrap_or_else(() => {
      stop("LocalSubmittedInputNotAdmitted")
    },
  )
}
