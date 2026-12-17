///|
priv struct SourceDeclarationSelection[Binding] {
  profile_wire : String
  binding : Binding
  mut used : Bool
}

///|
priv enum SourceDeclarationPublicationPhase {
  Unstarted
  Preparing
  Active
  Retiring
}

///|
pub(all) enum SourceDeclarationPublicationIssue {
  Closed
  ForeignBinding
  ChangedProfile
}

///|
pub struct SourceDeclarationPublication[Binding] {
  priv id : String
  priv mut phase : SourceDeclarationPublicationPhase
  priv mut selection : SourceDeclarationSelection[Binding]?
}

///|
pub fn[Binding] new_source_declaration_publication(
  id : String,
) -> SourceDeclarationPublication[Binding] {
  { id, phase: Unstarted, selection: None, }
}

///|
pub fn[Binding] SourceDeclarationPublication::request_id(
  self : Self[Binding],
) -> String {
  self.id
}

///|
/// Every original in the selected Source installation participates in the
/// comparison, including providers with an optional compiled runtime.
let source_declaration_binding_names : FixedArray[String] = [
  "root", "principalId", "moon", "installation", "profile", "resolveSecret", "runtimeBundleCid",
  "providerMoon",
]

///|
pub fn source_declaration_bindings_match(same : (String) -> Bool) -> Bool {
  for name in source_declaration_binding_names {
    if !same(name) {
      return false
    }
  }
  true
}

///|
fn[Binding] SourceDeclarationPublication::stop(self : Self[Binding]) -> Unit {
  self.phase = Retiring
}

///|
/// The physical owner calls this only after its original cleanup completes.
pub fn[Binding] SourceDeclarationPublication::retire(
  self : Self[Binding],
) -> Unit {
  if self.phase is Retiring {
    self.selection = None
  }
}

///|
/// Recheck only the original installation. Provider authorization remains with
/// the same Site, which must also check its current grant before any send.
pub fn[Binding] SourceDeclarationPublication::require_current(
  self : Self[Binding],
  before_check : () -> Unit,
  same : (Binding) -> Bool,
) -> Result[Unit, SourceDeclarationPublicationIssue] {
  guard self.phase is Active && self.selection is Some(selection) else {
    return Err(Closed)
  }
  before_check()
  if !same(selection.binding) {
    return Err(ForeignBinding)
  }
  selection.used = true
  Ok(())
}

///|
pub fn[Binding] SourceDeclarationPublication::observe_profile(
  self : Self[Binding],
  profile_wire : String,
) -> Result[Unit, SourceDeclarationPublicationIssue] {
  guard self.phase is Active && self.selection is Some(selection) else {
    return Err(Closed)
  }
  if profile_wire == selection.profile_wire {
    Ok(())
  } else {
    self.stop()
    Err(ChangedProfile)
  }
}

///|
/// Failed observation closes admission. The caller retains this same request
/// through the connector's existing physical cleanup acknowledgement.
pub fn[Binding] SourceDeclarationPublication::observation_failed(
  self : Self[Binding],
) -> Unit {
  self.stop()
}

///|
pub async fn[Binding, Output, Failure] SourceDeclarationPublication::execute(
  self : Self[Binding],
  prepare : async () -> Result[(String, Binding), Failure] noraise,
  publish : async (Binding) -> Result[Output, Failure] noraise,
  observe : async (Binding) -> Result[Unit, Failure] noraise,
  closed : () -> Failure,
) -> Result[Output, Failure] noraise {
  guard self.phase is Unstarted else { return Err(closed()) }
  self.phase = Preparing
  defer self.stop()
  let (profile_wire, binding) = match prepare() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard self.phase is Preparing else { return Err(closed()) }
  let selection = { profile_wire, binding, used: false, }
  self.selection = Some(selection)
  self.phase = Active
  let output = match publish(binding) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if selection.used {
    observe(binding).map(_ => output)
  } else {
    Ok(output)
  }
}
