///|
#derive(Eq)
priv enum ServicePhase {
  Absent
  Declared
  NativeBound
  Bound
  Retiring
  Failed
}

///|
// This state belongs to a single synchronous installed Host bootstrap. It retains
// no Node objects, application input, credentials, or child cleanup handles.
struct NodeStartup {
  mut journal : ServicePhase
  mut mock_model : ServicePhase
  mut host_preparation : HostPreparationPhase
}

///|
#export_name("create_node_startup")
pub fn create_node_startup() -> NodeStartup {
  { journal: Absent, mock_model: Absent, host_preparation: AwaitingInput, }
}

///|
#export_name("declare_journal")
pub fn NodeStartup::declare_journal(
  self : NodeStartup,
  observe_original : () -> Bool,
) -> Bool {
  if self.journal != Absent || !observe_original() {
    return false
  }
  self.journal = Declared
  true
}

///|
#export_name("admit_journal_native")
pub fn NodeStartup::admit_journal_native(
  self : NodeStartup,
  same_service : Bool,
  observe_constructors : () -> Bool,
) -> Bool {
  same_service && self.journal == Declared && observe_constructors()
}

///|
#export_name("journal_native_bound")
pub fn NodeStartup::journal_native_bound(self : NodeStartup) -> Unit {
  self.journal = NativeBound
}

///|
#export_name("admit_journal_namespace")
pub fn NodeStartup::admit_journal_namespace(
  self : NodeStartup,
  same_service : Bool,
) -> Bool {
  same_service && self.journal == NativeBound
}

///|
#export_name("journal_bound")
pub fn NodeStartup::journal_bound(self : NodeStartup) -> Unit {
  self.journal = Bound
}

///|
#export_name("journal_current")
pub fn NodeStartup::journal_current(
  self : NodeStartup,
  observe_original : () -> Bool,
) -> Bool {
  self.journal == Bound && observe_original()
}

///|
#export_name("retire_journal")
pub fn NodeStartup::retire_journal(self : NodeStartup) -> Unit {
  self.journal = Retiring
}

///|
#export_name("admit_mock_model")
pub fn NodeStartup::admit_mock_model(
  self : NodeStartup,
  observe_original : () -> Bool,
) -> Bool {
  self.mock_model == Absent && observe_original()
}

///|
#export_name("declare_mock_model")
pub fn NodeStartup::declare_mock_model(self : NodeStartup) -> Unit {
  self.mock_model = Declared
}

///|
#export_name("admit_mock_model_namespace")
pub fn NodeStartup::admit_mock_model_namespace(
  self : NodeStartup,
  same_service : Bool,
) -> Bool {
  same_service && self.mock_model == Declared
}

///|
#export_name("mock_model_bound")
pub fn NodeStartup::mock_model_bound(self : NodeStartup) -> Unit {
  self.mock_model = Bound
}

///|
#export_name("mock_model_current")
pub fn NodeStartup::mock_model_current(
  self : NodeStartup,
  observe_original : () -> Bool,
) -> Bool {
  self.mock_model == Bound && observe_original()
}

///|
#export_name("retire_mock_model")
pub fn NodeStartup::retire_mock_model(self : NodeStartup) -> Unit {
  self.mock_model = Retiring
}

///|
#export_name("fail_startup")
pub fn NodeStartup::fail_startup(self : NodeStartup) -> Unit {
  if self.journal != Absent {
    self.journal = Failed
  }
  if self.mock_model != Absent {
    self.mock_model = Failed
  }
}
