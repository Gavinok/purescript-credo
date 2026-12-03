-- | Proof request templates, loadable from JSON:
-- | `{ "name", "attributes": [{ "names", "restrictions" }], "predicates": [{ "name", "p_type", "p_value", "restrictions" }] }`
-- | where each restriction is an object like `{ "schema_name": "Person", "issuer_did": "..." }` (keys are ANDed,
-- | list entries are ORed). Attribute/predicate referents are generated: `attr_0`, `pred_0`, ...
module Verifier.Template
  ( Template
  , defaultTemplate
  , readTemplate
  , toProofRequest
  , validRequest
  )
  where

import Prelude

import Credo.AnonCreds.ProofRequest
  ( PredicateType
  , ProofRequest
  , ValidProofRequest
  , attrGroup
  , predicate
  , restrictionFromObject
  , validateProofRequest
  )
import Data.Array (mapWithIndex)
import Data.Bifunctor (lmap)
import Data.Either (Either)
import Data.Foldable (intercalate)
import Data.Maybe (Maybe(..))
import Data.Tuple.Nested ((/\))
import Foreign.Object (Object)
import Foreign.Object as Object
import Yoga.JSON (readJSON)
import Yoga.JSON.Error (renderHumanError)

type Template =
  { name :: String
  , attributes :: Array { names :: Array String, restrictions :: Array (Object String) }
  , predicates ::
      Array
        { name :: String
        , p_type :: PredicateType
        , p_value :: Int
        , restrictions :: Array (Object String)
        }
  }

-- | Name from a BC Person credential (BC Wallet's government-issued identity credential).
defaultTemplate :: Template
defaultTemplate =
  { name: "BC Person name"
  , attributes:
      [ { names: [ "given_names", "family_name" ]
        , restrictions: [ Object.singleton "schema_name" "Person" ]
        }
      ]
  , predicates: []
  }

-- | Parse a template from JSON text. Errors are human-readable.
readTemplate :: String -> Either String Template
readTemplate = readJSON >>> lmap (intercalate "; " <<< map renderHumanError)

toProofRequest :: Template -> ProofRequest
toProofRequest t =
  { name: t.name
  , version: "1.0"
  , requestedAttributes: Object.fromFoldable $ t.attributes # mapWithIndex \i a ->
      ref "attr" i /\ attrGroup a.names (map restrictionFromObject a.restrictions)
  , requestedPredicates: Object.fromFoldable $ t.predicates # mapWithIndex \i p ->
      ref "pred" i /\ predicate p.name p.p_type p.p_value (map restrictionFromObject p.restrictions)
  , nonRevoked: Nothing
  }
  where
  ref prefix i = prefix <> "_" <> show i

-- | The template as a request ready to send, or every unsatisfiable restriction in it.
validRequest :: Template -> Either String ValidProofRequest
validRequest = lmap render <<< validateProofRequest <<< toProofRequest
  where
  render = intercalate "; " <<< map \c ->
    c.referent <> ": " <> c.key <> " cannot be all of " <> show c.values
