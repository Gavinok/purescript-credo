-- | Pages of the issuer app: pure functions from domain values to `Page`.
module Issuer.View (FormState, formPage, issuancePage, notFoundPage) where

import Prelude

import Credo.AnonCreds.Issuer (Schema)
import Credo.DidComm.CredentialState (credentialStateToString)
import Credo.DidComm.Credentials (Outcome(..))
import Credo.Types (CredDefId(..), Url)
import Data.Foldable (for_)
import Data.Maybe (Maybe, fromMaybe, maybe)
import Foreign.Object (Object)
import Foreign.Object as Object
import Text.Smolder.HTML as H
import Text.Smolder.HTML.Attributes as A
import Text.Smolder.Markup (text, (!))
import Web.Page (Page, Tone(..), qrCode, status)
import Web.Qr (QrDataUrl)

-- | What the form shows: previously entered values and why they were rejected, if they were.
type FormState = { values :: Object String, error :: Maybe String }

formPage :: Schema -> CredDefId -> FormState -> Page
formPage schema (CredDefId credDefId) st =
  { title: "Issue a credential"
  , refresh: false
  , body: do
      H.h1 $ text "Issue a credential"
      H.p $ text (schema.name <> " " <> schema.version <> " · " <> credDefId)
      for_ st.error (status Bad)
      H.form ! A.method "post" ! A.action "/issuances" $ do
        for_ schema.attrNames \attr -> H.label do
          text attr
          H.input
            ! A.name attr
            ! A.value (fromMaybe "" (Object.lookup attr st.values))
            ! A.required "required"
        H.button ! A.type' "submit" $ text "Issue"
  }

-- | While the offer is pending: QR code to scan, reloading until the wallet answers.
issuancePage :: Maybe { qr :: QrDataUrl, url :: Url } -> Outcome -> Page
issuancePage invitation outcome =
  { title: "Issuance"
  , refresh: isPending
  , body: do
      H.h1 $ text "Issue a credential"
      when isPending $ for_ invitation \i -> do
        H.p $ text "Scan with BC Wallet: it connects and receives the offer in one step."
        qrCode i.qr i.url
      describe
      H.p $ H.a ! A.href "/" $ text "Issue another"
  }
  where
  isPending = case outcome of
    Pending _ -> true
    Issued -> false
    Declined -> false
    Abandoned _ -> false
  describe = case outcome of
    Pending s -> status Neutral ("Waiting for the wallet (" <> credentialStateToString s <> ")")
    Issued -> status Good "Issued ✔"
    Declined -> status Bad "Declined by the holder"
    Abandoned reason -> status Bad ("Abandoned" <> maybe "" (": " <> _) reason)

notFoundPage :: Page
notFoundPage = { title: "Not found", refresh: false, body: H.h1 (text "No such issuance") }
