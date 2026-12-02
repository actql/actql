import { distinctMutations } from './distinct-mutations.mjs';
import { sites, type MutationVariant } from './sites.mjs';
import { connectionAnchor, connectionMismatch, orderAnchor, orderMismatch } from './mismatch.mjs';
import { renameMutations } from './rename-mutations.mjs';
type ConnectionVariant = MutationVariant<ReturnType<typeof connectionAnchor>, Parameters<typeof connectionMismatch>[1]>;
type OrderVariant = MutationVariant<NonNullable<ReturnType<typeof orderAnchor>>, Parameters<typeof orderMismatch>[1]>;
type Variant = ConnectionVariant | OrderVariant | (typeof renameMutations)[number] | (typeof distinctMutations)[number];

export const variants: [ConnectionVariant, OrderVariant, ...Variant[]] = [
  { ...sites[0], eligible: c => c.steps.length >= 2, anchor: c => connectionAnchor(c), preserves: connectionMismatch },
  { ...sites[1], eligible: () => true, anchor: orderAnchor, preserves: orderMismatch },
  ...renameMutations,
  ...distinctMutations,
];
