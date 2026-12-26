///|
/// Project locators only. These values neither capture installation originals
/// nor admit a Program, resolve a credential, or authorize an operation.
struct ClientProjectConfiguration {
  connectors : String?
  model_tasks : String?
  lock : String?
  state_dir : String
  profile : String?
  profiles : Map[String, ClientProjectConfiguration]?
  mock_catalog : String?
  mock_data : String?
  mock_upstream_model_outputs : String?
  mock_answers : Array[(String, String)]
}

///|
#derive(Eq, Debug)
pub(all) enum ClientProjectConfigurationIssue {
  InvalidConfiguration
}

///|
fn project_configuration_text(value : @decode.Cursor) -> String? {
  match @decode.text(value) {
    Ok(text) if !text.is_empty() && !text.contains("\u{0000}") => Some(text)
    _ => None
  }
}

///|
fn project_configuration_optional_text(
  object : @decode.ObjectView,
  key : String,
) -> Result[String?, ClientProjectConfigurationIssue] {
  match @decode.field(object, key) {
    Missing => Ok(None)
    Present(value) =>
      match project_configuration_text(value) {
        Some(text) => Ok(Some(text))
        None => Err(InvalidConfiguration)
      }
    ExplicitNull => Err(InvalidConfiguration)
  }
}

///|
/// Read the public project shape through the existing strict source/decoder
/// Owners. The limits are intake bounds, not physical funding or permission.
/// Locators remain relative to the selected configuration file; this reader
/// performs no path resolution, file access, environment lookup or mutation.
pub fn admit_client_project_configuration(
  wire : String,
) -> Result[ClientProjectConfiguration, ClientProjectConfigurationIssue] {
  let root = match project_metadata_cursor(@utf8.encode(wire)) {
    Ok(value) => value
    Err(_) => return Err(InvalidConfiguration)
  }
  let object = match
    @decode.closed_object(root, [
      "version", "connectors", "model_tasks", "lock", "state_dir", "profile", "mock",
      "profiles",
    ]) {
    Ok(value) => value
    Err(_) => return Err(InvalidConfiguration)
  }
  guard @decode.lookup(object, "version") is Some(version) &&
    @decode.text(version) == Ok("actql-config/0.1") else {
    return Err(InvalidConfiguration)
  }
  let profile = match project_configuration_optional_text(object, "profile") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let profiles = match @decode.field(object, "profiles") {
    Missing => None
    ExplicitNull => return Err(InvalidConfiguration)
    Present(value) =>
      match project_configuration_profiles(value) {
        Ok(entries) => Some(entries)
        Err(issue) => return Err(issue)
      }
  }
  if profiles is Some(entries) {
    guard @decode.closed_object(root, ["version", "profile", "profiles"])
      is Ok(_) else {
      return Err(InvalidConfiguration)
    }
    if profile is Some(name) {
      guard entries.get(name) is Some(default_profile) else {
        return Err(InvalidConfiguration)
      }
      return Ok({ ..default_profile, profiles: Some(entries), })
    }
  }
  project_configuration_locators(object, profile, profiles)
}

///|
fn project_configuration_profiles(
  value : @decode.Cursor,
) -> Result[
  Map[String, ClientProjectConfiguration],
  ClientProjectConfigurationIssue,
] {
  guard @decode.object_length(value) is Some(count) else {
    return Err(InvalidConfiguration)
  }
  let entries = Map([], capacity=count)
  for index in 0..<count {
    guard @decode.field_at(value, index) is Some((name, item)) &&
      !name.is_empty() &&
      !name.contains("\u{0000}") &&
      @decode.closed_object(item, [
        "connectors", "model_tasks", "lock", "state_dir", "mock",
      ])
      is Ok(object) else {
      return Err(InvalidConfiguration)
    }
    let entry = match project_configuration_locators(object, Some(name), None) {
      Ok(entry) => entry
      Err(issue) => return Err(issue)
    }
    if name != "mock" &&
      (
        entry.mock_catalog is Some(_) ||
        entry.mock_data is Some(_) ||
        entry.mock_upstream_model_outputs is Some(_) ||
        !entry.mock_answers.is_empty()
      ) {
      return Err(InvalidConfiguration)
    }
    entries[name] = entry
  }
  Ok(entries)
}

