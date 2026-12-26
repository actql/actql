///|
#export_name("concrete_startup_image_path")
pub fn concrete_startup_image_path(path : String) -> Bool {
  for part in path.split("/") {
    if part == "" || part == "." || part == ".." || part.contains("\\") {
      return false
    }
  }
  true
}

///|
#export_name("startup_image_dependency_name")
pub fn startup_image_dependency_name(specifier : String) -> String {
  if specifier.has_prefix(".") ||
    specifier.has_prefix("/") ||
    specifier.has_prefix("#") ||
    specifier.contains(":") {
    return ""
  }
  let end = specifier.find("/")
  if specifier.has_prefix("@") {
    guard end is Some(first) else { return "" }
    let rest = specifier[first + 1:]
    guard rest.find("/") is Some(second) else { return specifier }
    specifier[:first + second + 1].to_owned()
  } else {
    end.map_or(specifier, at => specifier[:at].to_owned())
  }
}

///|
#export_name("startup_image_file_specifier")
pub fn startup_image_file_specifier(specifier : String) -> Bool {
  specifier.has_prefix("file:") ||
  specifier.has_prefix("./") ||
  specifier.has_prefix("../") ||
  specifier.has_prefix("/")
}

///|
/// Select the format from the nearest captured package manifest.
#export_name("startup_image_module_format")
pub fn startup_image_module_format(
  path : String,
  package_type : (String) -> String,
) -> String {
  if path.has_suffix(".mjs") {
    return "module"
  }
  if path.has_suffix(".cjs") {
    return "commonjs"
  }
  if path.has_suffix(".json") {
    return "json"
  }
  if !path.has_suffix(".js") {
    return ""
  }
  for length = path.rev_find("/").map_or(0, separator => separator + 1) {
    match package_type(path[:length].to_owned()) {
      "" if length > 0 =>
        continue path[:length - 1]
          .rev_find("/")
          .map_or(0, separator => separator + 1)
      "module" => break "module"
      _ => break "commonjs"
    }
  }
}

///|
/// Deliver only the selected original. Node retains transport and cache ownership.
#export_name("admit_startup_image_delivery")
pub fn admit_startup_image_delivery(
  selected : Bool,
  covered : () -> Bool,
  check_current : () -> Unit,
  has_format : () -> Bool,
  mark_delivered : () -> Unit,
) -> String {
  if !selected {
    return if covered() { "UncapturedInitialControlImage" } else { "" }
  }
  check_current()
  if !has_format() {
    return "UncapturedInitialControlImageDomain"
  }
  mark_delivered()
  ""
}
