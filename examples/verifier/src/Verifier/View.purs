-- | Pages of the verifier app: pure functions from domain values to `Page`.
module Verifier.View (homePage, verificationPage, notFoundPage) where

import Prelude

import Credo.DidComm.ProofState (proofStateToString)
import Credo.DidComm.Proofs (Outcome(..), Presentation)
import Credo.Types (Url)
import Data.Foldable (for_)
import Data.Maybe (Maybe, maybe)
import Data.Tuple (Tuple(..))
import Foreign.Object as Object
import Text.Smolder.HTML as H
import Text.Smolder.HTML.Attributes as A
import Text.Smolder.Markup (Markup, text, (!))
import Web.Page (Page, Tone(..), qrCode, status)
import Web.Qr (QrDataUrl)

homePage :: String -> Page
homePage requestName =
  { title: "Verify a credential"
  , refresh: false
  , body: do
      H.h1 $ text "Verify a credential"
      H.p $ text ("Request: " <> requestName)
      H.form
        ! A.method "post"
        ! A.action "/verifications"
        $ H.button
        ! A.type' "submit"
        $ text "New verification"
  }

-- | While pending: QR code to scan, reloading until the wallet answers. Revealed data only when verified.
verificationPage :: Maybe { qr :: QrDataUrl, url :: Url } -> Outcome -> Page
verificationPage invitation outcome =
  { title: "Verification"
  , refresh: isPending
  , body: do
      H.h1 $ text "Verify a credential"
      when isPending $ for_ invitation \i -> do
        H.p $ text "Scan with BC Wallet and share the requested information."
        qrCode i.qr i.url
      describe
      H.p $ H.a ! A.href "/" $ text "Start again"
  }
  where
  isPending = case outcome of
    Pending _ -> true
    Verified _ -> false
    Rejected _ -> false
    Declined -> false
    Abandoned _ -> false
  describe = case outcome of
    Pending s -> status Neutral ("Waiting for the wallet (" <> proofStateToString s <> ")")
    Verified presentation -> status Good "Verified ✔" *> revealed presentation
    Rejected reason -> status Bad ("Not verified" <> maybe "" (": " <> _) reason)
    Declined -> status Bad "Declined by the holder"
    Abandoned reason -> status Bad ("Abandoned" <> maybe "" (": " <> _) reason)

revealed :: Presentation -> Markup Unit
revealed p = H.table do
  for_ (Object.toUnfoldable p.revealedAttrs :: Array _) \(Tuple k v) -> row k v
  for_ (Object.toUnfoldable p.revealedAttrGroups :: Array _) \(Tuple _ group) ->
    for_ (Object.toUnfoldable group :: Array _) \(Tuple k v) -> row k v
  for_ p.predicates \ref -> row ref "proven ✔"
  where
  row k v = H.tr do
    H.td $ text k
    H.td $ text v

notFoundPage :: Page
notFoundPage = { title: "Not found", refresh: false, body: H.h1 (text "No such verification") }
