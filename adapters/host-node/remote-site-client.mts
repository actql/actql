import type {remoteSiteControl} from '../host-common/remote-site-control.mjs';

type SiteControl = ReturnType<typeof remoteSiteControl>;
type ResponseProjectionControl = Pick<SiteControl,
  'identity' | 'responseProjection' | 'responseEvidence' | 'responseSubject' |
  'responseMeasurement' | 'evidenceIdentity' | 'evidenceJson' |
  'managedOutputMeasurementIdentity' | 'managedOutputMeasurementJson' |
  'managedOutputSubjectIdentity' | 'managedOutputSubjectJson'>;
export function projectRemoteDispatchResponse(
  control: ResponseProjectionControl,
  dispatch: Parameters<ResponseProjectionControl['identity']>[0],
  admitted: Parameters<ResponseProjectionControl['responseProjection']>[0],
  {statusReply = false} = {},
) {
  const projection = control.responseProjection(admitted);
  const evidence = control.responseEvidence(admitted);
  const subject = control.responseSubject(admitted);
  const measurement = control.responseMeasurement(admitted);
  return Object.freeze({
    dispatchRequestCid: control.identity(dispatch),
    revision: projection[0],
    state: Object.freeze(projection.slice(1)),
    ...(statusReply ? {
      evidence,
      evidenceCid: evidence === undefined
        ? undefined
        : control.evidenceIdentity(evidence),
      evidenceWire: evidence === undefined
        ? undefined
        : control.evidenceJson(evidence),
      measurement,
      measurementCid: measurement === undefined
        ? undefined
        : control.managedOutputMeasurementIdentity(measurement),
      measurementWire: measurement === undefined
        ? undefined
        : control.managedOutputMeasurementJson(measurement),
      subject,
      subjectCid: subject === undefined
        ? undefined
        : control.managedOutputSubjectIdentity(subject),
      subjectWire: subject === undefined
        ? undefined
        : control.managedOutputSubjectJson(subject),
    } : {}),
  });
}
