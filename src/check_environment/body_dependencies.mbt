///|
#derive(Eq, Debug)
pub(all) enum BodyDependencyIssue {
  ForeignEnvironment
  UnsupportedBodyGrammar(String)
  MissingBodyAdmission
}

///|
struct ContractBodyDependencies {
  value : ProtocolValueContract
}

///|
/// Interpret direct contract dependencies only for an admitted body grammar.
/// A checked value-contract body has no external ContractRef positions; it
/// depends on its pinned governing grammar. Other kinds are not empty leaves.
/// This is not a complete Unit closure or admission of the governing grammar's
/// own semantic dependencies, which the enclosing selector must also process.
pub fn check_body_dependencies(
  values : ProtocolValueContracts,
  envelope : ContractEnvelope,
) -> Result[ContractBodyDependencies, BodyDependencyIssue] {
  if !physical_equal(
      member_environment(envelope.item),
      values.policies.references.contents.registry.environment,
    ) {
    return Err(ForeignEnvironment)
  }
  if !protocol_value_kind(envelope.kind) {
    return Err(UnsupportedBodyGrammar(envelope.kind))
  }
  match protocol_value_for(values, envelope) {
    None => Err(MissingBodyAdmission)
    Some(value) => Ok({ value, })
  }
}

///|
pub fn body_dependency_contract(
  v : ContractBodyDependencies,
) -> ContractEnvelope {
  v.value.envelope
}

///|
pub fn body_dependency_value(
  v : ContractBodyDependencies,
) -> ProtocolValueContract {
  v.value
}

///|
/// The Command presence form additionally depends on its domain-specific
/// governing record. Child types retain the existing ValueContract grammar.
/// ResourceKind/ArtifactType strings remain data, not ContractRefs.
pub fn body_dependency_count(v : ContractBodyDependencies) -> Int32 {
  match v.value.body {
    Value(_) => 1
    CommandInput(_) => 2
  }
}

///|
pub fn body_dependency_at(
  v : ContractBodyDependencies,
  index : Int32,
) -> String? {
  match (v.value.body, index) {
    (Value(_), 0) => Some(protocol_value_grammar_cid())
    (CommandInput(_), 0) => Some(catalog_body_grammar_cid())
    (CommandInput(_), 1) => Some(protocol_value_grammar_cid())
    _ => None
  }
}