///|
fn project_configuration_locators(
  object : @decode.ObjectView,
  profile : String?,
  profiles : Map[String, ClientProjectConfiguration]?,
) -> Result[ClientProjectConfiguration, ClientProjectConfigurationIssue] {
  let connectors = match
    project_configuration_optional_text(object, "connectors") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let model_tasks = match
    project_configuration_optional_text(object, "model_tasks") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let lock = match project_configuration_optional_text(object, "lock") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let state_dir = match
    project_configuration_optional_text(object, "state_dir") {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut mock_catalog = None
  let mut mock_data = None
  let mut mock_upstream_model_outputs = None
  let mock_answers : Array[(String, String)] = []
  match @decode.field(object, "mock") {
    Missing => ()
    ExplicitNull => return Err(InvalidConfiguration)
    Present(value) => {
      let mock = match
        @decode.closed_object(value, [
          "catalog", "data", "answers", "upstream_model_outputs",
        ]) {
        Ok(value) => value
        Err(_) => return Err(InvalidConfiguration)
      }
      mock_catalog = match
        project_configuration_optional_text(mock, "catalog") {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      mock_data = match project_configuration_optional_text(mock, "data") {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      mock_upstream_model_outputs = match
        project_configuration_optional_text(mock, "upstream_model_outputs") {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match @decode.field(mock, "answers") {
        Missing => ()
        ExplicitNull => return Err(InvalidConfiguration)
        Present(answers) => {
          guard @decode.object_length(answers) is Some(count) else {
            return Err(InvalidConfiguration)
          }
          for index in 0..<count {
            guard @decode.field_at(answers, index) is Some((task, value)) &&
              !task.is_empty() &&
              !task.contains("\u{0000}") &&
              project_configuration_text(value) is Some(path) else {
              return Err(InvalidConfiguration)
            }
            mock_answers.push((task, path))
          }
        }
      }
    }
  }
  Ok({
    connectors,
    model_tasks,
    lock,
    state_dir: state_dir.unwrap_or("./.actql"),
    profile,
    profiles,
    mock_catalog,
    mock_data,
    mock_upstream_model_outputs,
    mock_answers,
  })
}

///|
pub fn ClientProjectConfiguration::connectors_file(self : Self) -> String? {
  self.connectors
}

///|
pub fn ClientProjectConfiguration::model_tasks_file(self : Self) -> String? {
  self.model_tasks
}

///|
pub fn ClientProjectConfiguration::lock_file(self : Self) -> String? {
  self.lock
}

///|
pub fn ClientProjectConfiguration::state_directory(self : Self) -> String {
  self.state_dir
}

///|
pub fn ClientProjectConfiguration::selected_profile(self : Self) -> String? {
  self.profile
}

///|
pub fn ClientProjectConfiguration::has_named_profiles(self : Self) -> Bool {
  self.profiles is Some(_)
}

///|
pub fn ClientProjectConfiguration::mock_catalog_file(self : Self) -> String? {
  self.mock_catalog
}

///|
pub fn ClientProjectConfiguration::mock_data_file(self : Self) -> String? {
  self.mock_data
}

///|
pub fn ClientProjectConfiguration::mock_upstream_model_outputs_file(
  self : Self,
) -> String? {
  self.mock_upstream_model_outputs
}

///|
pub fn ClientProjectConfiguration::mock_answer_count(self : Self) -> Int32 {
  self.mock_answers.length()
}

///|
pub fn ClientProjectConfiguration::mock_answer_at(
  self : Self,
  index : Int32,
) -> (String, String)? {
  if index < 0 || index >= self.mock_answers.length() {
    None
  } else {
    Some(self.mock_answers[index])
  }
}

///|
/// Resolve an explicitly declared named profile to its own locators. The
/// original project and the selected name keep using the existing selector;
/// this metadata does not grant a connection or open an installation.
pub fn ClientProjectConfiguration::resolve_named_profile(
  self : Self,
  requested : String?,
  max_work : Int32,
) -> Result[(ClientProjectConfiguration, String?), ClientProjectProfileIssue] {
  let selected = resolve_client_project_profile_name(
    Some(self),
    requested,
    max_work,
  )
  match selected {
    Err(issue) => Err(issue)
    Ok(selected) =>
      match self.profiles {
        None => Ok((self, selected))
        Some(profiles) =>
          match selected {
            Some(name) if profiles.get(name) is Some(entry) =>
              Ok((entry, selected))
            _ => Err(InvalidProfile)
          }
      }
  }
}
