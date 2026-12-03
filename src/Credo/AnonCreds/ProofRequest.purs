-- | AnonCreds / Indy proof requests. Build a `ProofRequest`, check it once with `validateProofRequest`,
-- | and pass the resulting `ValidProofRequest` to `Credo.DidComm.Proofs`.
module Credo.AnonCreds.ProofRequest
  ( ProofRequest
  , ValidProofRequest
  , Conflict
  , validateProofRequest
  , proofRequestName
  , RequestedAttribute
  , RequestedPredicate
  , NonRevoked
  , Restriction
  , PredicateType(..)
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
  , attrMarker
  , revRegId
  , restrictionFromObject
  , encodeProofRequest
  )
  where

import Prelude

import Control.Monad.Except (throwError)
import Credo.Types (CredDefId(..), Did(..), SchemaId(..))
import Data.Array as Array
import Data.Array.NonEmpty (NonEmptyArray)
import Data.Array.NonEmpty as NEA
import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Map as Map
import Data.Maybe (Maybe(..), maybe)
import Data.Set as Set
import Data.Show.Generic (genericShow)
import Data.Tuple (Tuple(..))
import Foreign (Foreign, ForeignError(..))
import Foreign.Object (Object)
import Foreign.Object as Object
import Yoga.JSON (class ReadForeign, class WriteForeign, readImpl, write, writeImpl)

-- | Restrictions combine with `<>` as AND; an `Array Restriction` is OR.
-- | Requiring two different values for one key (e.g. two `schemaName`s) can never match; such requests
-- | are rejected by `validateProofRequest` rather than silently dropping one of the values.
newtype Restriction = Restriction (Array (Tuple String String))

derive newtype instance Semigroup Restriction
derive newtype instance Monoid Restriction

-- | Only reached through `encodeProofRequest`, i.e. after validation, so no key has two different values.
instance WriteForeign Restriction where
  writeImpl (Restriction pairs) = writeImpl (Object.fromFoldable pairs :: Object String)

restriction :: String -> String -> Restriction
restriction k v = Restriction [ Tuple k v ]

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

-- | Require the credential to have (`true`) or lack (`false`) attribute `name`.
attrMarker :: String -> Boolean -> Restriction
attrMarker name present =
  restriction ("attr::" <> name <> "::marker") (if present then "1" else "0")

revRegId :: String -> Restriction
revRegId = restriction "rev_reg_id"

-- | Escape hatch for restriction keys without a helper above.
restrictionFromObject :: Object String -> Restriction
restrictionFromObject = Restriction <<< Object.toUnfoldable

-- | Unix timestamps (seconds).
type NonRevoked = { from :: Maybe Int, to :: Maybe Int }

data PredicateType = AtLeast | MoreThan | AtMost | LessThan

derive instance Eq PredicateType
derive instance Generic PredicateType _
instance Show PredicateType where
  show = genericShow

predicateTypeToString :: PredicateType -> String
predicateTypeToString = case _ of
  AtLeast -> ">="
  MoreThan -> ">"
  AtMost -> "<="
  LessThan -> "<"

-- | Accepts the Indy operators `>=`, `>`, `<=`, `<`.
instance ReadForeign PredicateType where
  readImpl f = readImpl f >>= case _ of
    ">=" -> pure AtLeast
    ">" -> pure MoreThan
    "<=" -> pure AtMost
    "<" -> pure LessThan
    s -> throwError (pure (ForeignError ("unknown predicate type " <> show s)))

instance WriteForeign PredicateType where
  writeImpl = writeImpl <<< predicateTypeToString

newtype RequestedAttribute =
  RequestedAttribute
    { name :: Maybe String, names :: Maybe (Array String), restrictions :: Array Restriction }

derive newtype instance WriteForeign RequestedAttribute

-- | Reveal one attribute from a credential matching any of the restrictions.
attr :: String -> Array Restriction -> RequestedAttribute
attr name restrictions = RequestedAttribute { name: Just name, names: Nothing, restrictions }

-- | Reveal several attributes that must come from the same credential.
attrGroup :: Array String -> Array Restriction -> RequestedAttribute
attrGroup names restrictions = RequestedAttribute { name: Nothing, names: Just names, restrictions }

newtype RequestedPredicate =
  RequestedPredicate
    { name :: String, p_type :: PredicateType, p_value :: Int, restrictions :: Array Restriction }

derive newtype instance WriteForeign RequestedPredicate

predicate :: String -> PredicateType -> Int -> Array Restriction -> RequestedPredicate
predicate name p_type p_value restrictions =
  RequestedPredicate { name, p_type, p_value, restrictions }

-- | Keys of `requestedAttributes` / `requestedPredicates` are referents, used again in the result.
type ProofRequest =
  { name :: String
  , version :: String
  , requestedAttributes :: Object RequestedAttribute
  , requestedPredicates :: Object RequestedPredicate
  , nonRevoked :: Maybe NonRevoked
  }

-- | A `ProofRequest` whose restrictions are all satisfiable. Only `validateProofRequest` makes one.
newtype ValidProofRequest = ValidProofRequest ProofRequest

proofRequestName :: ValidProofRequest -> String
proofRequestName (ValidProofRequest r) = r.name

-- | A key that one restriction under `referent` requires to have several different values.
type Conflict = { referent :: String, key :: String, values :: Array String }

-- | Check every restriction and report all conflicts, not just the first.
validateProofRequest :: ProofRequest -> Either (NonEmptyArray Conflict) ValidProofRequest
validateProofRequest r = maybe (Right (ValidProofRequest r)) Left (NEA.fromArray conflicts)
  where
  conflicts =
    ( Object.toUnfoldable r.requestedAttributes >>= \(Tuple ref (RequestedAttribute a)) ->
        a.restrictions >>= conflictsIn ref
    )
      <> ( Object.toUnfoldable r.requestedPredicates >>= \(Tuple ref (RequestedPredicate p)) ->
             p.restrictions >>= conflictsIn ref
         )

conflictsIn :: String -> Restriction -> Array Conflict
conflictsIn referent (Restriction pairs) =
  Map.toUnfoldable valuesByKey # Array.mapMaybe \(Tuple key values) ->
    if Set.size values > 1
    then Just { referent, key, values: Array.fromFoldable values }
    else Nothing
  where
  valuesByKey = Map.fromFoldableWith Set.union (pairs <#> \(Tuple k v) -> Tuple k (Set.singleton v))

encodeProofRequest :: ValidProofRequest -> Foreign
encodeProofRequest (ValidProofRequest r) = write
  { name: r.name
  , version: r.version
  , requested_attributes: r.requestedAttributes
  , requested_predicates: r.requestedPredicates
  , non_revoked: r.nonRevoked
  }
