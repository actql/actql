///|
#derive(Eq)
priv enum HostPreparationPhase {
  AwaitingInput
  RetainedInput
  PreparedHost
  RetiredHost
}

///|
#export_name("admit_host_input")
pub fn NodeStartup::admit_host_input(self : NodeStartup) -> Bool {
  self.host_preparation == AwaitingInput
}

///|
#export_name("retain_host_input")
pub fn NodeStartup::retain_host_input(
  self : NodeStartup,
  original_references : Int32,
  admit_snapshot : () -> Bool,
) -> Bool {
  guard self.admit_host_input() && original_references == 0 && admit_snapshot() else {
    return false
  }
  self.host_preparation = RetainedInput
  true
}

///|
#export_name("select_local_host_input")
pub fn select_local_host_input(
  has_local_mode : (String) -> Bool,
  has_endpoint : () -> Bool,
) -> Bool {
  has_local_mode("local") && !has_endpoint()
}

///|
#export_name("prepare_selected_host")
pub fn NodeStartup::prepare_selected_host(
  self : NodeStartup,
  omitted_input : Bool,
  same_input : () -> Bool,
  check_original : () -> Unit,
) -> Bool {
  guard self.host_preparation == AwaitingInput ||
    self.host_preparation == RetainedInput else {
    return false
  }
  check_original()
  guard omitted_input ||
    (self.host_preparation == RetainedInput && same_input()) else {
    return false
  }
  self.host_preparation = PreparedHost
  true
}

///|
#export_name("selected_host_current")
pub fn NodeStartup::selected_host_current(
  self : NodeStartup,
  same_original : () -> Bool,
) -> Bool {
  self.host_preparation == PreparedHost && same_original()
}

///|
#export_name("can_retire_selected_host")
pub fn NodeStartup::can_retire_selected_host(
  self : NodeStartup,
  same_original : () -> Bool,
) -> Bool {
  (
    self.host_preparation == PreparedHost ||
    self.host_preparation == RetiredHost
  ) &&
  same_original()
}

///|
#export_name("retire_selected_host")
pub fn NodeStartup::retire_selected_host(self : NodeStartup) -> Unit {
  self.host_preparation = RetiredHost
}

///|
#export_name("admit_selected_local_input")
pub fn admit_selected_local_input(
  key_count : Int32,
  has_key : (String) -> Bool,
  equals_text : (String, String) -> Bool,
  admit_installation : () -> Bool,
) -> Bool {
  key_count == 3 &&
  has_key("mode") &&
  has_key("installation") &&
  has_key("profile") &&
  equals_text("mode", "local") &&
  equals_text("profile", "mock") &&
  admit_installation()
}

///|
#export_name("admit_selected_local_installation")
pub fn admit_selected_local_installation(
  key_count : Int32,
  first_key_is : (String) -> Bool,
  directory_text_length : () -> Int32,
) -> Bool {
  key_count == 1 && first_key_is("directory") && directory_text_length() > 0
}
