import { randomBytes } from "node:crypto";
import { transformPrivateKeyToPrivateJwk } from "@credo-ts/askar";
import { TypedArrayEncoder } from "@credo-ts/core";
import type { AnyAgent } from "../Agent.js";

export const randomSeedImpl = (): string => randomBytes(16).toString("hex");

/** Store the key for an already-registered `did:indy` DID whose Ed25519 private key is the 32-byte `seed`. */
export const importIndyDidImpl = async (agent: AnyAgent, { did, seed }: { did: string; seed: string }): Promise<void> => {
  const { privateJwk } = transformPrivateKeyToPrivateJwk({
    type: { kty: "OKP", crv: "Ed25519" },
    privateKey: TypedArrayEncoder.fromUtf8String(seed),
  });
  const { keyId } = await agent.kms.importKey({ privateJwk });
  await agent.dids.import({ did, overwrite: true, keys: [{ didDocumentRelativeKeyId: "#verkey", kmsKeyId: keyId }] });
};

export const createdDidsImpl = async (agent: AnyAgent, method: string): Promise<string[]> =>
  (await agent.dids.getCreatedDids({ method })).map((r) => r.did);

/** Decoded by `Credo.AnonCreds.Issuer` into `Either RegistrationError`. */
export type Registered = { tag: "registered"; id: string } | { tag: "failed"; reason: string } | { tag: "incomplete"; state: string };

type RegistrationState = { state: "finished"; id: string } | { state: "failed"; reason: string } | { state: "action" | "wait" };

const registered = (r: RegistrationState): Registered =>
  r.state === "finished"
    ? { tag: "registered", id: r.id }
    : r.state === "failed"
      ? { tag: "failed", reason: r.reason }
      : { tag: "incomplete", state: r.state };

// Ignored by registries that don't write to a ledger (e.g. in-memory registries in tests).
const ledgerOptions = (issuerId: string) => ({ endorserMode: "internal", endorserDid: issuerId }) as const;

export const ensureSchemaImpl = async (
  agent: AnyAgent,
  s: { issuerId: string; name: string; version: string; attrNames: string[] },
): Promise<Registered> => {
  const [existing] = await agent.modules.anoncreds.getCreatedSchemas({ issuerId: s.issuerId, schemaName: s.name, schemaVersion: s.version });
  if (existing) return { tag: "registered", id: existing.schemaId };
  const { schemaState } = await agent.modules.anoncreds.registerSchema({
    schema: { issuerId: s.issuerId, name: s.name, version: s.version, attrNames: s.attrNames },
    options: ledgerOptions(s.issuerId),
  });
  return registered(schemaState.state === "finished" ? { state: "finished", id: schemaState.schemaId } : schemaState);
};

export const ensureCredentialDefinitionImpl = async (
  agent: AnyAgent,
  c: { issuerId: string; schemaId: string; tag: string },
): Promise<Registered> => {
  const [existing] = await agent.modules.anoncreds.getCreatedCredentialDefinitions({ issuerId: c.issuerId, schemaId: c.schemaId, tag: c.tag });
  if (existing) return { tag: "registered", id: existing.credentialDefinitionId };
  const { credentialDefinitionState: s } = await agent.modules.anoncreds.registerCredentialDefinition({
    credentialDefinition: { issuerId: c.issuerId, schemaId: c.schemaId, tag: c.tag },
    options: { ...ledgerOptions(c.issuerId), supportRevocation: false },
  });
  return registered(s.state === "finished" ? { state: "finished", id: s.credentialDefinitionId } : s);
};
