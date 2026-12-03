-- | End-to-end: issuer app over HTTP + a plain-Credo holder playing the wallet.
module Test.Issuer.Main (main) where

import Prelude

import Credo.DidComm.Credentials (CredentialProtocol(..))
import Credo.Testkit
  (holderCredentials, makeHolder, makeRegistry, receiveInvitationUrl, shutdownPeer)
import Credo.Types (Did(..), Url(..))
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.String (Pattern(..), contains)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (Aff, bracket, delay)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Foreign (Foreign)
import Foreign.Object as Object
import Issuer.App (IssuerDid(..), start, stop)
import Test.Spec (describe, it)
import Test.Spec.Assertions (fail, shouldEqual)
import Test.Spec.Reporter (consoleReporter)
import Test.Spec.Runner.Node (runSpecAndExitProcess')
import Test.Spec.Runner.Node.Config as Cfg
import Web.Http (getJson, getText, postForm, postJson)
import Yoga.JSON (class ReadForeign, read, write)

main :: Effect Unit
main = runSpecAndExitProcess' @Aff
    { defaultConfig: Cfg.defaultConfig { timeout = Just (Milliseconds 90000.0) }
    , parseCLIOptions: true
    }
    [ consoleReporter ]
  $ describe "issuer app" do
      it "issues a credential to a wallet via the JSON API and the HTML pages" do
        registry <- liftEffect makeRegistry
        let
          cfg =
            { httpPort: 9310
            , didcommPort: 9311
            , publicUrl: "http://localhost:9311"
            , ledgers: []
            , registries: [ registry ]
            , issuerDid: UseDid (Did "did:indy:bcovrin:test:LjgpST2rjsoxYegQDRm7EL")
            , schema: { name: "e2e", version: "1.0", attrNames: [ "given_names", "family_name" ] }
            , credDefTag: "default"
            , protocol: V1Indy
            , storeKey: "test"
            , inMemory: true
            }
          base = "http://localhost:9310"
          attributes = Object.fromHomogeneous { given_names: "Alice", family_name: "Smith" }
        holder <- makeHolder { registry, port: 9303 }
        bracket (start cfg) (\r -> stop r *> shutdownPeer holder) \running -> do
          -- JSON API
          bad <-
            postJson (base <> "/api/issuances") (write { attributes: Object.singleton "nope" "x" })
          bad.status `shouldEqual` 400
          created <- postJson (base <> "/api/issuances") (write { attributes })
            >>= _.body
            >>> decode @{ id :: String, invitationUrl :: String }
          receiveInvitationUrl (Url created.invitationUrl) holder
          stage <- poll (base <> "/api/issuances/" <> created.id) 80
          stage `shouldEqual` "issued"
          creds <- holderCredentials holder
          creds `shouldEqual` [ { credentialDefinitionId: running.credDefId, attributes } ]
          -- HTML pages
          form <- getText base
          form.status `shouldEqual` 200
          form.body `shouldContain'` "name=\"family_name\""
          rejected <- postForm (base <> "/issuances") (Object.singleton "given_names" "Bob")
          rejected.status `shouldEqual` 400
          submitted <- postForm (base <> "/issuances") attributes
          submitted.status `shouldEqual` 303
          pending <- getText (base <> submitted.location)
          pending.body `shouldContain'` "http-equiv=\"refresh\""
          pending.body `shouldContain'` "/invitations/"
          done <- getText (base <> "/issuances/" <> created.id)
          done.body `shouldContain'` "Issued"
          missing <- getText (base <> "/issuances/nope")
          missing.status `shouldEqual` 404
  where
  poll :: String -> Int -> Aff String
  poll url n = do
    { stage } <- getJson url >>= _.body >>> decode @{ stage :: String }
    if stage /= "pending"
    then pure stage
    else if n <= 0
    then fail ("still " <> stage) *> pure stage
    else delay (Milliseconds 250.0) *> poll url (n - 1)

shouldContain' :: String -> String -> Aff Unit
shouldContain' haystack needle =
  unless (contains (Pattern needle) haystack) $ fail ("expected page to contain " <> needle)

decode :: forall @a. ReadForeign a => Foreign -> Aff a
decode f = case read f of
  Right a -> pure a
  Left e -> liftEffect $ throw (show e)
