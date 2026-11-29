import { distinctMutations } from './distinct-mutations.mjs';
import {sites, type MutationVariant} from './sites.mjs';
import { connectionAnchor, connectionMismatch, orderAnchor, orderMismatch } from './mismatch.mjs';
import { renameMutations } from './rename-mutations.mjs';
type ConnectionVariant = MutationVariant<ReturnType<typeof connectionAnchor>, Parameters<typeof connectionMismatch>[1]>;
type OrderVariant = MutationVariant<NonNullable<ReturnType<typeof orderAnchor>>, Parameters<typeof orderMismatch>[1]>;
type Variant = ConnectionVariant | OrderVariant | (typeof renameMutations)[number] | (typeof distinctMutations)[number];

const handoff: ConnectionVariant = {
  ...sites[0], eligible: c => c.steps.length >= 2, anchor: connectionAnchor, preserves: connectionMismatch,
};
const order: OrderVariant = {
  ...sites[1], eligible: () => true, anchor: orderAnchor, preserves: orderMismatch,
};
export const variants: Variant[] = [handoff, order, ...renameMutations, ...distinctMutations];
