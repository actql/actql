import type {remoteSiteControl} from '../host-common/remote-site-control.mjs';

type Control = ReturnType<typeof remoteSiteControl>;
type Stored = Readonly<{
  execution_evidence_json?: unknown;
  execution_evidence_cid?: unknown;
  managed_output_subject_json?: unknown;
  managed_output_subject_cid?: unknown;
  managed_output_measurement_json?: unknown;
  managed_output_measurement_cid?: unknown;
}>;

// The listener and SQLite impose their physical byte windows. The linked
// protocol owner admits each original against its CID and dispatch.
function borrow(body: unknown, cid: unknown, limit: number | undefined, code: string,
    admit: (wire: string, identity: string) => unknown) {
  if (typeof body !== 'string' || !body || typeof cid !== 'string' || !cid ||
      (limit !== undefined && (!Number.isSafeInteger(limit) || limit <= 0 || Buffer.byteLength(body) > limit))) {
    throw Object.assign(new Error(code), {code});
  }
  try { return admit(body, cid); }
  catch (cause) { throw Object.assign(new Error(code, {cause}), {code}); }
}

export function admitRemoteDispatchJson(control: Pick<Control, 'admitJson'>, body: unknown,
    cid: unknown, limit: number) {
  return borrow(body, cid, limit, 'InvalidRemoteDispatchWire', (wire, identity) =>
    control.admitJson(wire, identity));
}

export function admitStoredEvidence(control: Control, row: Stored, dispatch: unknown, limit?: number) {
  if (dispatch === undefined) throw Object.assign(new Error('InvalidRemoteExecutionEvidenceWire'),
    {code: 'InvalidRemoteExecutionEvidenceWire'});
  const evidence = borrow(row.execution_evidence_json, row.execution_evidence_cid, limit,
    'InvalidRemoteExecutionEvidenceWire', (wire, cid) => control.admitExecutionEvidenceJson(wire, cid, dispatch));
  const subject = borrow(row.managed_output_subject_json, row.managed_output_subject_cid, limit,
    'InvalidRemoteManagedOutputSubjectWire', (wire, cid) => control.admitManagedOutputSubjectJson(wire, cid, dispatch));
  const measurement = borrow(row.managed_output_measurement_json, row.managed_output_measurement_cid, limit,
    'InvalidRemoteManagedOutputMeasurementWire', (wire, cid) => control.admitManagedOutputMeasurementJson(wire, cid));
  return {evidence, subject, measurement};
}
