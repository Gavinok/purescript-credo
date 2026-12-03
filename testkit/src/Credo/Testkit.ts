// Plain Credo (no PureScript) issuer + holder used as the reference peer for the PureScript verifier.
import "reflect-metadata";
import { Agent, type AgentContext, ConsoleLogger, LogLevel } from "@credo-ts/core";
import { AskarModule } from "@credo-ts/askar";
import {
  AnonCredsDidCommProofFormatService,
  AnonCredsModule,
  type AnonCredsCredentialDefinition,
  type AnonCredsRegistry,
  type AnonCredsSchema,
  DidCommCredentialV1Protocol,
  DidCommProofV1Protocol,
  type GetCredentialDefinitionReturn,
  type GetRevocationRegistryDefinitionReturn,
  type GetRevocationStatusListReturn,
  type GetSchemaReturn,
  LegacyIndyDidCommCredentialFormatService,
  LegacyIndyDidCommProofFormatService,
  type RegisterCredentialDefinitionOptions,
  type RegisterCredentialDefinitionReturn,
  type RegisterSchemaOptions,
  type RegisterSchemaReturn,
} from "@credo-ts/anoncreds";
import {
  DidCommAutoAcceptCredential,
  DidCommAutoAcceptProof,
  DidCommCredentialEventTypes,
  DidCommCredentialState,
  type DidCommCredentialStateChangedEvent,
  DidCommDidExchangeState,
  DidCommHttpOutboundTransport,
  DidCommModule,
  DidCommProofEventTypes,
  DidCommProofState,
  type DidCommProofStateChangedEvent,
  DidCommProofV2Protocol,
} from "@credo-ts/didcomm";
import { DidCommHttpInboundTransport, agentDependencies } from "@credo-ts/node";
import { NativeAnoncreds } from "@hyperledger/anoncreds-nodejs";
import { NativeAskar } from "@openwallet-foundation/askar-nodejs";

const NAMESPACE = "bcovrin:test";
const unqualify = (did: string): string => did.split(":").at(-1) ?? did;

/**
 * Minimal in-memory AnonCreds registry. Objects are registered with did:indy identifiers (as Credo requires)
 * and are also resolvable by their legacy unqualified identifiers, which is what BC Wallet credentials use.
 */
class InMemoryRegistry implements AnonCredsRegistry {
  methodName = "inMemory";
  supportedIdentifier = /.+/;
  allowsCaching = false;
  allowsLocalRecord = true;
  schemas = new Map<string, AnonCredsSchema & { seqNo: number }>();
  credDefs = new Map<string, AnonCredsCredentialDefinition>();
  seqNo = 0;

  async getSchema(_: AgentContext, schemaId: string): Promise<GetSchemaReturn> {
    const s = this.schemas.get(schemaId);
    if (!s) return { schemaId, resolutionMetadata: { error: "notFound" }, schemaMetadata: {} };
    const { seqNo, ...schema } = s;
    return { schemaId, schema, resolutionMetadata: {}, schemaMetadata: { indyLedgerSeqNo: seqNo, didIndyNamespace: NAMESPACE } };
  }

  async registerSchema(_: AgentContext, { schema }: RegisterSchemaOptions): Promise<RegisterSchemaReturn> {
    const did = unqualify(schema.issuerId);
    const seqNo = ++this.seqNo;
    const schemaId = `${schema.issuerId}/anoncreds/v0/SCHEMA/${schema.name}/${schema.version}`;
    this.schemas.set(schemaId, { ...schema, seqNo });
    this.schemas.set(`${did}:2:${schema.name}:${schema.version}`, { ...schema, issuerId: did, seqNo });
    return { schemaState: { state: "finished", schema, schemaId }, registrationMetadata: {}, schemaMetadata: {} };
  }

  async getCredentialDefinition(_: AgentContext, credentialDefinitionId: string): Promise<GetCredentialDefinitionReturn> {
    const credentialDefinition = this.credDefs.get(credentialDefinitionId);
    return credentialDefinition
      ? { credentialDefinitionId, credentialDefinition, resolutionMetadata: {}, credentialDefinitionMetadata: { didIndyNamespace: NAMESPACE } }
      : { credentialDefinitionId, resolutionMetadata: { error: "notFound" }, credentialDefinitionMetadata: {} };
  }

