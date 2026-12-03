-- | Indy ledgers BC Wallet trusts, for resolving AnonCreds schemas / credential definitions.
module Credo.IndyVdr
  ( KnownLedger(..)
  , knownLedgerFromString
  , namespace
  , genesisUrl
  , fetchLedger
  , qualifiedDid
  , registerBcovrinDid
  )
  where

import Prelude

import Credo.Agent (IndyNetwork)
import Credo.Types (Did(..))
import Data.Maybe (Maybe(..))
import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, runEffectFn1)
import Promise (Promise)
import Promise.Aff (toAffE)

data KnownLedger = BCovrinTest | CandyDev | CandyTest | CandyProd

derive instance Eq KnownLedger

-- | Parses the `indyNamespace` form, e.g. `"candy:test"`.
knownLedgerFromString :: String -> Maybe KnownLedger
knownLedgerFromString = case _ of
  "bcovrin:test" -> Just BCovrinTest
  "candy:dev" -> Just CandyDev
  "candy:test" -> Just CandyTest
  "candy:prod" -> Just CandyProd
  _ -> Nothing

namespace :: KnownLedger -> String
namespace = case _ of
  BCovrinTest -> "bcovrin:test"
  CandyDev -> "candy:dev"
  CandyTest -> "candy:test"
  CandyProd -> "candy:prod"

genesisUrl :: KnownLedger -> String
genesisUrl = case _ of
  BCovrinTest -> "https://test.bcovrin.vonx.io/genesis"
  CandyDev -> candy "dev"
  CandyTest -> candy "test"
  CandyProd -> candy "prod"
  where
  candy env = "https://raw.githubusercontent.com/ICCS-ISAC/dtrust-reconu/main/CANdy/"
    <> env
    <> "/pool_transactions_genesis"

foreign import fetchTextImpl :: EffectFn1 String (Promise String)

-- | Download the genesis transactions and build the network config for the `ledgers` option of `Credo.Agent`.
fetchLedger :: KnownLedger -> Aff IndyNetwork
fetchLedger l = do
  genesisTransactions <- toAffE $ runEffectFn1 fetchTextImpl (genesisUrl l)
  pure { indyNamespace: namespace l, genesisTransactions, isProduction: l == CandyProd }

-- | `did:indy:<namespace>:<nym>` for an unqualified Indy DID.
qualifiedDid :: KnownLedger -> String -> Did
qualifiedDid l nym = Did ("did:indy:" <> namespace l <> ":" <> nym)

foreign import registerBcovrinDidImpl ::
  EffectFn1 { seed :: String, alias :: String } (Promise String)

-- | Register an endorser DID for `seed` on BCovrin Test (open self-service endpoint) and return its
-- | qualified `did:indy:bcovrin:test:...` form. Registering the same seed again returns the same DID.
registerBcovrinDid :: { seed :: String, alias :: String } -> Aff Did
registerBcovrinDid o = qualifiedDid BCovrinTest <$> toAffE (runEffectFn1 registerBcovrinDidImpl o)
