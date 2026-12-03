-- | Set up what an AnonCreds issuer needs: an issuer DID, a schema and a credential definition.
-- | `ensure*` functions are idempotent: they reuse records already in the agent's store, so restarting an
-- | issuer with a persistent store does not write to the ledger again.
module Credo.AnonCreds.Issuer
  ( Schema
  , RegistrationError(..)
  , randomSeed
  , importIndyDid
  , createdDids
  , ensureSchema
  , ensureCredentialDefinition
  )
  where

import Prelude

import Credo.Agent (Agent, AnonCreds)
import Credo.Internal (decodeAff)
import Credo.Types (CredDefId(..), Did, SchemaId(..))
import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Show.Generic (genericShow)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn2, runEffectFn2)
import Foreign (Foreign)
import Promise (Promise)
import Promise.Aff (toAffE)

type Schema = { name :: String, version :: String, attrNames :: Array String }

-- | 32 random hex characters, usable as an Indy DID seed.
foreign import randomSeedImpl :: Effect String
foreign import importIndyDidImpl ::
  forall m. EffectFn2 (Agent m) { did :: Did, seed :: String } (Promise Unit)
foreign import createdDidsImpl :: forall m. EffectFn2 (Agent m) String (Promise (Array Did))
-- | Why a schema or credential definition could not be registered.
data RegistrationError
  -- | The ledger or registry rejected it.
  = RegistrationFailed String
  -- | Registration needs an endorser action or is still pending (`action` / `wait`); not handled here.
  | RegistrationIncomplete String

derive instance Eq RegistrationError
derive instance Generic RegistrationError _
instance Show RegistrationError where
  show = genericShow

-- | Shape produced by the FFI (`Registered` in `Issuer.ts`).
type Registered =
  { tag :: String, id :: Maybe String, reason :: Maybe String, state :: Maybe String }

decoded :: Aff Foreign -> Aff Registered
decoded = (_ >>= decodeAff "Registered")

fromRegistered :: forall id. (String -> id) -> Registered -> Either RegistrationError id
fromRegistered mk r = case r.tag, r.id of
  "registered", Just id -> Right (mk id)
  "failed", _ -> Left (RegistrationFailed (fromMaybe "no reason given" r.reason))
  _, _ -> Left (RegistrationIncomplete (fromMaybe r.tag r.state))

foreign import ensureSchemaImpl ::
  forall m.
  EffectFn2
    (Agent m)
    { issuerId :: Did, name :: String, version :: String, attrNames :: Array String }
    (Promise Foreign)

foreign import ensureCredentialDefinitionImpl ::
  forall m.
  EffectFn2 (Agent m) { issuerId :: Did, schemaId :: SchemaId, tag :: String } (Promise Foreign)

randomSeed :: Effect String
randomSeed = randomSeedImpl

-- | Store the key of a `did:indy` DID that is already on the ledger (e.g. via `Credo.IndyVdr.registerBcovrinDid`).
-- | `seed` is the 32-character seed the DID was registered with.
importIndyDid ::
  forall r. { did :: Did, seed :: String } -> Agent (anoncreds :: AnonCreds | r) -> Aff Unit
importIndyDid o a = toAffE (runEffectFn2 importIndyDidImpl a o)

-- | DIDs created or imported by this agent for a method, e.g. `"indy"`.
createdDids :: forall r. String -> Agent (anoncreds :: AnonCreds | r) -> Aff (Array Did)
createdDids method a = toAffE (runEffectFn2 createdDidsImpl a method)

ensureSchema ::
  forall r.
  Did -> Schema -> Agent (anoncreds :: AnonCreds | r) -> Aff (Either RegistrationError SchemaId)
ensureSchema issuerId s a = fromRegistered SchemaId <$> decoded
  ( toAffE
      ( runEffectFn2 ensureSchemaImpl a
          { issuerId, name: s.name, version: s.version, attrNames: s.attrNames }
      )
  )

-- | Non-revocable credential definition for `schemaId`, identified by `tag`.
ensureCredentialDefinition ::
  forall r.
  Did ->
  SchemaId ->
  String ->
  Agent (anoncreds :: AnonCreds | r) ->
  Aff (Either RegistrationError CredDefId)
ensureCredentialDefinition issuerId schemaId tag a = fromRegistered CredDefId
  <$> decoded (toAffE (runEffectFn2 ensureCredentialDefinitionImpl a { issuerId, schemaId, tag }))
