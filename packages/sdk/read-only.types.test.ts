import type {Client, SubmissionOptions} from '@actql/sdk';

declare const client: Client;
const selected: SubmissionOptions = {readOnly: true};
client.run({}, selected);
client.run('SELECT 1', {format: 'sql', readOnly: true});
client.run('SELECT 1', {format: 'sql', readOnly: true, stopBefore: 'commit'});
client.run('SELECT 1', {format: 'sql'});
client.sql('SELECT 1');
// @ts-expect-error Only the explicit true restriction is admitted.
client.run({}, {readOnly: false});
// @ts-expect-error Null cannot remove a selected continuation restriction.
client.run({}, {readOnly: null});
// @ts-expect-error A short query cannot opt back into an Effect Program.
client.sql('SELECT 1', {}, {readOnly: false});
// @ts-expect-error Unknown packet spellings are not the original choice.
client.run({}, {readonly: true});
