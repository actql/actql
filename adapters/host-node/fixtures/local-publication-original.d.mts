import type {openFundedClientPreparation} from '../funded-client-preparation.fixture.mjs';
import type {computePhysicalCapacity} from '../../connectors/duckdb/node/physical-capacity.mjs';

type Preparation = Awaited<ReturnType<typeof openFundedClientPreparation>>;
type FixtureMoon = Parameters<typeof openFundedClientPreparation>[0]['moon'];
type ManagedRun = ReturnType<Preparation['manager']['adoptCapturePreparation']>;
type Capture = Readonly<{acquisition: unknown; limits: Parameters<typeof computePhysicalCapacity>[0]}>;
type Adoption = Readonly<{
  moon: FixtureMoon; preparation: Preparation; prepared: object;
  request: object; identity: unknown; installedContracts: unknown; contracts: string[];
}>;

export function publicationOriginalFixture(moon: FixtureMoon, prepared: object, retainedOutput?: boolean):
  Readonly<{kind: 'preparation'; authoringContext: unknown; value: unknown}>;
export function adoptCapturedPublicationFixture(input: Adoption & Capture): ManagedRun;
export function adoptCapturedPublicationFixture(input: Adoption & {captures: readonly Capture[]}):
  Readonly<{run: ManagedRun; capacities: readonly unknown[];
    physical: readonly ReturnType<typeof computePhysicalCapacity>[]}>;
