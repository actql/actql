type PublicationPorts<Grant, Receipt, Observation, Document> = Readonly<{
  authorize(target: string): Grant | undefined | PromiseLike<Grant | undefined>;
  send(target: string, grant: Grant): Receipt | PromiseLike<Receipt>;
  observe(target: string, receipt: Receipt): Observation | PromiseLike<Observation>;
  current(): void | PromiseLike<void>;
  save(observations: readonly Observation[]): Document | PromiseLike<Document>;
  close(): void | PromiseLike<void>;
  retain(cause: unknown): unknown;
}>;

export type ConnectorDeclarationPublicationAbi = Readonly<{
  clientPublishConnectorDeclaration<Grant, Receipt, Observation, Document>(
    targets: readonly string[],
    authorize: (target: string) => Promise<Grant | undefined>,
    send: (target: string, grant: Grant) => Promise<Receipt>,
    observe: (target: string, receipt: Receipt) => Promise<Observation>,
    current: () => Promise<void>,
    save: (observations: readonly Observation[]) => Promise<Document>,
    close: () => Promise<void>,
    retain: (cause: unknown) => Promise<unknown>,
  ): Promise<Document>;
}>;

/** The trusted connector supplies its selected Site and generation builder. */
export function publishConnectorDeclaration<Grant, Receipt, Observation, Document>(
  host: ConnectorDeclarationPublicationAbi,
  targets: readonly string[],
  ports: PublicationPorts<Grant, Receipt, Observation, Document>,
): Promise<Document> {
  const {authorize, send, observe, current, save, close, retain} = ports;
  return host.clientPublishConnectorDeclaration(Object.freeze([...targets]),
    async target => authorize(target),
    async (target, grant) => send(target, grant),
    async (target, receipt) => observe(target, receipt),
    async () => current(),
    async observations => save(observations),
    async () => close(),
    async cause => retain(cause));
}
