///|
#derive(Eq, Debug)
pub(all) enum ProgramClosureIssue {
  InvalidProgramLimits
  ProgramBudgetExceeded
  ForeignProgramProof(Int32)
  DuplicateProgramProof(Int32)
  MissingProgramProof(Int32)
  MissingProgramInput(Int32, String)
  ProgramOperandMismatch(Int32)
  CyclicProgramInputs
}

///|
/// Proof bodies and arithmetic claims with all Program input edges resolved.
/// External sources and semantic law application are still unvalidated.
struct ProgramClaims {
  claims : ArithmeticClaims
  mixed : MixedClaims?
  proofs : Array[ProgramProofClaim?]
  references : Int32
}

///|
fn proof_operands_match(proof : ProgramProofClaim) -> Bool {
  let inputs = proof.inputs
  match proof.witness.derivation {
    // Source proofs may depend on other witnesses without encoding arithmetic.
    SourceValue => true
    EnforcedCeiling(_) => false
    Preserve(id) | Multiply(id, _) | Clamp(Some(id), _) =>
      inputs.length() == 1 && inputs[0] == id
    Clamp(None, _) => inputs.is_empty()
    Add(left, right) =>
      inputs.length() == 2 &&
      (if left <= right {
        inputs[0] == left && inputs[1] == right
      } else {
        inputs[0] == right && inputs[1] == left
      })
    Minimum(ids) => {
      // The proof preserves repeated occurrences; min's wire operands are a set.
      let mut next = 0
      let mut previous = ""
      for id in inputs {
        if id != previous {
          if next >= ids.length() || ids[next] != id {
            return false
          }
          next = next + 1
          previous = id
        }
      }
      next == ids.length()
    }
  }
}

///|
/// Link every Program proof to this arithmetic collection, including unused
/// claims. max_witnesses counts claims plus proof bodies; max_references counts
/// the arithmetic collection's charged references plus proof input occurrences.
pub fn check_program_claims(
  claims : ArithmeticClaims,
  proofs : Array[ProgramProofClaim],
  limits : ClosureLimits,
) -> Result[ProgramClaims, ProgramClosureIssue] {
  program_claims(claims, proofs, limits, None)
}

///|
/// Check Program proof inputs together with every mixed witness/limit edge.
/// Enforced claims retain the validated limit instead of a fictitious proof body.
pub fn check_mixed_program_claims(
  mixed : MixedClaims,
  proofs : Array[ProgramProofClaim],
  limits : ClosureLimits,
) -> Result[ProgramClaims, ProgramClosureIssue] {
  program_claims(mixed.arithmetic, proofs, limits, Some(mixed))
}

///|
fn program_claims(
  claims : ArithmeticClaims,
  proofs : Array[ProgramProofClaim],
  limits : ClosureLimits,
  mixed : MixedClaims?,
) -> Result[ProgramClaims, ProgramClosureIssue] {
  if limits.max_witnesses < 0 || limits.max_references < 0 {
    return Err(InvalidProgramLimits)
  }
  let n = claims.witnesses.length()
  let extra = match mixed {
    Some(v) => v.limits.length()
    None => 0
  }
  if n > limits.max_witnesses ||
    extra > limits.max_witnesses - n ||
    proofs.length() > limits.max_witnesses - n - extra {
    return Err(ProgramBudgetExceeded)
  }
  let mut references = match mixed {
    Some(v) => v.references
    None => claims.references
  }
  if references > limits.max_references {
    return Err(ProgramBudgetExceeded)
  }
  for proof in proofs {
    if proof.inputs.length() > limits.max_references - references {
      return Err(ProgramBudgetExceeded)
    }
    references = references + proof.inputs.length()
  }
  let indexed : Array[ProgramProofClaim?] = Array::make(n, None)
  for i, proof in proofs {
    guard claim_index(claims, proof.witness.cid) is Some(index) else {
      return Err(ForeignProgramProof(i))
    }
    if indexed[index] is Some(_) {
      return Err(DuplicateProgramProof(i))
    }
    indexed[index] = Some(proof)
  }
  let successors : Array[Array[Int32]] = Array::makei(n + extra, _ => [])
  let indegrees = Array::make(n + extra, 0)
  for i, witness in claims.witnesses {
    let preflight = match mixed {
      Some(v) => v.bound[i]
      None => None
    }
    if preflight is Some(j) {
      if indexed[i] is Some(_) {
        return Err(ProgramOperandMismatch(i))
      }
      successors[n + j].push(i)
      indegrees[i] += 1
      continue
    }
    if witness.source is Program(_, _) {
      guard indexed[i] is Some(proof) else {
        return Err(MissingProgramProof(i))
      }
      if !proof_operands_match(proof) {
        return Err(ProgramOperandMismatch(i))
      }
      for id in proof.inputs {
        guard claim_index(claims, id) is Some(input) else {
          return Err(MissingProgramInput(i, id))
        }
        successors[input].push(i)
        indegrees[i] = indegrees[i] + 1
      }
    } else {
      // Non-Program arithmetic dependencies still participate in the union
      // graph. Their external source validation belongs to its own owner.
      let operands : Array[String] = match witness.derivation {
        SourceValue | Clamp(None, _) => []
        Preserve(id) | Multiply(id, _) | Clamp(Some(id), _) => [id]
        Add(a, b) => [a, b]
        Minimum(ids) => ids
        EnforcedCeiling(id) => [id]
      }
      for id in operands {
        guard claim_index(claims, id) is Some(input) else {
          return Err(MissingProgramInput(i, id))
        }
        successors[input].push(i)
        indegrees[i] = indegrees[i] + 1
      }
    }
  }
  if mixed is Some(mixed) {
    for j, limit in mixed.limits {
      for k in 0..<@arithmetic.minimum_candidate_count(limit.minimum) {
        let input = @arithmetic.minimum_candidate_at(limit.minimum, k).unwrap().node
        successors[input].push(n + j)
        indegrees[n + j] += 1
      }
    }
  }
  if !program_inputs_acyclic(successors, indegrees) {
    return Err(CyclicProgramInputs)
  }
  Ok({ claims, mixed, proofs: indexed, references, })
}

///|
fn program_inputs_acyclic(
  successors : Array[Array[Int32]],
  indegrees : Array[Int32],
) -> Bool {
  let ready : Array[Int32] = []
  for i, degree in indegrees {
    if degree == 0 {
      ready.push(i)
    }
  }
  let mut head = 0
  while head < ready.length() {
    let i = ready[head]
    head = head + 1
    for dependent in successors[i] {
      indegrees[dependent] = indegrees[dependent] - 1
      if indegrees[dependent] == 0 {
        ready.push(dependent)
      }
    }
  }
  head == indegrees.length()
}

///|
pub fn program_claim_arithmetic(claims : ProgramClaims) -> ArithmeticClaims {
  claims.claims
}

///|
pub fn program_claim_mixed(claims : ProgramClaims) -> MixedClaims? {
  claims.mixed
}

///|
/// Indexed in arithmetic claim order, not the supplied proof-array order.
pub fn program_claim_proof_at(
  claims : ProgramClaims,
  index : Int32,
) -> ProgramProofClaim? {
  match claims.proofs.get(index) {
    Some(proof) => proof
    None => None
  }
}

///|
pub fn program_claim_reference_count(claims : ProgramClaims) -> Int32 {
  claims.references
}