  async registerCredentialDefinition(
    _: AgentContext,
    { credentialDefinition: cd }: RegisterCredentialDefinitionOptions,
  ): Promise<RegisterCredentialDefinitionReturn> {
    const did = unqualify(cd.issuerId);
    const schema = this.schemas.get(cd.schemaId);
    if (!schema) throw new Error(`unknown schema ${cd.schemaId}`);
    const id = `${cd.issuerId}/anoncreds/v0/CLAIM_DEF/${schema.seqNo}/${cd.tag}`;
    this.credDefs.set(id, cd);
    this.credDefs.set(`${did}:3:CL:${schema.seqNo}:${cd.tag}`, {
      ...cd,
      issuerId: did,
      schemaId: `${did}:2:${schema.name}:${schema.version}`,
    });
    return {
      credentialDefinitionState: { state: "finished", credentialDefinition: cd, credentialDefinitionId: id },
      registrationMetadata: {},
      credentialDefinitionMetadata: {},
    };
  }

  async getRevocationRegistryDefinition(_: AgentContext, id: string): Promise<GetRevocationRegistryDefinitionReturn> {
    return { revocationRegistryDefinitionId: id, resolutionMetadata: { error: "notFound" }, revocationRegistryDefinitionMetadata: {} };
  }

  async getRevocationStatusList(): Promise<GetRevocationStatusListReturn> {
    return { resolutionMetadata: { error: "notFound" }, revocationStatusListMetadata: {} };
  }

  async registerRevocationRegistryDefinition(): Promise<never> {
    throw new Error("not supported");
  }

  async registerRevocationStatusList(): Promise<never> {
    throw new Error("not supported");
  }
}

export const makeRegistry = (): AnonCredsRegistry => new InMemoryRegistry();

const peerModules = (name: string, port: number, registry: AnonCredsRegistry, autoAcceptProofs: DidCommAutoAcceptProof) => {
  const indyProof = new LegacyIndyDidCommProofFormatService();
  return {
    askar: new AskarModule({
      askar: NativeAskar,
      store: { id: name, key: name, keyDerivationMethod: "kdf:argon2i:int", database: { type: "sqlite", config: { inMemory: true } } },
    }),
    anoncreds: new AnonCredsModule({ anoncreds: NativeAnoncreds, registries: [registry], autoCreateLinkSecret: true }),
    didcomm: new DidCommModule({
      endpoints: [`http://localhost:${port}`],
      transports: { inbound: [new DidCommHttpInboundTransport({ port })], outbound: [new DidCommHttpOutboundTransport()] },
      connections: { autoAcceptConnections: true },
      credentials: {
        autoAcceptCredentials: DidCommAutoAcceptCredential.Always,
        credentialProtocols: [new DidCommCredentialV1Protocol({ indyCredentialFormat: new LegacyIndyDidCommCredentialFormatService() })],
      },
      proofs: {
        autoAcceptProofs,
        proofProtocols: [
          new DidCommProofV1Protocol({ indyProofFormat: indyProof }),
          new DidCommProofV2Protocol({ proofFormats: [indyProof, new AnonCredsDidCommProofFormatService()] }),
        ],
      },
    }),
  } as const;
};

export type Peer = Agent<ReturnType<typeof peerModules>>;

const makePeer = async (name: string, port: number, registry: AnonCredsRegistry, autoAcceptProofs: DidCommAutoAcceptProof): Promise<Peer> => {
  const agent = new Agent({
    config: { logger: process.env.CREDO_LOG ? new ConsoleLogger(LogLevel.Debug) : undefined },
    dependencies: agentDependencies,
    modules: peerModules(name, port, registry, autoAcceptProofs),
  });
  await agent.initialize();
  return agent;
};

const credentialDone = (holder: Peer) =>
  new Promise<void>((resolve) => {
    const h = (e: DidCommCredentialStateChangedEvent) => {
      if (e.payload.credentialExchangeRecord.state !== DidCommCredentialState.Done) return;
      holder.events.off(DidCommCredentialEventTypes.DidCommCredentialStateChanged, h);
      resolve();
    };
    holder.events.on(DidCommCredentialEventTypes.DidCommCredentialStateChanged, h);
  });

