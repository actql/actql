import * as runtime from '../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import type {OrdinaryModelMaterialsState} from '../ordinary-source-model-materials.mjs';

type RecoveryMaterialRuntime = Required<Pick<OrdinaryModelMaterialsState['context']['runtime'],
  'clientReserveNodeModelRecoveryMaterials' | 'clientRestoreNodeModelMaterialsOriginal'>>;

// The source-only typings omit these internal exports. Both fixtures require
// the real compiled owner while supplying their own physical operations.
const {clientReserveNodeModelRecoveryMaterials, clientRestoreNodeModelMaterialsOriginal} =
  runtime as unknown as RecoveryMaterialRuntime;
if (typeof clientReserveNodeModelRecoveryMaterials !== 'function' ||
    typeof clientRestoreNodeModelMaterialsOriginal !== 'function') {
  throw new TypeError('Missing Model recovery material runtime exports');
}

export const modelRecoveryMaterialRuntime = Object.freeze({
  clientReserveNodeModelRecoveryMaterials, clientRestoreNodeModelMaterialsOriginal,
});
