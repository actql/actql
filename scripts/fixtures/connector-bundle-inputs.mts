// Take the independent installation facts used by fixture assertions and
// author the same role sections a real connector declares.
export function hostBundleInput(installation: Record<string, unknown>) {
  const {source, effect, ...identity} = installation;
  return {
    installation: identity,
    ...(source === undefined ? {} : {acquisition: {node: source}}),
    ...(effect === undefined ? {} : {effect: {node: effect}}),
  };
}
