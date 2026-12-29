// Encode and read the subject of the current configured Source decision.

///|
fn authorization_boundary(token : String) -> @authorization.DecisionBoundary? {
  match token {
    "preparation" => Some(Preparation)
    "acquisition" => Some(Acquisition)
    "activation" => Some(Activation)
    "transfer" => Some(Transfer)
    "effect_commit" => Some(EffectCommit)
    _ => None
  }
}

///|
fn authorization_boundary_token(
  boundary : @authorization.DecisionBoundary,
) -> String {
  match boundary {
    Preparation => "preparation"
    Acquisition => "acquisition"
    Activation => "activation"
    Transfer => "transfer"
    EffectCommit => "effect_commit"
  }
}

///|
fn authorization_subject_json(subject : @authorization.DecisionSubject) -> Json {
  Json::object({
    "account_id": Json::string(subject.account_id),
    "configuration_cid": Json::string(subject.configuration_cid),
    "entry_id": Json::string(subject.entry_id),
    "principal": Json::string(subject.tuple.principal),
    "connection": Json::string(subject.tuple.connection),
    "resource": Json::string(subject.tuple.resource),
    "operation": Json::string(subject.tuple.operation),
    "boundary": Json::string(authorization_boundary_token(subject.boundary)),
    "subject_cid": Json::string(subject.subject_cid),
    "context_cid": Json::string(subject.context_cid),
  })
}

///|
/// Subject fields in the fixed order used by `executionAuthorizationAnswer`.
fn authorization_subject_from(
  fields : Array[String],
) -> @authorization.DecisionSubject? {
  if fields.length() != 10 {
    return None
  }
  guard authorization_boundary(fields[7]) is Some(boundary) else { return None }
  Some({
    account_id: fields[0],
    configuration_cid: fields[1],
    entry_id: fields[2],
    tuple: {
      principal: fields[3],
      connection: fields[4],
      resource: fields[5],
      operation: fields[6],
    },
    boundary,
    subject_cid: fields[8],
    context_cid: fields[9],
  })
}

///|
fn authorization_strings(values : Array[String]) -> Json {
  Json::array(values.map(value => Json::string(value)))
}