/** Issuer + holder, holder already holding one credential with the given attributes (legacy Indy ids). */
export const setupHolderImpl = async ({
  registry,
  issuerPort,
  holderPort,
  attributes,
}: {
  registry: AnonCredsRegistry;
  issuerPort: number;
  holderPort: number;
  attributes: Record<string, string>;
}): Promise<{ issuer: Peer; holder: Peer; schemaId: string; credDefId: string }> => {
  const issuer = await makePeer(`issuer-${issuerPort}`, issuerPort, registry, DidCommAutoAcceptProof.Always);
  const holder = await makePeer(`holder-${holderPort}`, holderPort, registry, DidCommAutoAcceptProof.Never);
  const did = "LjgpST2rjsoxYegQDRm7EL";
  const issuerId = `did:indy:${NAMESPACE}:${did}`;
  const { schemaState } = await issuer.modules.anoncreds.registerSchema({
    schema: { issuerId, name: "person", version: "1.0", attrNames: Object.keys(attributes) },
    options: {},
  });
  if (schemaState.state !== "finished") throw new Error(`schema: ${JSON.stringify(schemaState)}`);
  const { credentialDefinitionState: cds } = await issuer.modules.anoncreds.registerCredentialDefinition({
    credentialDefinition: { issuerId, schemaId: schemaState.schemaId, tag: "default" },
    options: { supportRevocation: false },
  });
  if (cds.state !== "finished") throw new Error(`cred def: ${JSON.stringify(cds)}`);
  // Legacy Indy exchanges use unqualified ids: did:indy:ns:DID/anoncreds/v0/CLAIM_DEF/seq/tag -> DID:3:CL:seq:tag
  const [, seq, tag] = cds.credentialDefinitionId.match(/\/CLAIM_DEF\/(\d+)\/(.+)$/) ?? [];
  const credDefId = `${did}:3:CL:${seq}:${tag}`;

  const oob = await issuer.didcomm.oob.createInvitation({ label: "issuer" });
  const { connectionRecord } = await holder.didcomm.oob.receiveInvitation(oob.outOfBandInvitation, { label: "holder" });
  if (!connectionRecord) throw new Error("no connection");
  await holder.didcomm.connections.returnWhenIsConnected(connectionRecord.id);
  const [issuerConn] = await issuer.didcomm.connections.findAllByOutOfBandId(oob.id);
  if (!issuerConn) throw new Error("no issuer connection");
  await issuer.didcomm.connections.returnWhenIsConnected(issuerConn.id);

  const done = credentialDone(holder);
  await issuer.didcomm.credentials.offerCredential({
    connectionId: issuerConn.id,
    protocolVersion: "v1",
    credentialFormats: {
      indy: { credentialDefinitionId: credDefId, attributes: Object.entries(attributes).map(([name, value]) => ({ name, value })) },
    },
  });
  await done;
  return { issuer, holder, schemaId: `${did}:2:person:1.0`, credDefId };
};

/** Holder answers proof requests: present if `present`, otherwise decline. Returns an unsubscribe action. */
export const respondToRequestsImpl = (holder: Peer, present: boolean): (() => void) => {
  const h = async (e: DidCommProofStateChangedEvent) => {
    const p = e.payload.proofRecord;
    if (p.state !== DidCommProofState.RequestReceived) return;
    try {
      if (!present) {
        await holder.didcomm.proofs.declineRequest({ proofExchangeRecordId: p.id, sendProblemReport: true });
        return;
      }
      const { proofFormats } = await holder.didcomm.proofs.selectCredentialsForRequest({ proofExchangeRecordId: p.id });
      await holder.didcomm.proofs.acceptRequest({ proofExchangeRecordId: p.id, proofFormats });
    } catch (err) {
      console.error("fixture holder:", err);
    }
  };
  holder.events.on(DidCommProofEventTypes.ProofStateChanged, h);
  return () => holder.events.off(DidCommProofEventTypes.ProofStateChanged, h);
};

export const receiveInvitationUrlImpl = (holder: Peer, url: string): Promise<void> =>
  holder.didcomm.oob.receiveInvitationFromUrl(url, { label: "holder" }).then(() => undefined);

export const shutdownImpl = (a: Peer): Promise<void> => a.shutdown();

/** A holder with no credentials yet; accepts every credential offer automatically. */
export const makeHolderImpl = ({ registry, port }: { registry: AnonCredsRegistry; port: number }): Promise<Peer> =>
  makePeer(`holder-${port}`, port, registry, DidCommAutoAcceptProof.Never);

/** Credentials stored by a holder, with attribute values as strings. */
export const credentialsImpl = async (holder: Peer): Promise<{ credentialDefinitionId: string; attributes: Record<string, string> }[]> =>
  (await holder.modules.anoncreds.getCredentials({})).map((c) => ({
    credentialDefinitionId: c.credentialDefinitionId,
    attributes: Object.fromEntries(Object.entries(c.attributes).map(([k, v]) => [k, String(v)])),
  }));

export const proofStateValues: string[] = Object.values(DidCommProofState);
export const didExchangeStateValues: string[] = Object.values(DidCommDidExchangeState);
export const credentialStateValues: string[] = Object.values(DidCommCredentialState);
