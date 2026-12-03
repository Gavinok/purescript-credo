import {
  getUnqualifiedCredentialDefinitionId,
  isDidIndyCredentialDefinitionId,
  parseIndyCredentialDefinitionId,
} from "@credo-ts/anoncreds";
import {
  type DidCommCredentialExchangeRecord,
  DidCommCredentialEventTypes,
  type DidCommCredentialState,
  type DidCommCredentialStateChangedEvent,
} from "@credo-ts/didcomm";
import type { IssuerAgent } from "../Agent.js";

/** Decoded by `Credo.DidComm.Credentials.CredentialExchange`. */
export interface CredentialExchange {
  id: string;
  state: DidCommCredentialState;
  threadId: string;
  protocolVersion: string;
  connectionId: string | undefined;
  errorMessage: string | undefined;
  outOfBandId: string | undefined;
}

/** Record metadata where offers made by invitation keep the invitation's id (see `createOfferInvitationImpl`). */
const INVITATION = "purescript-credo/invitation";

/** Mirrors `encodeProtocol` in `Credo.DidComm.Credentials`. */
export type Protocol = { protocolVersion: "v1"; format: "indy" } | { protocolVersion: "v2"; format: "indy" | "anoncreds" };

const snapshot = (c: DidCommCredentialExchangeRecord): CredentialExchange => ({
  id: c.id,
  state: c.state,
  threadId: c.threadId,
  protocolVersion: c.protocolVersion,
  connectionId: c.connectionId,
  errorMessage: c.errorMessage,
  outOfBandId: (c.metadata.get(INVITATION) as { outOfBandId?: string } | null)?.outOfBandId,
});

/** The legacy `indy` format only understands unqualified ids (`DID:3:CL:seq:tag`), which is what BC Wallet expects. */
const legacyCredDefId = (id: string): string => {
  if (!isDidIndyCredentialDefinitionId(id)) return id;
  const { namespaceIdentifier, schemaSeqNo, tag } = parseIndyCredentialDefinitionId(id);
  return getUnqualifiedCredentialDefinitionId(namespaceIdentifier, schemaSeqNo, tag);
};

interface OfferContent {
  protocol: Protocol;
  credentialDefinitionId: string;
  attributes: Record<string, string>;
}

/** Protocol version + format payload for an offer, shared by connection-based and invitation offers. */
const offerOptions = ({ protocol, credentialDefinitionId, attributes }: OfferContent) => {
  const attrs = Object.entries(attributes).map(([name, value]) => ({ name, value }));
  return protocol.format === "anoncreds"
    ? ({ protocolVersion: "v2", credentialFormats: { anoncreds: { credentialDefinitionId, attributes: attrs } } } as const)
    : ({
        protocolVersion: protocol.protocolVersion,
        credentialFormats: { indy: { credentialDefinitionId: legacyCredDefId(credentialDefinitionId), attributes: attrs } },
      } as const);
};

export const offerCredentialImpl = (agent: IssuerAgent, o: OfferContent & { connectionId: string }): Promise<CredentialExchange> =>
  agent.didcomm.credentials.offerCredential({ connectionId: o.connectionId, ...offerOptions(o) }).then(snapshot);

/** An out-of-band invitation that both creates a connection and carries the offer. */
export const createOfferInvitationImpl = async (
  agent: IssuerAgent,
  o: OfferContent & { label: string },
): Promise<{ credentialExchange: CredentialExchange; outOfBandId: string }> => {
  const { message, credentialExchangeRecord } = await agent.didcomm.credentials.createOffer(offerOptions(o));
  const oob = await agent.didcomm.oob.createInvitation({ label: o.label, handshake: true, messages: [message] });
  credentialExchangeRecord.metadata.set(INVITATION, { outOfBandId: oob.id });
  await agent.didcomm.credentials.update(credentialExchangeRecord);
  return { credentialExchange: snapshot(credentialExchangeRecord), outOfBandId: oob.id };
};

export const findByIdImpl = (agent: IssuerAgent, id: string): Promise<CredentialExchange | null> =>
  agent.didcomm.credentials.findById(id).then((c) => (c ? snapshot(c) : null));

export const onStateChangedImpl = (
  agent: IssuerAgent,
  cb: (e: { credentialExchange: CredentialExchange; previousState: DidCommCredentialState | null }) => () => void,
): (() => void) => {
  const h = (e: DidCommCredentialStateChangedEvent) =>
    cb({ credentialExchange: snapshot(e.payload.credentialExchangeRecord), previousState: e.payload.previousState })();
  agent.events.on(DidCommCredentialEventTypes.DidCommCredentialStateChanged, h);
  return () => agent.events.off(DidCommCredentialEventTypes.DidCommCredentialStateChanged, h);
};
