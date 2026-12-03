-- | Server-rendered pages for the example apps. Views are pure functions returning `Page`;
-- | text and attributes are escaped by open-smolder. No client-side JavaScript.
module Web.Page (Page, Tone(..), render, status, qrCode, sendPage, redirect) where

import Prelude

import Credo.Types (Url(..))
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Text.Smolder.HTML as H
import Text.Smolder.HTML.Attributes as A
import Text.Smolder.Markup (Markup, text, (!))
import Text.Smolder.Renderer.String as Smolder
import Web.Qr (QrDataUrl(..))
import Yoga.Fastify.Fastify (FastifyReply, StatusCode(..))
import Yoga.Fastify.Fastify as F
import Yoga.JSON (write)

-- | A full page. With `refresh`, the browser reloads it every 2 s (used while waiting on a wallet).
type Page = { title :: String, refresh :: Boolean, body :: Markup Unit }

render :: Page -> String
render p = "<!doctype html>\n" <> Smolder.render do
  H.html do
    H.head do
      H.meta ! A.charset "utf-8"
      when p.refresh $ H.meta ! A.httpEquiv "refresh" ! A.content "2"
      H.title $ text p.title
      H.style $ text css
    H.body p.body

css :: String
css = """body{font-family:system-ui,sans-serif;max-width:40rem;margin:2rem auto;padding:0 1rem}
label{display:block;margin:.5rem 0} input{width:100%;padding:.3rem;box-sizing:border-box}
img{width:20rem;image-rendering:pixelated} table{border-collapse:collapse} td{padding:.2rem .6rem}
.good{color:#080}.bad{color:#b00}"""

data Tone = Good | Bad | Neutral

-- | A status line, coloured by tone.
status :: Tone -> String -> Markup Unit
status tone msg = H.p ! A.className (toneClass tone) $ text msg
  where
  toneClass = case _ of
    Good -> "good"
    Bad -> "bad"
    Neutral -> ""

-- | QR code plus the same invitation as a link (for wallets on the same device).
qrCode :: QrDataUrl -> Url -> Markup Unit
qrCode (QrDataUrl png) (Url url) = do
  H.p $ H.img ! A.src png ! A.alt "QR code"
  H.p $ H.a ! A.href url $ text "invitation link"

sendPage :: Int -> Page -> FastifyReply -> Aff Unit
sendPage code p reply = do
  _ <- liftEffect
    $ F.status (StatusCode code) reply
    >>= F.header "content-type" "text/html; charset=utf-8"
  F.send (write $ render p) reply

-- | `303 See Other`: after a form POST, send the browser to a page it can reload safely.
redirect :: String -> FastifyReply -> Aff Unit
redirect location reply = do
  _ <- liftEffect $ F.status (StatusCode 303) reply >>= F.header "location" location
  F.send (write "") reply
