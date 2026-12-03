import type { AnonCredsProof, AnonCredsRequestProofFormat } from "@credo-ts/anoncreds";
import {
  type DidCommProofExchangeRecord,
  DidCommProofEventTypes,
  type DidCommProofState,
  type DidCommProofStateChangedEvent,
} from "@credo-ts/didcomm";
import type { VerifierAgent } from "../Agent.js";

/** Decoded by `Credo.DidComm.Proofs.ProofExchange`. */
export interface ProofExchange {
  id: string;
  state: DidCommProofState;
  threadId: string;
  protocolVersion: string;
  connectionId: string | undefined;
  isVerified: boolean | undefined;
  errorMessage: string | undefined;
  invitationUrl: string | undefined;
}

/** Record metadata where connectionless requests keep their invitation URL, so apps need no state of their own. */
const INVITATION = "purescript-credo/invitation";

/** Mirrors `encodeProtocol` in `Credo.DidComm.Proofs`. */
export type Protocol = { protocolVersion: "v1"; format: "indy" } | { protocolVersion: "v2"; format: "indy" | "anoncreds" };

const snapshot = (p: DidCommProofExchangeRecord): ProofExchange => ({
  id: p.id,
  state: p.state,
  threadId: p.threadId,
  protocolVersion: p.protocolVersion,
  connectionId: p.connectionId,
  isVerified: p.isVerified,
  errorMessage: p.errorMessage,
  invitationUrl: (p.metadata.get(INVITATION) as { url?: string } | null)?.url,
});

const requestOptions = (protocol: Protocol, request: AnonCredsRequestProofFormat) =>
  protocol.protocolVersion === "v1"
    ? { protocolVersion: "v1", proofFormats: { indy: request } } as const
    : protocol.format === "indy"
      ? { protocolVersion: "v2", proofFormats: { indy: request } } as const
      : { protocolVersion: "v2", proofFormats: { anoncreds: request } } as const;

interface Req {
  protocol: Protocol;
  request: AnonCredsRequestProofFormat;
}

export const requestProofImpl = (agent: VerifierAgent, { connectionId, protocol, request }: Req & { connectionId: string }) =>
  agent.didcomm.proofs.requestProof({ connectionId, ...requestOptions(protocol, request) }).then(snapshot);

export const createConnectionlessRequestImpl = async (
  agent: VerifierAgent,
  { domain, protocol, request }: Req & { domain: string },
): Promise<{ proofExchange: ProofExchange; invitationUrl: string }> => {
  const { message, proofRecord } = await agent.didcomm.proofs.createRequest(requestOptions(protocol, request));
  const { invitationUrl } = await agent.didcomm.oob.createLegacyConnectionlessInvitation({ recordId: proofRecord.id, message, domain });
  proofRecord.metadata.set(INVITATION, { url: invitationUrl });
  await agent.didcomm.proofs.update(proofRecord);
  return { proofExchange: snapshot(proofRecord), invitationUrl };
};

export const findByIdImpl = (agent: VerifierAgent, id: string): Promise<ProofExchange | null> =>
  agent.didcomm.proofs.findById(id).then((p) => (p ? snapshot(p) : null));

export const deleteByIdImpl = (agent: VerifierAgent, id: string): Promise<void> => agent.didcomm.proofs.deleteById(id);

const mapValues = <A, B>(o: Record<string, A> | undefined, f: (a: A) => B): Record<string, B> =>
  Object.fromEntries(Object.entries(o ?? {}).map(([k, v]) => [k, f(v)]));

/** Decoded by `Credo.DidComm.Proofs.Presentation`. */
export interface Presentation {
  revealedAttrs: Record<string, string>;
  revealedAttrGroups: Record<string, Record<string, string>>;
  predicates: string[];
  identifiers: { schemaId: string; credDefId: string; revRegId: string | undefined; timestamp: number | undefined }[];
}

/** Flatten Credo's `{ indy | anoncreds: AnonCredsProof }` into what a verifier needs. */
export const getPresentationImpl = async (agent: VerifierAgent, id: string): Promise<Presentation | null> => {
  const { presentation } = await agent.didcomm.proofs.getFormatData(id);
  const proof: AnonCredsProof | undefined = presentation?.anoncreds ?? presentation?.indy;
  if (!proof) return null;
  const rp = proof.requested_proof;
  return {
    revealedAttrs: mapValues(rp.revealed_attrs, (a) => a.raw),
    revealedAttrGroups: mapValues(rp.revealed_attr_groups, (g) => mapValues(g.values, (v) => v.raw)),
    predicates: Object.keys(rp.predicates ?? {}),
    identifiers: proof.identifiers.map((i) => ({
      schemaId: i.schema_id,
      credDefId: i.cred_def_id,
      revRegId: i.rev_reg_id ?? undefined,
      timestamp: i.timestamp ?? undefined,
    })),
  };
};

export const onStateChangedImpl = (
  agent: VerifierAgent,
  cb: (e: { proofExchange: ProofExchange; previousState: DidCommProofState | null }) => () => void,
): (() => void) => {
  const h = (e: DidCommProofStateChangedEvent) =>
    cb({ proofExchange: snapshot(e.payload.proofRecord), previousState: e.payload.previousState })();
  agent.events.on(DidCommProofEventTypes.ProofStateChanged, h);
  return () => agent.events.off(DidCommProofEventTypes.ProofStateChanged, h);
};
