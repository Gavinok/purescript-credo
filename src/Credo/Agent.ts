import "reflect-metadata";
import { Agent } from "@credo-ts/core";
import { AskarModule } from "@credo-ts/askar";
import {
  AnonCredsDidCommProofFormatService,
  AnonCredsModule,
  type AnonCredsRegistry,
  DidCommProofV1Protocol,
  LegacyIndyDidCommProofFormatService,
} from "@credo-ts/anoncreds";
import { DidCommAutoAcceptProof, DidCommHttpOutboundTransport, DidCommModule, DidCommProofV2Protocol } from "@credo-ts/didcomm";
import { IndyVdrAnonCredsRegistry, IndyVdrModule, type IndyVdrPoolConfig } from "@credo-ts/indy-vdr";
import { DidCommHttpInboundTransport, agentDependencies } from "@credo-ts/node";
import { anoncreds } from "@hyperledger/anoncreds-nodejs";
import { indyVdr } from "@hyperledger/indy-vdr-nodejs";
import { askar } from "@openwallet-foundation/askar-nodejs";

/** Mirrors the record accepted by `Credo.Agent.makeAgent`. */
export interface AgentConfig {
  storeId: string;
  storeKey: string;
  endpoints: string[];
  inboundPort: number;
  inMemory?: boolean;
  ledgers?: IndyVdrPoolConfig[];
  registries?: AnonCredsRegistry[];
  autoAcceptProofs?: DidCommAutoAcceptProof;
}

const verifierModules = (c: AgentConfig) => {
  const ledgers = c.ledgers ?? [];
  const registries = [...(ledgers.length ? [new IndyVdrAnonCredsRegistry()] : []), ...(c.registries ?? [])];
  const [first, ...rest] = registries;
  if (!first) throw new Error("makeAgent: need at least one ledger or registry");
  const legacyIndy = new LegacyIndyDidCommProofFormatService();
  return {
    askar: new AskarModule({
      askar,
      store: {
        id: c.storeId,
        key: c.storeKey,
        ...(c.inMemory ? { keyDerivationMethod: "kdf:argon2i:int", database: { type: "sqlite", config: { inMemory: true } } } as const : {}),
      },
    }),
    anoncreds: new AnonCredsModule({ anoncreds, registries: [first, ...rest] }),
    didcomm: new DidCommModule({
      endpoints: c.endpoints,
      transports: {
        inbound: [new DidCommHttpInboundTransport({ port: c.inboundPort })],
        outbound: [new DidCommHttpOutboundTransport()],
      },
      connections: { autoAcceptConnections: true },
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

/** The concrete Credo agent type behind `Credo.Agent.VerifierAgent`. */
export type VerifierAgent = Agent<ReturnType<typeof verifierModules>>;

export const makeAgentImpl = (c: AgentConfig): VerifierAgent => {
  const modules = verifierModules(c);
  const [firstLedger, ...otherLedgers] = c.ledgers ?? [];
  // indy-vdr exposes no API we use, so it is left out of the static module type.
  const all = firstLedger ? { ...modules, indyVdr: new IndyVdrModule({ indyVdr, networks: [firstLedger, ...otherLedgers] }) } : modules;
  return new Agent({ config: {}, dependencies: agentDependencies, modules: all }) as VerifierAgent;
};

export const initializeImpl = (a: VerifierAgent): Promise<void> => a.initialize();
export const shutdownImpl = (a: VerifierAgent): Promise<void> => a.shutdown();
