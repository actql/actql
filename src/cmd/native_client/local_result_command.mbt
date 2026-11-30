///|
// Presentation selection only. Names must come from the actual committed
// Manifest, never a Policy allowlist or a current project declaration.
fn local_result_name(
  original_names : String,
  requested : String?,
) -> String raise ClientStop {
  guard @decode.elements(local_input_cursor(original_names)) is Ok(items) else {
    stop("LocalResultInventoryUnavailable")
  }
  let names : Map[String, Bool] = Map([])
  let mut sole = ""
  for item in items {
    guard @decode.text(item) is Ok(name) &&
      !name.is_empty() &&
      name.length() <= 128 &&
      !names.contains(name) else {
      stop("LocalResultInventoryUnavailable")
    }
    names[name] = true
    sole = name
  }
  match requested {
    Some(name) => {
      if !names.contains(name) {
        stop("LocalResultNotDeclared")
      }
      name
    }
    None => {
      if names.length() != 1 {
        stop("LocalResultNameRequired")
      }
      sole
    }
  }
}

///|
fn local_result_format(child : @argparse.Matches) -> String raise ClientStop {
  let format = optional(child, "format").unwrap_or("jsonl")
  if !(format == "jsonl" || format == "json" || format == "csv") {
    stop("InvalidLocalReadSelection")
  }
  format
}

///|
// File delivery needs its actual Writer/egress adapter and receipt custody.
// A stdout grant is never redirected or relabelled as file delivery.
fn local_result_stdout_only(child : @argparse.Matches) -> Unit raise ClientStop {
  for name in ["output", "deliver", "receipt"] {
    if child.values.contains(name) {
      stop("LocalResultFileDeliveryUnavailable")
    }
  }
  if child.flags.get("json").unwrap_or(false) {
    stop("LocalResultJsonEnvelopeUnavailable")
  }
}

///|
// Read the same original Run and same Store; none of these metadata suppliers
// issues current permission, a new Run or an available-payload observation.
fn LocalCommandResultOriginal::deliver(
  self : LocalCommandResultOriginal,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  child : @argparse.Matches,
  table? : Bool = false,
) -> String raise ClientStop {
  native_timing_begin(6)
  defer native_timing_end(6)
  let directory = @env.current_dir().unwrap_or_else(() => {
    stop("ProjectConfigurationDirectoryUnavailable")
  })
  let delivery = local_result_delivery_selection(child, directory)
  if delivery.files.is_empty() {
    local_result_stdout_only(child)
  } else if table {
    stop("ConflictingLocalResultDelivery")
  }
  let format = local_result_format(child)
  let host = self.host
  let scope = self.scope
  let original = self.original
  guard self.owner.journal_read_open &&
    !self.owner.closing &&
    !self.owner.closed else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  local_result_host_value(
    self.capture.check_current_in_original_read(),
    "selected read current",
  )
  let reference = local_original_run_reference(original.definition(), scope)
  guard reference is Object(fields) else { stop("LocalOriginalRunUnavailable") }
  let selected : LocalOriginalRunSelection = {
    request: original.request(),
    submission: original.reference(),
    reference,
    namespace_id: json_text(fields, "namespaceId").unwrap_or_else(() => {
      stop("LocalOriginalRunUnavailable")
    }),
    run_definition_cid: json_text(fields, "runDefinitionCid").unwrap_or_else(() => {
      stop("LocalOriginalRunUnavailable")
    }),
  }
  let binding = if table {
    match self.binding.for_sdk_table(self.policy) {
      Ok(value) => value
      Err(issue) => stop(local_read_issue(issue))
    }
  } else {
    self.binding
  }
  let parameters = match binding.disclosure_parameters() {
    Ok(value) => value
    Err(issue) => stop(local_read_issue(issue))
  }
  let purpose = parameters.purpose
  let max_output = parameters.max_output_bytes
  let attempt_id = local_generation_cid(crypto)
  let store = self.store
  local_result_host_value(
    self.capture.check_current_in_original_read(),
    "committed Result current",
  )
  let names = self.result_names
  if !delivery.files.is_empty() {
    return local_result_file_deliveries(
      host, settings, crypto, child, self, selected, names, delivery,
    )
  }
  let result_name = local_result_name(names, optional(child, "result"))
  let request : @local_result.NativeResultAccessRequest = {
    namespace_id: selected.namespace_id,
    authority_scope_cid: scope,
    run_definition_cid: selected.run_definition_cid,
    principal_id: settings.principal,
    purpose,
    result_name,
    format,
    attempt_id,
  }
  let current = if binding.installed_original_result_read_selected() {
    () => {
      binding.authorize_selected_result_lookup(
        selected.request,
        request,
        local_utc_now(),
      )
      is Ok(_)
    }
  } else {
    () => {
      local_delivery_lookup_allowed(
        host,
        settings,
        crypto,
        scope,
        result_name,
        capture=Some(self.capture),
      )
    }
  }
  if !current() {
    stop("LocalReadAuthorizationDenied")
  }
  let material = if table {
    guard self.owner.business is Some(business) &&
      business.result_binding is None &&
      business.result_material is None else {
      stop("LocalReadOriginalCustodyUnavailable")
    }
    // The original command owns both the bounded SDK row frame and the table.
    business.result_binding = Some(binding)
    let bytes = max_output.to_int64()
    let quote = local_host_metadata_price(
      local_host_metadata_units(
        3L * bytes + 1000L,
        4L * bytes + 1000L,
        3L * bytes,
        3L * bytes,
      ),
    )
    command_preparation_result(
      self.owner.prepare_host_metadata(quote, quote),
      stage=Some("SDK table rows"),
    )
    let receiver = match
      binding.prepare_material_receiver(
        selected.request,
        store,
        request,
        local_generation_cid(crypto),
        local_utc_now(),
        1000,
        max_output,
        128,
        Int::min(16384, max_output),
      ) {
      Ok(value) => value
      Err(issue) => stop(local_read_issue(issue))
    }
    business.result_material = Some(receiver)
    Some(receiver)
  } else {
    None
  }
  match
    binding.authorize_read_request(
      selected.request,
      request,
      local_utc_now(),
      max_output_bytes=Some(max_output),
    ) {
    Ok(_) => ()
    Err(issue) => stop(local_read_issue(issue))
  }
  local_admitted_result_stream(
    host~,
    settings~,
    selected~,
    binding~,
    request~,
    scope~,
    purpose~,
    result_name~,
    format~,
    attempt_id~,
    max_output~,
    current~,
    store~,
    retained=self.owner.business,
    captured_selection=Some(original),
    material~,
  )
}

///|
// Only the output boundary: a Local sink has already written payload bytes.
// This does not observe Run completion, publication or a delivery receipt.
fn local_payload_already_streamed(matches : @argparse.Matches) -> Bool {
  match matches.subcommand {
    Some(("result", child)) if child.flags.get("json").unwrap_or(false) => false
    Some(("read", _)) | Some(("result", _)) | Some(("sql", _)) =>
      matches.values.get("mode") == Some(["local"])
    Some(("aql", child)) =>
      child.values.contains("query") &&
      matches.values.get("mode") == Some(["local"])
    _ => false
  }
}
