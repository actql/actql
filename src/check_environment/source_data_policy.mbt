///|
#derive(Eq, Debug)
pub(all) enum DataClassification {
  Public
  Internal
  Confidential
  Restricted
  Unknown
}

///|
pub fn data_classification_from_name(name : String) -> DataClassification? {
  match name {
    "public" => Some(Public)
    "internal" => Some(Internal)
    "confidential" => Some(Confidential)
    "restricted" => Some(Restricted)
    "unknown" => Some(Unknown)
    _ => None
  }
}

///|
pub fn data_classification_name(value : DataClassification) -> String {
  match value {
    Public => "public"
    Internal => "internal"
    Confidential => "confidential"
    Restricted => "restricted"
    Unknown => "unknown"
  }
}

///|
/// Parse the exact resource declarations shared by adopted Sites and local
/// connections. An omitted resource retains Unknown.
pub fn admit_source_resource_classifications(
  value : @decode.Cursor,
) -> Map[String, DataClassification]? {
  guard @decode.object_length(value) is Some(count) else { return None }
  let classifications = Map([])
  for index in 0..<count {
    guard @decode.field_at(value, index) is Some((resource, name)) &&
      !resource.is_empty() &&
      @decode.text(name).to_option().bind(data_classification_from_name)
      is Some(classification) else {
      return None
    }
    classifications[resource] = classification
  }
  Some(classifications)
}

///|
pub fn source_resource_classification(
  classifications : Map[String, DataClassification],
  resource : String,
) -> DataClassification {
  classifications.get(resource).unwrap_or(Unknown)
}

///|
pub fn data_classification_rank(value : DataClassification) -> Int32 {
  match value {
    Public => 0
    Internal => 1
    Confidential => 2
    Restricted => 3
    Unknown => 4
  }
}

///|
pub(all) struct DataPolicyLimits {
  max_work : Int32
  max_policies : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum DataPolicyIssue {
  InvalidLimits
  WorkLimit
  PolicyLimit
  InvalidPolicy(Int32)
}

///|
struct SourceDataPolicy {
  envelope : ContractEnvelope
  source_ref : String
  classification : DataClassification
}

///|
struct SourceViewPolicy {
  reference : CatalogReference
  policy : SourceDataPolicy
}

///|
struct SourceDataPolicies {
  references : CatalogReferences
  entries : Array[SourceDataPolicy]
  by_cid : Map[String, SourceDataPolicy]
  views : Map[Int32, SourceViewPolicy]
  work : Int32
}

///|
priv struct DataPolicyReader {
  mut work : Int32
}

///|
/// Validates every data_policy body, retaining output-role ownership. This is
/// neither effective Host policy nor publisher/egress authorization.
pub fn check_source_data_policies(
  references : CatalogReferences,
  limits : DataPolicyLimits,
) -> Result[SourceDataPolicies, DataPolicyIssue] {
  if limits.max_work < 0 || limits.max_policies < 0 {
    return Err(InvalidLimits)
  }
  read_source_data_policies(references, limits, { work: 0, })
}

///|
/// Actual charges from the original policy reader, not another traversal or
/// effective Host/egress authorization. Unused policy bodies remain checked.
pub fn observe_source_data_policies(
  references : CatalogReferences,
  limits : DataPolicyLimits,
) -> (Result[SourceDataPolicies, DataPolicyIssue], Int32) {
  if limits.max_work < 0 || limits.max_policies < 0 {
    return (Err(InvalidLimits), 0)
  }
  let reader = DataPolicyReader::{ work: 0, }
  let result = read_source_data_policies(references, limits, reader)
  (result, reader.work)
}

///|
fn read_source_data_policies(
  references : CatalogReferences,
  limits : DataPolicyLimits,
  reader : DataPolicyReader,
) -> Result[SourceDataPolicies, DataPolicyIssue] {
  let registry = references.contents.registry
  let entries = []
  let by_cid : Map[String, SourceDataPolicy] = Map([])
  let views : Map[Int32, SourceViewPolicy] = Map([])
  for i in 0..<registry.entries.length() {
    if reader.work >= limits.max_work {
      return Err(WorkLimit)
    }
    reader.work += 1
    let envelope = registry.entries[i]
    if envelope.kind != "data_policy" {
      continue
    }
    if entries.length() >= limits.max_policies {
      return Err(PolicyLimit)
    }
    let root = envelope.body
    if @decode.object_length(root) != Some(3) {
      return Err(InvalidPolicy(i))
    }
    // Charge before constructing the object's lookup map.
    for j in 0..<3 {
      let (key, value) = @decode.field_at(root, j).unwrap()
      if key.length() > limits.max_work - reader.work {
        return Err(WorkLimit)
      }
      reader.work += key.length()
      let text = match @decode.text(value) {
        Ok(v) => v
        Err(_) => return Err(InvalidPolicy(i))
      }
      if text.length() > limits.max_work - reader.work {
        return Err(WorkLimit)
      }
      reader.work += text.length()
    }
    let object = @decode.open_object(root).unwrap()
    let values = Some(
      (
        string(object, "version"),
        string(object, "source_ref"),
        string(object, "classification"),
      ),
    ) catch {
      _ => None
    }
    guard values is Some((version, source_ref, name)) else {
      return Err(InvalidPolicy(i))
    }
    if version != "actql-source-data-policy/0.1" || source_ref == "" {
      return Err(InvalidPolicy(i))
    }
    guard data_classification_from_name(name) is Some(classification) else {
      return Err(InvalidPolicy(i))
    }
    let policy = { envelope, source_ref, classification, }
    by_cid[envelope.cid] = policy
    entries.push(policy)
  }
  for reference in references.references {
    if reader.work >= limits.max_work {
      return Err(WorkLimit)
    }
    reader.work += 1
    if reference.contract.kind != "data_policy" {
      continue
    }
    // The generated role table admits data_policy only at SourceView.output.
    let policy = by_cid[reference.contract.cid]
    views[member_index(reference.item)] = { reference, policy, }
  }
  Ok({ references, entries, by_cid, views, work: reader.work, })
}

///|
pub fn data_policy_references(v : SourceDataPolicies) -> CatalogReferences {
  v.references
}

///|
pub fn data_policy_usage(v : SourceDataPolicies) -> (Int32, Int32) {
  (v.work, v.entries.length())
}

///|
pub fn data_policy_at(v : SourceDataPolicies, i : Int32) -> SourceDataPolicy? {
  v.entries.get(i)
}

///|
pub fn data_policy_envelope(v : SourceDataPolicy) -> ContractEnvelope {
  v.envelope
}

///|
pub fn data_policy_source(v : SourceDataPolicy) -> String {
  v.source_ref
}

///|
pub fn data_classification(v : SourceDataPolicy) -> DataClassification {
  v.classification
}

///|
pub fn source_view_policy(
  v : SourceDataPolicies,
  item : Member,
) -> SourceViewPolicy? {
  if member_section(item) != SourceViews ||
    !physical_equal(
      member_environment(item),
      v.references.contents.registry.environment,
    ) {
    return None
  }
  v.views.get(member_index(item))
}

///|
pub fn source_view_policy_reference(v : SourceViewPolicy) -> CatalogReference {
  v.reference
}

///|
pub fn source_view_data_policy(v : SourceViewPolicy) -> SourceDataPolicy {
  v.policy
}
