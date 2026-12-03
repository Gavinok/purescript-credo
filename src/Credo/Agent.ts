import "reflect-metadata";
import { Agent, DidsModule } from "@credo-ts/core";
import { AskarModule } from "@credo-ts/askar";
import {
  AnonCredsDidCommCredentialFormatService,
  AnonCredsDidCommProofFormatService,
  AnonCredsModule,
  type AnonCredsRegistry,
  DidCommCredentialV1Protocol,
  DidCommProofV1Protocol,
  LegacyIndyDidCommCredentialFormatService,
  LegacyIndyDidCommProofFormatService,
} from "@credo-ts/anoncreds";
import {
  DidCommAutoAcceptCredential,
  DidCommAutoAcceptProof,
  DidCommCredentialV2Protocol,
  DidCommHttpOutboundTransport,
  DidCommModule,
  type DidCommModuleConfigOptions,
  DidCommProofV2Protocol,
} from "@credo-ts/didcomm";
import {
  IndyVdrAnonCredsRegistry,
  IndyVdrIndyDidResolver,
  IndyVdrModule,
  type IndyVdrPoolConfig,
  IndyVdrSovDidResolver,
} from "@credo-ts/indy-vdr";
import { DidCommHttpInboundTransport, agentDependencies } from "@credo-ts/node";
import { NativeAnoncreds } from "@hyperledger/anoncreds-nodejs";
import { indyVdr } from "@hyperledger/indy-vdr-nodejs";
import { NativeAskar } from "@openwallet-foundation/askar-nodejs";

/** Mirrors the record accepted by `makeVerifierAgent` / `makeIssuerAgent` in `Credo.Agent`. */
export interface AgentConfig {
  storeId: string;
  storeKey: string;
  endpoints: string[];
  inboundPort: number;
  inMemory?: boolean;
  ledgers?: IndyVdrPoolConfig[];
  registries?: AnonCredsRegistry[];
  autoAcceptProofs?: DidCommAutoAcceptProof;
  autoAcceptCredentials?: DidCommAutoAcceptCredential;
}

/** Storage, AnonCreds and DID resolution shared by every agent shape. */
const coreModules = (c: AgentConfig) => {
  const ledgers = c.ledgers ?? [];
  const registries = [...(ledgers.length ? [new IndyVdrAnonCredsRegistry()] : []), ...(c.registries ?? [])];
  const [first, ...rest] = registries;
  if (!first) throw new Error("credo: need at least one ledger or registry");
  return {
    askar: new AskarModule({
      askar: NativeAskar,
      store: {
        id: c.storeId,
        key: c.storeKey,
        ...(c.inMemory ? { keyDerivationMethod: "kdf:argon2i:int", database: { type: "sqlite", config: { inMemory: true } } } as const : {}),
      },
    }),
    anoncreds: new AnonCredsModule({ anoncreds: NativeAnoncreds, registries: [first, ...rest] }),
    // Peer and key resolvers are always added by Credo.
    dids: new DidsModule({ resolvers: ledgers.length ? [new IndyVdrIndyDidResolver(), new IndyVdrSovDidResolver()] : [] }),
  } as const;
};

const didcommBase = (c: AgentConfig, inbound: DidCommHttpInboundTransport) =>
  ({
    endpoints: c.endpoints,
    transports: { inbound: [inbound], outbound: [new DidCommHttpOutboundTransport()] },
    connections: { autoAcceptConnections: true },
  }) satisfies DidCommModuleConfigOptions;

/** Path (on the DIDComm port) where an agent serves its out-of-band invitations; see `Credo.Agent.shortInvitationUrl`. */
export const invitationPath = "/invitations/";

/**
 * Serve stored out-of-band invitations as JSON, so a QR code can hold a short URL instead of the whole invitation
 * (wallets resolve it with `Accept: application/json`). Looks invitations up in the agent's store; no extra state.
 */
const serveInvitations = (agent: AnyAgent, inbound: DidCommHttpInboundTransport): void => {
  inbound.app.get(`${invitationPath}:id`, (req, res) => {
    agent.didcomm.oob
      .findById(req.params.id)
      .then((r) => (r ? res.json(r.outOfBandInvitation.toJSON()) : res.status(404).end()))
      .catch(() => res.status(500).end());
  });
};

const verifierModules = (c: AgentConfig, inbound: DidCommHttpInboundTransport) => {
  const legacyIndy = new LegacyIndyDidCommProofFormatService();
  return {
    ...coreModules(c),
    didcomm: new DidCommModule({
      ...didcommBase(c, inbound),
      credentials: false,
      proofs: {
        autoAcceptProofs: c.autoAcceptProofs ?? DidCommAutoAcceptProof.ContentApproved,
        proofProtocols: [
          new DidCommProofV1Protocol({ indyProofFormat: legacyIndy }),
          new DidCommProofV2Protocol({ proofFormats: [legacyIndy, new AnonCredsDidCommProofFormatService()] }),
        ],
      },
    }),
  } as const;
};

const issuerModules = (c: AgentConfig, inbound: DidCommHttpInboundTransport) => {
  const legacyIndy = new LegacyIndyDidCommCredentialFormatService();
  return {
    ...coreModules(c),
    didcomm: new DidCommModule({
      ...didcommBase(c, inbound),
      proofs: false,
      credentials: {
        autoAcceptCredentials: c.autoAcceptCredentials ?? DidCommAutoAcceptCredential.ContentApproved,
        credentialProtocols: [
          new DidCommCredentialV1Protocol({ indyCredentialFormat: legacyIndy }),
          new DidCommCredentialV2Protocol({ credentialFormats: [legacyIndy, new AnonCredsDidCommCredentialFormatService()] }),
        ],
      },
    }),
  } as const;
};

/** The concrete Credo agent types behind `Credo.Agent.VerifierAgent` / `IssuerAgent`. */
export type VerifierAgent = Agent<ReturnType<typeof verifierModules>>;
export type IssuerAgent = Agent<ReturnType<typeof issuerModules>>;
/** Any agent built here; for functions that only need connections, DIDs or AnonCreds. */
export type AnyAgent = VerifierAgent | IssuerAgent;

// indy-vdr exposes no API we use directly, so it is left out of the static module types.
const withLedgers = <M extends object>(c: AgentConfig, modules: M): M => {
  const [first, ...rest] = c.ledgers ?? [];
  return first ? { ...modules, indyVdr: new IndyVdrModule({ indyVdr, networks: [first, ...rest] }) } : modules;
};

const withInvitations = <A extends AnyAgent>(inbound: DidCommHttpInboundTransport, agent: A): A => {
  serveInvitations(agent, inbound);
  return agent;
};

export const makeVerifierAgentImpl = (c: AgentConfig): VerifierAgent => {
  const inbound = new DidCommHttpInboundTransport({ port: c.inboundPort });
  return withInvitations(
    inbound,
    new Agent({ config: {}, dependencies: agentDependencies, modules: withLedgers(c, verifierModules(c, inbound)) }),
  );
};

export const makeIssuerAgentImpl = (c: AgentConfig): IssuerAgent => {
  const inbound = new DidCommHttpInboundTransport({ port: c.inboundPort });
  return withInvitations(
    inbound,
    new Agent({ config: {}, dependencies: agentDependencies, modules: withLedgers(c, issuerModules(c, inbound)) }),
  );
};

export const initializeImpl = (a: AnyAgent): Promise<void> => a.initialize();
export const shutdownImpl = (a: AnyAgent): Promise<void> => a.shutdown();
