-- | End-to-end: verifier app over HTTP + a plain-Credo holder playing the wallet.
module Test.Verifier.Main (main) where

import Prelude

import Credo.DidComm.Proofs (ProofProtocol(..))
import Credo.Testkit
  (makeRegistry, receiveInvitationUrl, respondToRequests, setupHolder, shutdownPeer)
import Credo.Types (CredDefId(..), Url(..))
import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.String (Pattern(..), contains)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (Aff, bracket, delay)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Foreign (Foreign)
import Foreign.Object (Object)
import Foreign.Object as Object
import Test.Spec (describe, it)
import Test.Spec.Assertions (fail, shouldEqual)
import Test.Spec.Reporter (consoleReporter)
import Test.Spec.Runner.Node (runSpecAndExitProcess')
import Test.Spec.Runner.Node.Config as Cfg
import Verifier.App (start, stop)
import Verifier.Template (validRequest)
import Web.Http (getJson, getText, postForm, postJson)
import Yoga.JSON (class ReadForeign, read, write)

type Status =
  { outcome :: String, presentation :: Maybe { revealedAttrGroups :: Object (Object String) } }

main :: Effect Unit
main = runSpecAndExitProcess' @Aff
    { defaultConfig: Cfg.defaultConfig { timeout = Just (Milliseconds 60000.0) }
    , parseCLIOptions: true
    }
    [ consoleReporter ]
  $ describe "verifier app" do
      it "verifies a wallet's presentation via the HTTP API" do
        registry <- liftEffect makeRegistry
        setup <- setupHolder
          { registry
          , issuerPort: 9202
          , holderPort: 9203
          , attributes: Object.fromHomogeneous { given_names: "Alice", family_name: "Smith" }
          }
        req <- liftEffect $ either throw pure $ validRequest
          { name: "e2e"
          , attributes:
              [ { names: [ "given_names", "family_name" ]
                , restrictions: [ Object.singleton "cred_def_id" (un CredDefId setup.credDefId) ]
                }
              ]
          , predicates: []
          }
        let
          cfg =
            { httpPort: 9210
            , didcommPort: 9211
            , publicUrl: "http://localhost:9211"
            , ledgers: []
            , registries: [ registry ]
            , request: req
            , protocol: V1Indy
            , storeKey: "test"
            , inMemory: true
            }
          base = "http://localhost:9210"
        bracket (start cfg) (\r -> stop r *> shutdownPeer setup.issuer *> shutdownPeer setup.holder)
          \_ -> bracket (liftEffect $ respondToRequests true setup.holder) liftEffect \_ -> do
            -- JSON API
            missing <- getJson (base <> "/api/verifications/nope")
            missing.status `shouldEqual` 404
            created <- postJson (base <> "/api/verifications") (write {})
              >>= _.body
              >>> decode @{ id :: String, invitationUrl :: String }
            receiveInvitationUrl (Url created.invitationUrl) setup.holder
            s <- poll (base <> "/api/verifications/" <> created.id) 40
            s.outcome `shouldEqual` "verified"
            (s.presentation <#> _.revealedAttrGroups) `shouldEqual` Just
              ( Object.singleton "attr_0"
                  (Object.fromHomogeneous { given_names: "Alice", family_name: "Smith" })
              )
            -- HTML pages
            home <- getText base
            home.body `shouldContain'` "e2e"
            submitted <- postForm (base <> "/verifications") Object.empty
            submitted.status `shouldEqual` 303
            pending <- getText (base <> submitted.location)
            pending.body `shouldContain'` "http-equiv=\"refresh\""
            pending.body `shouldContain'` "d_m="
            done <- getText (base <> "/verifications/" <> created.id)
            done.body `shouldContain'` "Verified"
            done.body `shouldContain'` "Smith"
            (getText (base <> "/verifications/nope") <#> _.status) >>= (_ `shouldEqual` 404)
  where
  poll :: String -> Int -> Aff Status
  poll url n = do
    s <- getJson url >>= _.body >>> decode @Status
    if s.outcome /= "pending"
    then pure s
    else if n <= 0
    then fail "still pending" *> pure s
    else delay (Milliseconds 250.0) *> poll url (n - 1)

shouldContain' :: String -> String -> Aff Unit
shouldContain' haystack needle =
  unless (contains (Pattern needle) haystack) $ fail ("expected page to contain " <> needle)

decode :: forall @a. ReadForeign a => Foreign -> Aff a
decode f = case read f of
  Right a -> pure a
  Left e -> liftEffect $ throw (show e)
