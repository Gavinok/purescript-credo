-- | AnonCreds / Indy proof requests. Encodes to the snake_case JSON Credo expects.
module Credo.AnonCreds.ProofRequest
  ( ProofRequest
  , RequestedAttribute
  , RequestedPredicate
  , NonRevoked
  , Restriction
  , PredicateType
  , gte
  , gt
  , lte
  , lt
  , attr
  , attrGroup
  , predicate
  , schemaId
  , schemaName
  , schemaVersion
  , schemaIssuerDid
  , issuerDid
  , credDefId
  , attrValue
  , restrictionFromObject
  , predicateTypeFromString
  , encodeProofRequest
  ) where

import Prelude

import Credo.Types (CredDefId(..), Did(..), SchemaId(..))
import Data.Maybe (Maybe(..))
import Foreign (Foreign)
import Foreign.Object (Object)
import Foreign.Object as Object
import Yoga.JSON (class WriteForeign, write)

-- | Restrictions combine with `<>` as AND; an `Array Restriction` is OR.
newtype Restriction = Restriction (Object String)

instance Semigroup Restriction where
  append (Restriction a) (Restriction b) = Restriction (Object.union a b)

derive newtype instance WriteForeign Restriction

restriction :: String -> String -> Restriction
restriction k = Restriction <<< Object.singleton k

schemaId :: SchemaId -> Restriction
schemaId (SchemaId s) = restriction "schema_id" s

schemaName :: String -> Restriction
schemaName = restriction "schema_name"

schemaVersion :: String -> Restriction
schemaVersion = restriction "schema_version"

schemaIssuerDid :: Did -> Restriction
schemaIssuerDid (Did d) = restriction "schema_issuer_did" d

issuerDid :: Did -> Restriction
issuerDid (Did d) = restriction "issuer_did" d

credDefId :: CredDefId -> Restriction
credDefId (CredDefId c) = restriction "cred_def_id" c

-- | Require attribute `name` to equal `value`.
attrValue :: String -> String -> Restriction
attrValue name = restriction ("attr::" <> name <> "::value")

-- | Escape hatch for restriction keys without a helper (e.g. `rev_reg_id`, `attr::NAME::marker`).
restrictionFromObject :: Object String -> Restriction
restrictionFromObject = Restriction

-- | Unix timestamps (seconds).
type NonRevoked = { from :: Maybe Int, to :: Maybe Int }

newtype PredicateType = PredicateType String

derive newtype instance WriteForeign PredicateType

gte :: PredicateType
gte = PredicateType ">="

gt :: PredicateType
gt = PredicateType ">"

lte :: PredicateType
lte = PredicateType "<="

lt :: PredicateType
lt = PredicateType "<"

predicateTypeFromString :: String -> Maybe PredicateType
predicateTypeFromString s
  | s == ">=" || s == ">" || s == "<=" || s == "<" = Just (PredicateType s)
  | otherwise = Nothing

newtype RequestedAttribute = RequestedAttribute
  { name :: Maybe String, names :: Maybe (Array String), restrictions :: Array Restriction }

derive newtype instance WriteForeign RequestedAttribute

-- | Reveal one attribute from a credential matching any of the restrictions.
attr :: String -> Array Restriction -> RequestedAttribute
attr name restrictions = RequestedAttribute { name: Just name, names: Nothing, restrictions }

-- | Reveal several attributes that must come from the same credential.
attrGroup :: Array String -> Array Restriction -> RequestedAttribute
attrGroup names restrictions = RequestedAttribute { name: Nothing, names: Just names, restrictions }

newtype RequestedPredicate = RequestedPredicate
  { name :: String, p_type :: PredicateType, p_value :: Int, restrictions :: Array Restriction }

derive newtype instance WriteForeign RequestedPredicate

predicate :: String -> PredicateType -> Int -> Array Restriction -> RequestedPredicate
predicate name p_type p_value restrictions = RequestedPredicate { name, p_type, p_value, restrictions }

-- | Keys of `requestedAttributes` / `requestedPredicates` are referents, used again in the result.
type ProofRequest =
  { name :: String
  , version :: String
  , requestedAttributes :: Object RequestedAttribute
  , requestedPredicates :: Object RequestedPredicate
  , nonRevoked :: Maybe NonRevoked
  }

encodeProofRequest :: ProofRequest -> Foreign
encodeProofRequest r = write
  { name: r.name
  , version: r.version
  , requested_attributes: r.requestedAttributes
  , requested_predicates: r.requestedPredicates
  , non_revoked: r.nonRevoked
  }
