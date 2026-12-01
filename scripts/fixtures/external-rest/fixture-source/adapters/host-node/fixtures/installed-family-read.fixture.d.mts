import type {Client} from '@actql/sdk';

export function withInstalledFamilyFirstClose<Value>(
  client: Pick<Client, 'close'>,
  closePath: string,
  operation: () => Promise<Value>,
): Promise<Value>;
