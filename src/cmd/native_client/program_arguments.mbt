///|
priv enum NativeProgramInput {
  ProgramFile(String)
  InlineProgram(String)
}

///|
priv struct NativeProgramSource {
  input : NativeProgramInput
  format : String
  read_only : Bool
}

///|
fn native_program_source(
  operation : String,
  child : @argparse.Matches,
) -> NativeProgramSource raise ClientStop {
  if local_quick_query_operation(operation) {
    return {
      input: InlineProgram(required(child, "query")),
      format: if operation == "sql" {
        "sql"
      } else {
        "aql-text"
      },
      read_only: true,
    }
  }
  let input = match
    (optional(child, "program-file"), optional(child, "source")) {
    (Some(_), Some(_)) => stop("ConflictingProgramInputs")
    (Some(path), None) => ProgramFile(path)
    (None, Some(source)) => InlineProgram(source)
    (None, None) => stop("ProgramFileRequired")
  }
  let format = optional(child, "format").unwrap_or_else(() => {
    stop("ProgramSourceFormatRequired")
  })
  { input, format, read_only: false, }
}

///|
fn native_program_parameter_declarations_file(
  child : @argparse.Matches,
  format : @frontend.Format,
) -> String? raise ClientStop {
  let file = optional(child, "parameter-declarations-file")
  guard file is None || format is (Text | Sql) else {
    stop("external declarations require aql-text or sql")
  }
  file
}

///|
// Match the existing bounded text reader's signed byte representation.
// An adopted Local Request still reserves and checks its own payload budget.
let native_owned_program_maximum : Int64 = 2147483518L

///|
// Only owned intake needs to back an argv payload. The physical file reader
// already reserves its observed file size before taking the original Reader.
fn NativeProgramSource::reserve_inline_intake(
  self : Self,
  reserve : (Int64) -> Unit raise ClientStop,
) -> Unit raise ClientStop {
  if self.input is InlineProgram(text) {
    reserve(text.length().to_int64() * 3L)
  }
}

///|
// Check preserved UTF-8 bytes for both representations. Physical file reads
// still enforce their limit before obtaining the Reader or allocating payload.
fn NativeProgramSource::read(
  self : Self,
  maximum : Int64,
  read_file : (String) -> String raise ClientStop,
) -> String raise ClientStop {
  let text = match self.input {
    ProgramFile(path) => read_file(path)
    InlineProgram(source) => source
  }
  guard @scalar.admit_utf8_length64(text, maximum) is Ok(_) else {
    stop("LocalInputExtentUnavailable")
  }
  text
}

///|
// Public command spellings select the existing input fields only. No Program,
// Submission, authorization or execution state is issued by argument parsing.
fn normalize_native_program_arguments(
  matches : @argparse.Matches,
) -> Unit raise ClientStop {
  guard matches.subcommand is Some((operation, child)) &&
    ["check", "explain", "run"].contains(operation) else {
    return
  }
  if operation == "run" {
    ignore(native_requested_stop_before(child))
    let directory = @env.current_dir().unwrap_or_else(() => {
      stop("ProjectConfigurationDirectoryUnavailable")
    })
    ignore(
      local_result_delivery_selection(child, directory, run_presentation=true),
    )
  }
  let saved_remote = operation == "explain" && remote_only_command(matches)
  if operation == "explain" && native_static_explanation_selected(child) {
    if optional(child, "run") is Some(_) ||
      saved_remote ||
      child.flags.get("verbose").unwrap_or(false) ||
      child.flags.get("json").unwrap_or(false) ||
      (
        child.flags.get("explanation-json").unwrap_or(false) &&
        optional(child, "explanation-language") is Some(_)
      ) {
      stop("ConflictingLocalStaticExplanationSelection")
    }
    ignore(native_static_explanation_language(child))
  }
  if saved_remote {
    return // The Remote Run reference is read by prepare_remote_cli_command.
  }
  if operation == "explain" && optional(child, "run") is Some(id) {
    if id.is_empty() || @utf8.encode(id).length() > 4096 {
      stop("InvalidLocalSavedPlanSelection")
    }
    for
      field in [
        "program", "program-file", "format", "parameters-file", "params", "parameter-declarations-file",
      ] {
      if optional(child, field) is Some(_) {
        stop("ConflictingLocalSavedPlanSelection")
      }
    }
    return // Saved bytes never resolve another Program or current parameters.
  }
  if optional(child, "program") is Some(path) {
    if optional(child, "program-file") is Some(_) ||
      optional(child, "source") is Some(_) {
      stop("ConflictingProgramInputs")
    }
    // An implicit positional format preserves its original aql-text wire tag.
    child.values["program-file"] = [path]
    ignore(child.values.remove("program"))
    if optional(child, "format") is None {
      child.values["format"] = ["aql-text"]
    }
  }
  ignore(native_program_source(operation, child))
  match (optional(child, "params"), optional(child, "parameters-file")) {
    (Some(_), Some(_)) => stop("ConflictingParameterInputs")
    (Some(path), None) => {
      child.values["parameters-file"] = [path]
      ignore(child.values.remove("params"))
    }
    _ => ()
  }
}

///|
fn native_static_explanation_selected(
  child : @argparse.Matches,
) -> Bool raise ClientStop {
  child.flags.get("explanation-json").unwrap_or(false) ||
  optional(child, "explanation-language") is Some(_)
}

///|
fn native_static_explanation_language(
  child : @argparse.Matches,
) -> @run_host.ClientExplanationLanguage? raise ClientStop {
  match optional(child, "explanation-language") {
    None => None
    Some("en") => Some(English)
    Some("ja") => Some(Japanese)
    Some(_) => stop("InvalidLocalStaticExplanationLanguage")
  }
}

///|
// The existing closed intent option is a continuation restriction, never an
// Account decision, approval, Checkpoint or permission to start physical work.
fn native_requested_stop_before(
  child : @argparse.Matches,
) -> String? raise ClientStop {
  match optional(child, "stop-before") {
    None => None
    Some("commit") => Some("commit")
    Some(_) => stop("UnsupportedStopBeforeBoundary")
  }
}
