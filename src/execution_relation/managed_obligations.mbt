///|
/// Logical identity domains retain their existing canonical preimages. These
/// tags select a requirement; they do not define or calculate a CID.
#derive(Eq, Debug)
pub(all) enum ManagedIdentityDomain {
  LogicalRow
  OrderedRows
  LogicalRelation
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedIdentitySubject {
  ReceivedValidationRows
  ReceivedNativeRows
  AcquisitionOutput
  TaskOutput
  NamedResult
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedIdentityDeadline {
  BeforeCidOperation
  BeforePublication
  BeforeDiscard
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedPublicationRequirement {
  ManagedUse
  LogicalContentAddressed
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedConsumerRequirement {
  MaterialBinding
  LogicalContentIdentity
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedIdentityNeed {
  UnestablishedRetained
  EstablishedBy(ManagedIdentityDeadline)
}

///|
/// Runtime status of one logical identity domain. Source availability is
/// independent of whether the identity has already been established.
#derive(Eq, Debug)
pub(all) enum ManagedIdentityStatus {
  UnestablishedSourceRetained
  UnestablishedSourceUnavailable
  EstablishedSourceRetained(String, String)
  EstablishedSourceUnavailable(String, String)
}

///|
pub(all) struct ManagedIdentityRequirement {
  domain : ManagedIdentityDomain
  subject : ManagedIdentitySubject
  occurrence : ManagedResultOccurrence?
  need : ManagedIdentityNeed
}

///|
struct ManagedObligations {
  owner : @lower.BoundPrepared
  identities : Array[ManagedIdentityRequirement]
  publication : ManagedPublicationRequirement
  consumer : ManagedConsumerRequirement
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedObligationIssue {
  InvalidLimits
  DuplicateIdentity(ManagedIdentityDomain, ManagedIdentitySubject)
  InvalidResultOccurrence
  MissingRequiredIdentity
}

///|
fn managed_result_occurrence_equal(
  left : ManagedResultOccurrence?,
  right : ManagedResultOccurrence?,
) -> Bool {
  match (left, right) {
    (None, None) => true
    (Some(a), Some(b)) => physical_equal(a.identity, b.identity)
    _ => false
  }
}

///|
fn managed_identity_requirement_equal(
  left : ManagedIdentityRequirement,
  right : ManagedIdentityRequirement,
) -> Bool {
  left.domain == right.domain &&
  left.subject == right.subject &&
  managed_result_occurrence_equal(left.occurrence, right.occurrence) &&
  left.need == right.need
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedIdentityEstablishmentIssue {
  UnknownIdentity
  InvalidIdentity
  SourceUnavailable
  IssuerUnavailable
  UnverifiedIdentity
  ConflictingIdentity
}

///|
#derive(Eq, Debug)
pub(all) enum ManagedIdentityIssuanceIssue {
  InvalidCapability
  ForeignAttempt
  ForeignRequirement
  ForeignMaterial
}

///|
/// Host-owned derivation result. The caller supplies requirements already
/// derived from checked semantics, consumers, publication, and Host policy;
/// connector candidate code may inspect but never weaken this value.
pub fn prepare_managed_obligations(
  owner : @lower.BoundPrepared,
  identities : Array[ManagedIdentityRequirement],
  publication : ManagedPublicationRequirement,
  consumer : ManagedConsumerRequirement,
  max_entries : Int32,
) -> Result[ManagedObligations, ManagedObligationIssue] {
  if max_entries < 0 || identities.length() > max_entries {
    return Err(InvalidLimits)
  }
  for index, identity in identities {
    match (identity.subject, identity.occurrence) {
      (NamedResult, Some(occurrence)) =>
        if !physical_equal(occurrence.owner, owner) {
          return Err(InvalidResultOccurrence)
        }
      (NamedResult, None) | (_, Some(_)) => return Err(InvalidResultOccurrence)
      _ => ()
    }
    for prior in 0..<index {
      if identities[prior].domain == identity.domain &&
        identities[prior].subject == identity.subject &&
        managed_result_occurrence_equal(
          identities[prior].occurrence,
          identity.occurrence,
        ) {
        return Err(DuplicateIdentity(identity.domain, identity.subject))
      }
    }
  }
  let required = identities.any(identity => identity.need is EstablishedBy(_))
  if (
      publication == LogicalContentAddressed ||
      consumer == LogicalContentIdentity
    ) &&
    !required {
    return Err(MissingRequiredIdentity)
  }
  Ok({ owner, identities: identities.copy(), publication, consumer, })
}

///|
/// Installed process-managed completion retains the exact task output source;
/// it does not silently request or establish a logical content identity.
pub fn process_managed_obligations(
  owner : @lower.BoundPrepared,
) -> ManagedObligations {
  prepare_managed_obligations(
    owner,
    [
      {
        domain: OrderedRows,
        subject: TaskOutput,
        occurrence: None,
        need: UnestablishedRetained,
      },
    ],
    ManagedUse,
    MaterialBinding,
    1,
  ).unwrap()
}

///|
/// Default process-managed obligations for a non-Relation Carrier. Carrier
/// laws remain mandatory, but no row-content identity is manufactured.
pub fn process_carrier_managed_obligations(
  owner : @lower.BoundPrepared,
) -> ManagedObligations {
  prepare_managed_obligations(owner, [], ManagedUse, MaterialBinding, 0).unwrap()
}

///|
pub fn managed_obligations_owner(
  obligations : ManagedObligations,
) -> @lower.BoundPrepared {
  obligations.owner
}

///|
pub fn managed_obligations_identities(
  obligations : ManagedObligations,
) -> Array[ManagedIdentityRequirement] {
  obligations.identities.copy()
}

///|
pub fn managed_obligations_require_logical_identity(
  obligations : ManagedObligations,
) -> Bool {
  obligations.publication == LogicalContentAddressed ||
  obligations.consumer == LogicalContentIdentity ||
  obligations.identities.any(identity => identity.need is EstablishedBy(_))
}

///|
pub fn managed_obligations_retain_source(
  obligations : ManagedObligations,
) -> Bool {
  obligations.identities.any(identity => {
    identity.need is UnestablishedRetained ||
    identity.need is EstablishedBy(BeforeDiscard)
  })
}

///|
/// Canonical preimage for the existing Dispatch obligations CID. The Run
/// and checked task are bound separately by the Dispatch. Result names here
/// are the checked occurrences within that task, never process-local tokens.
pub fn managed_obligations_cid(
  obligations : ManagedObligations,
) -> Result[String, ManagedObligationIssue] {
  let identities = obligations.identities.map(identity => {
    let domain = match identity.domain {
      LogicalRow => "logical_row"
      OrderedRows => "ordered_rows"
      LogicalRelation => "logical_relation"
    }
    let subject = match identity.subject {
      ReceivedValidationRows => "received_validation_rows"
      ReceivedNativeRows => "received_native_rows"
      AcquisitionOutput => "acquisition_output"
      TaskOutput => "task_output"
      NamedResult => "named_result"
    }
    let need = match identity.need {
      UnestablishedRetained => "unestablished_retained"
      EstablishedBy(BeforeCidOperation) => "before_cid_operation"
      EstablishedBy(BeforePublication) => "before_publication"
      EstablishedBy(BeforeDiscard) => "before_discard"
    }
    let occurrence = identity.occurrence
      .map(managed_result_occurrence_name)
      .unwrap_or("")
    domain + ":" + subject + ":" + need + ":" + occurrence
  })
  identities.sort_by((left, right) => left.lexical_compare(right))
  let context = match obligations.publication {
    ManagedUse => "managed_use"
    LogicalContentAddressed => "logical_content_addressed"
  }
  let consumer = match obligations.consumer {
    MaterialBinding => "material_binding"
    LogicalContentIdentity => "logical_content_identity"
  }
  let body = StringBuilder()
  body.write_string(
    "actql-remote-task-obligations/0.1:" + context + ":" + consumer + ":",
  )
  for identity in identities {
    body.write_string(@utf8.encode(identity).length().to_string())
    body.write_string(":")
    body.write_string(identity)
  }
  @sha.text_hex(body.to_string())
  .map(digest => "sha256:" + digest)
  .map_err(_ => InvalidLimits)
}
