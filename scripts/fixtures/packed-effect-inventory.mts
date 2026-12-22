import assert from 'node:assert/strict';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {publishEffect} from '@actql/local-node';
import {isEffectInventoryProgram, runInstalledEffectInventoryAcceptance} from './installed-effect-inventory-acceptance.mjs';

const [setup, ...programs] = process.argv.slice(2);
assert(setup, 'The packed Effect consumer needs the checkout Native adopter fixture');
assert(programs.length > 0 && programs.every(isEffectInventoryProgram), 'Name the enrolled Effect inventory programs');
const failures: Error[] = [];
const occurrenceMarkers = new Set<string>();
for (const program of programs) {
  console.log('PACKED_EFFECT_PROGRAM', program);
  try {
    const result = await runInstalledEffectInventoryAcceptance({connect, openInstalledRemoteHttpHost,
      publishEffect, setup, program});
    for (const {occurrenceMarker} of result.runs) {
      assert.equal(occurrenceMarkers.has(occurrenceMarker), false, 'Each Run has its own Effect marker');
      occurrenceMarkers.add(occurrenceMarker);
    }
    console.log('PACKED_EFFECT_INVENTORY', JSON.stringify(result));
  } catch (cause) {
    failures.push(new Error(program, {cause}));
  }
}
if (failures.length > 0) throw new AggregateError(failures, 'Packed Effect inventory programs failed');
