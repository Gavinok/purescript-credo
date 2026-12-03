-- | Proof request templates, loadable from JSON:
-- | `{ "name", "attributes": [{ "names", "restrictions" }], "predicates": [{ "name", "p_type", "p_value", "restrictions" }] }`
-- | where each restriction is an object like `{ "schema_name": "Person", "issuer_did": "..." }` (keys are ANDed,
-- | list entries are ORed). Attribute/predicate referents are generated: `attr_0`, `pred_0`, ...
module Verifier.Template (Template, defaultTemplate, toProofRequest) where

import Prelude

import Credo.AnonCreds.ProofRequest (ProofRequest, attrGroup, predicate, predicateTypeFromString, restrictionFromObject)
import Data.Array (mapWithIndex)
import Data.Either (Either, note)
import Data.Maybe (Maybe(..))
import Data.Traversable (sequence)
import Data.Tuple.Nested ((/\))
import Foreign.Object (Object)
import Foreign.Object as Object

type Template =
  { name :: String
  , attributes :: Array { names :: Array String, restrictions :: Array (Object String) }
  , predicates :: Array { name :: String, p_type :: String, p_value :: Int, restrictions :: Array (Object String) }
  }

-- | Name from a BC Person credential (BC Wallet's government-issued identity credential).
defaultTemplate :: Template
defaultTemplate =
  { name: "BC Person name"
  , attributes:
      [ { names: [ "given_names", "family_name" ], restrictions: [ Object.singleton "schema_name" "Person" ] } ]
  , predicates: []
  }

toProofRequest :: Template -> Either String ProofRequest
toProofRequest t = do
  preds <- sequence $ t.predicates # mapWithIndex \i p -> do
    ty <- note ("bad p_type " <> show p.p_type) (predicateTypeFromString p.p_type)
    pure (ref "pred" i /\ predicate p.name ty p.p_value (map restrictionFromObject p.restrictions))
  pure
    { name: t.name
    , version: "1.0"
    , requestedAttributes: Object.fromFoldable $ t.attributes # mapWithIndex \i a ->
        ref "attr" i /\ attrGroup a.names (map restrictionFromObject a.restrictions)
    , requestedPredicates: Object.fromFoldable preds
    , nonRevoked: Nothing
    }
  where
  ref prefix i = prefix <> "_" <> show i
