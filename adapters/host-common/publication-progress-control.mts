import {publicationAction} from './publication-action.mjs';
import type {SynchronousRuntimeData} from './runtime-result.mjs';

type CommonObject = Extract<SynchronousRuntimeData, object>;

// Common retains the publication decisions and the opaque Result progress.
type CommonPublicationProgressBindings = {
  strategyBeginResultAccessProgress(): CommonObject;
  strategyPublicationCleanupOwnerAction(
    currentIndex: number, ownerCount: number, statusChecked: boolean,
    pending: boolean, retryAvailable: boolean, retryAttempted: boolean,
  ): number;
  strategyRecordResultAccessGrant(progress: CommonObject, issued: boolean): boolean;
  strategyRecordResultAccessInitialAvailability(progress: CommonObject, available: boolean): boolean;
  strategyRecordResultAccessReadAdmission(progress: CommonObject, admitted: boolean): boolean;
  strategyRecordResultAccessRequestAuthorization(progress: CommonObject, authorized: boolean): boolean;
  strategyRecordResultAccessResolution(progress: CommonObject, resolved: boolean): boolean;
  strategyResultAccessProgressAction(progress: CommonObject): number;
};

export function publicationCleanupControl(moon: Pick<CommonPublicationProgressBindings,
  'strategyPublicationCleanupOwnerAction'>) {
  return {
    publicationCleanupOwnerAction(
      currentIndex: number,
      ownerCount: number,
      statusChecked: boolean,
      pending: boolean,
      retryAvailable: boolean,
      retryAttempted: boolean,
    ) {
      return publicationAction('cleanupOwner',
        moon.strategyPublicationCleanupOwnerAction(
          currentIndex,
          ownerCount,
          statusChecked,
          pending,
          retryAvailable,
          retryAttempted,
        ));
    },
  };
}

export function publicationProgressControl(
  moon: CommonPublicationProgressBindings, token: (contract: unknown) => unknown,
) {
  return {
    deliveryRecordOriginal: token,
    beginResultAccessProgress() {
      return moon.strategyBeginResultAccessProgress();
    },
    resultAccessProgressAction(progress: CommonObject) {
      return publicationAction('resultAccess',
        moon.strategyResultAccessProgressAction(progress));
    },
    recordResultAccessRequestAuthorization(progress: CommonObject, authorized: boolean) {
      if (!moon.strategyRecordResultAccessRequestAuthorization(
        progress, authorized,
      )) throw new TypeError('Invalid Result access progression');
    },
    recordResultAccessResolution(progress: CommonObject, resolved: boolean) {
      if (!moon.strategyRecordResultAccessResolution(progress, resolved)) {
        throw new TypeError('Invalid Result access progression');
      }
    },
    recordResultAccessInitialAvailability(progress: CommonObject, available: boolean) {
      if (!moon.strategyRecordResultAccessInitialAvailability(
        progress, available,
      )) throw new TypeError('Invalid Result access progression');
    },
    recordResultAccessReadAdmission(progress: CommonObject, admitted: boolean) {
      if (!moon.strategyRecordResultAccessReadAdmission(progress, admitted)) {
        throw new TypeError('Invalid Result access progression');
      }
    },
    recordResultAccessGrant(progress: CommonObject, issued: boolean) {
      if (!moon.strategyRecordResultAccessGrant(progress, issued)) {
        throw new TypeError('Invalid Result access progression');
      }
    },
    ...publicationCleanupControl(moon),
  };
}
