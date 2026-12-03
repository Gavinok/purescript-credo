import {
  type DidCommConnectionRecord,
  DidCommConnectionEventTypes,
  type DidCommConnectionStateChangedEvent,
  type DidCommDidExchangeState,
} from "@credo-ts/didcomm";
import type { VerifierAgent } from "../Agent.js";

/** Decoded by `Credo.DidComm.Connections.Connection`. */
export interface Connection {
  id: string;
  state: DidCommDidExchangeState;
  outOfBandId: string | undefined;
  theirLabel: string | undefined;
  did: string | undefined;
  theirDid: string | undefined;
}

const snapshot = (c: DidCommConnectionRecord): Connection => ({
  id: c.id,
  state: c.state,
  outOfBandId: c.outOfBandId,
  theirLabel: c.theirLabel,
  did: c.did,
  theirDid: c.theirDid,
});

export const createInvitationImpl = async (
  agent: VerifierAgent,
  { label, domain }: { label: string; domain: string },
): Promise<{ outOfBandId: string; invitationUrl: string }> => {
  const oob = await agent.didcomm.oob.createInvitation({ label, handshake: true });
  return { outOfBandId: oob.id, invitationUrl: oob.outOfBandInvitation.toUrl({ domain }) };
};

export const getByIdImpl = (agent: VerifierAgent, id: string): Promise<Connection> =>
  agent.didcomm.connections.getById(id).then(snapshot);

export const findAllByOutOfBandIdImpl = (agent: VerifierAgent, id: string): Promise<Connection[]> =>
  agent.didcomm.connections.findAllByOutOfBandId(id).then((cs) => cs.map(snapshot));

export const onStateChangedImpl = (
  agent: VerifierAgent,
  cb: (e: { connection: Connection; previousState: DidCommDidExchangeState | null }) => () => void,
): (() => void) => {
  const h = (e: DidCommConnectionStateChangedEvent) =>
    cb({ connection: snapshot(e.payload.connectionRecord), previousState: e.payload.previousState })();
  agent.events.on(DidCommConnectionEventTypes.DidCommConnectionStateChanged, h);
  return () => agent.events.off(DidCommConnectionEventTypes.DidCommConnectionStateChanged, h);
};
