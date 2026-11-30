// Full-catalog proof data with real immutable Git input identities. These
// supplied observations are model fixtures, not API/physical execution facts.
// @ts-expect-error TS7016: The session input encoder is maintained in JavaScript.
import {encode} from '../bounded-session/action-inputs.mjs';
// @ts-expect-error TS7016: The signed Git input reader is maintained in JavaScript.
import {gitTree, hash, actionInputs} from './inputs.mjs';
// @ts-expect-error TS7016: The action catalog admission is maintained in JavaScript.
import {catalogPath, validateCatalog} from './actions.mjs';
// @ts-expect-error TS7016: The authenticated receipt projection is maintained in JavaScript.
import {leanRecords} from './applications.mjs';

type ActionIdentity = Readonly<{
  action: string;
  kind: string;
  target: string;
  scope: string;
  premises: string;
  inputs: string;
}>;
type Requirement = ActionIdentity & Readonly<{candidate: string; minimumUnits: number}>;
type Application = ActionIdentity & Readonly<{
  origin: string;
  units: number;
  authenticated: boolean;
  successful: boolean;
  reused: boolean;
  closed: boolean;
  mainOrigin: boolean;
}>;

export const planRevision = 'a3f551fd1f02cbb86aef45710311962df47bcd90';

export function completeCheckerFixture(root: string) {
  const tree = gitTree(root, planRevision);
  const catalog = validateCatalog(JSON.parse(tree.read(catalogPath).toString('utf8')));
  const context = {candidateRevision: planRevision};
  const runtime = {profile: 'checker-model-fixture', unresolved: ['no runtime acceptance supplied']};
  const required: Requirement[] = [], applications: Application[] = [];
  for (const action of catalog.actions) {
    const inputs = actionInputs({tree, revision: planRevision, action, runtime});
    const receipt = {action, inputs, origin: {testedRevision: planRevision, event: 'workflow_dispatch', branch: 'main'},
      execution: {units: action.minimumUnits}};
    const records = leanRecords(action, inputs, {receipt}, context, 'fresh');
    required.push(records.required); applications.push(records.application);
  }
  return {required, applications, sourceRevision: planRevision,
    dataDigest: hash(encode({required, applications})), catalogDigest: hash(encode(catalog))};
}
