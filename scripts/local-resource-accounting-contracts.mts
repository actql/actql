import type {AccountingSources} from './local-resource-accounting-sources.mjs';

export type EvidenceFixture = {
  path?: string;
  fixture?: string;
  case_id?: string;
  case?: string;
  role?: string;
  suite?: string;
  targets?: string[];
  facets?: string[];
};
type Profile = Record<string, unknown> & {
  phase_inventory?: Record<string, string>;
  sources?: string[];
  evidence?: EvidenceFixture[];
};
type RouteBinding = {inventory: string; family?: string; profile: string; operations?: string[]};
type AssuranceClaim = {family: string; operation: string; path: string};
export type ResourceAuditManifest = {
  version?: string;
  inventories?: {rela?: string; families?: string};
  production_routes?: string;
  required_facets?: string[];
  required_phases?: string[];
  profiles?: Record<string, Profile>;
  bindings?: RouteBinding[];
  assured_production_paths?: AssuranceClaim[];
};

export type RelationInventory = {
  operations: {operation: string; variant_scope?: string[]; layers?: {performance?: string};
    evidence?: {performance?: unknown[]}}[];
};
export type FamilyInventory = {
  current_graph_profile?: {classification?: Record<string, string>; contract?: string};
  operations: {family: string; operation: string; status: string; output?: string; completed_layers?: string[]}[];
};

export type EntrypointName = 'entrypoint' | 'ordinary_entrypoint' | 'selected_entrypoint' |
  'external_input_entrypoint' | 'same_stage_entrypoint' | 'zero_input_entrypoint' |
  'global_count_entrypoint' | 'relation_entrypoint' | 'view_entrypoint';
export type Entrypoint = {path?: string; symbol?: string; marker?: string};
type Dispatch = Entrypoint & {path: string; marker: string};
type LifecycleProofs = {exact_limit?: string; one_short_limit?: string; in_flight_cancel?: string; cleanup?: string};
export type LifecycleAssurance = LifecycleProofs & {variants?: Record<string, LifecycleProofs>};
type LimitProofs = {exact_limit?: string; one_short_limit?: string};
export type ResourceProofs = {work?: LimitProofs; workspace?: LimitProofs};
type ResourceAssurance = ResourceProofs & {variants?: Record<string, ResourceProofs>};
type SharedResourceRule = {caller?: string; shared_entrypoint?: string; shared_symbol?: string; roles?: string[];
  reason?: string};
export type ResourceRoute = Partial<Record<EntrypointName, Entrypoint>> & {
  inventory: string;
  family: string;
  operation: string;
  profile: string;
  dispatch?: Dispatch;
  additional_dispatch?: Dispatch;
  view_dispatch?: Dispatch;
  boundary_tests?: EvidenceFixture[];
  environment_tests?: EvidenceFixture[];
  path_assurance?: Record<string, LifecycleAssurance>;
  resource_assurance?: Record<string, ResourceAssurance>;
  shared_resource_rule?: Record<string, SharedResourceRule>;
  shared_proof_reuse?: {role: string; paths?: string[]; reason?: string}[];
  boundary_assurance?: unknown;
  selected_boundary_assurance?: unknown;
  selected_variant_assurance?: unknown;
};
type MixedProductionPath = {id: string; carrier: string; operations: string[]; standalone_prefix_provider?: boolean;
  standard_host?: EvidenceFixture; in_flight_cancel?: EvidenceFixture; selected_in_flight_cancel?: EvidenceFixture};
export type ProductionRouteInventory = {
  version?: string;
  routes?: ResourceRoute[];
  mixed_paths?: MixedProductionPath[];
  refusal_boundary?: EvidenceFixture;
};
export type ResourceAccountingInputs = {
  root: string;
  manifest: ResourceAuditManifest;
  routes?: ProductionRouteInventory;
  sources: AccountingSources;
  requireBoundaryComplete?: boolean;
  checkSummary?: boolean;
  writeSummary?: boolean;
  gapsText?: string;
};
