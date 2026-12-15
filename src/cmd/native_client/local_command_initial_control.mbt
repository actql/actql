///|
// Caller retention of the original decoded input and pinned parser graph.
// This is initial control DATA, not a Host, Read or cleanup acknowledgement.
priv struct LocalCommandParsedInput {
  arguments : Array[String]
  definition : @argparse.Command
  mut matches : @argparse.Matches?
  classes : LocalCommandArgumentClasses?
}

///|
priv suberror NativeCommandArgumentStop {
  NativeCommandArgumentStop(String)
}

///|
// Connect bounded input from normal main before physical Host acquisition.
// This command connection does not issue capacity or authorization.
extern "C" fn command_capture_native_entry() -> Unit = "actql_native_client_capture_command_entry"

///|
// Only immutable application text crosses this boundary after a successful
// Read leave. Actual partial-acquisition receivers stay with their own Owner.
#borrow(original)
extern "C" fn command_control_copy_text(original : String) -> String = "actql_native_client_copy_command_control_text"

///|
// The synchronous foreign call observes only liveness, never MoonBit layout.
// Retain original argv/Command through the final physical cleanup call.
// Mutable Matches move into the command call and must retire before that close.
#borrow(original)
extern "C" fn command_initial_control_keep_alive(
  original : LocalCommandParsedInput,
) -> Unit = "actql_native_client_keep_initial_command_control"

///|
// argparse treats a separate leading-hyphen token as an option. Attach
// signed decimals to this integer option, leaving actual option tokens alone.
fn native_client_parse_arguments(
  arguments : ArrayView[String],
) -> ArrayView[String] {
  for index, argument in arguments {
    if argument == "--" {
      break
    }
    if argument == "--expected-revision" && index + 1 < arguments.length() {
      let value = arguments[index + 1]
      if value.length() > 1 &&
        value.has_prefix("-") &&
        value[1:].iter().all(ch => ch >= '0' && ch <= '9') {
        let normalized = arguments[:index].to_owned()
        normalized.push("--expected-revision=" + value)
        for tail in arguments[index + 2:] {
          normalized.push(tail)
        }
        return normalized[:]
      }
    }
  }
  arguments
}

///|
fn parse_native_initial_arguments(
  arguments : Array[String],
  selected : Bool,
) -> LocalCommandParsedInput raise {
  let definition = command()
  // Explicit argv prevents the pinned default_argv from obtaining another
  // native argument array. Include argv0 in the retained original, not parse.
  let start = if arguments.is_empty() { 0 } else { 1 }
  command_diagnostic_json.val = local_command_argument_diagnostic_json(
    arguments,
  )
  let matches = definition.parse(
    argv=native_client_parse_arguments(arguments[start:]),
  ) catch {
    error => raise NativeCommandArgumentStop(error.to_string())
  }
  command_diagnostic_json.val = local_command_json_selected(matches)
  let classes = if selected {
    let observed = command_preparation_result(command_preargument_classes())
    if observed.arguments != arguments.length() {
      stop("LocalCommandArgumentsChanged")
    }
    Some(observed)
  } else {
    None
  }
  { arguments, definition, matches: Some(matches), classes, }
}

///|
fn parse_native_initial_command(
  selected : Bool,
) -> LocalCommandParsedInput raise {
  // Exactly one native OS-to-managed copy after the raw bounds observation.
  parse_native_initial_arguments(@env.args(), selected)
}

///|
// Project/product selection may insert Read-managed values into these maps.
// Transfer the original Matches into this command call exactly
// once, so this initial record cannot keep those later aliases through Read
// retirement. Returning drops only caller references, never a physical ACK.
async fn LocalCommandParsedInput::consume_matches(
  self : LocalCommandParsedInput,
  operation : async (@argparse.Matches) -> Unit raise ClientStop,
) -> Unit raise ClientStop {
  guard self.matches is Some(matches) else {
    stop("LocalCommandAlreadyConsumed")
  }
  self.matches = None
  operation(matches)
}
