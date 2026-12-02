import {installNodeValuesPlanFirstWrite, installNodeValuesPublicationBinding}
  from './client-values-first-write.mjs';
import {bindNodeValuesDispatch, installNodeValuesDispatchReservation, installNodeValuesPhysicalClaim}
  from './client-values-dispatch-reservation.mjs';
import type {NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import {sourceFreePlanExecutionOwner, type sourceFreeValuesPlan} from './local-source-free-plan.mjs';
import type {NodeValuesSubmissionOriginal} from './client-submission.mjs';
import type {installNodeClientDispatchOwner} from './client-dispatch-owner.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {openLocalPublicationStore} from '../store-local/publication-store.mjs';

type Journal = ReturnType<typeof openNodeValuesJournal>;
type Start = ReturnType<typeof installNodeClientDispatchOwner>['start'];
type Submission = Parameters<Start>[0];
type Reference = Parameters<Start>[2]['ref'];
type DispatchDefinition = NonNullable<Parameters<Start>[2]['runDefinition']>;
type Plan = ReturnType<typeof sourceFreeValuesPlan>;
type AuthorizeStart = Parameters<Parameters<ReturnType<typeof installNodeValuesDispatchReservation>>[0]['authorizeRunStart']>[0];
type StopFacts = Parameters<typeof bindNodeValuesDispatch>[3];
type BoundPlan = Readonly<{plan: Plan; requested: object; compilation: object; managedRun: object}>;
type InstalledPolicy = NonNullable<Parameters<typeof sourceFreeValuesPlan>[0]['installedValuesPolicy']>;
type PublisherSelection =
  | Readonly<{publisher: Pick<Awaited<ReturnType<typeof openLocalPublicationStore>>, 'confirmCommittedIndex'>;
      observePublication?: undefined}>
  | Readonly<{publisher: object; observePublication(ref: Reference): boolean | Promise<boolean>}>;

type Installation = Readonly<{
  journal: Journal;
  moon: unknown;
  control: Parameters<typeof installNodeValuesPlanFirstWrite>[2];
  publicationOwner: object;
  namespaceId: string;
  now(): string;
  prepare(submission: Submission, installedPolicy: InstalledPolicy): BoundPlan;
  authorizeStart(submission: Submission, run: AuthorizeStart): unknown;
  stopFacts(ref: Reference, failureObserved: boolean): ReturnType<StopFacts>;
  start: Start;
  settle?(submission: Submission, stop: NodeValuesSettledStop): Promise<void>;
}> & PublisherSelection;

const isDispatchDefinition = (definition: Plan['runDefinition']): definition is DispatchDefinition =>
  'name' in definition && definition.name === 'run_definition';

const unavailable = () => Object.assign(new Error('ClientNodeValuesSubmissionOriginalUnavailable'),
  {code: 'ClientNodeValuesSubmissionOriginalUnavailable'});

// The submission service has already authenticated and stored Preparing on
// this Journal. Use its retained Request and the installed compiler's exact
// Plan for the first write. The existing dispatch owner remains asynchronous.
export function installOrdinaryValuesRunSubmission(original: Installation) {
  const {journal, moon, control, publisher, publicationOwner, namespaceId,
    now, prepare, authorizeStart, stopFacts, start} = original;
  const firstWrite = installNodeValuesPlanFirstWrite(moon, journal, control);
  const reserve = installNodeValuesDispatchReservation(moon, journal.store);
  const claim = original.observePublication === undefined
    ? installNodeValuesPhysicalClaim(moon, journal.store, publicationOwner, original.publisher)
    : installNodeValuesPhysicalClaim(moon, journal.store, publicationOwner, publisher, original.observePublication);
  const selectPublicationBinding = installNodeValuesPublicationBinding(moon, publisher, namespaceId);

  return (submission: Submission, prepared: NodeValuesSubmissionOriginal) => {
    if (prepared.request !== submission || prepared.journal !== journal || prepared.namespaceId !== namespaceId ||
        prepared.current() !== true) throw unavailable();
    const {plan, requested, compilation, managedRun} = journal.withPublisherInstallation(moon, (_, policy) => {
      if (policy === undefined || prepared.authorityScopeCid !== policy.authorityScopeCid) throw unavailable();
      return prepare(submission, policy);
    });
    const definition = plan.runDefinition;
    if (!isDispatchDefinition(definition) ||
        sourceFreePlanExecutionOwner(plan)?.program !== submission.preparedProgram ||
        prepared.current() !== true) throw unavailable();
    const {referenceWire, intent, authorityScopeCid, observedAt, maxRecords,
      current, fundBody, fundSubmission, fundRun, fundEncode} = prepared;
    const ref = Object.freeze({namespaceId, authorityScopeCid, runDefinitionCid: definition.identity});
    const accepted = firstWrite(plan, {
      request: requested, compilation, intent, referenceWire, scope: authorityScopeCid,
      submissionObservedAt: observedAt, maxRecords, current,
      selectPublicationBinding, fundBody, fundDecode: fundRun, fundConstruction: fundEncode,
    });
    const valuesDispatch = bindNodeValuesDispatch(reserve, claim, {
      accepted, requested, referenceWire, ref, current, selectPublicationBinding, fundBody, fundSubmission,
      fundDecode: fundRun, fundEncode,
      authorizeRunStart: selected => authorizeStart(submission, selected),
      ...(original.settle === undefined ? {} : {
        settle: (stop: NodeValuesSettledStop) => original.settle!(submission, stop),
      }),
    }, failureObserved => stopFacts(ref, failureObserved));
    void start(submission, requested, {ref, runDefinition: definition},
      {plan, managedRun, valuesDispatch});
    return Object.freeze({ref, durability: 'durable' as const, revision: 0});
  };
}
