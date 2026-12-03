-- | Small HTTP client for the example apps' end-to-end tests.
module Web.Http (getJson, postJson, getText, postForm) where

import Prelude

import Effect.Aff (Aff)
import Effect.Uncurried (EffectFn1, EffectFn2, EffectFn3, runEffectFn1, runEffectFn2, runEffectFn3)
import Foreign (Foreign)
import Foreign.Object (Object)
import Promise (Promise)
import Promise.Aff (toAffE)
import Yoga.JSON (undefined)

foreign import requestJsonImpl ::
  EffectFn3 String String Foreign (Promise { status :: Int, body :: Foreign })
foreign import getTextImpl :: EffectFn1 String (Promise { status :: Int, body :: String })
foreign import postFormImpl ::
  EffectFn2 String (Object String) (Promise { status :: Int, location :: String })

getJson :: String -> Aff { status :: Int, body :: Foreign }
getJson url = toAffE (runEffectFn3 requestJsonImpl "GET" url undefined)

postJson :: String -> Foreign -> Aff { status :: Int, body :: Foreign }
postJson url body = toAffE (runEffectFn3 requestJsonImpl "POST" url body)

getText :: String -> Aff { status :: Int, body :: String }
getText = toAffE <<< runEffectFn1 getTextImpl

-- | Submit form fields; does not follow the redirect, so `location` is where the app sent the browser.
postForm :: String -> Object String -> Aff { status :: Int, location :: String }
postForm url fields = toAffE (runEffectFn2 postFormImpl url fields)
