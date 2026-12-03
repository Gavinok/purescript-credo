module Verifier.Page (page) where

page :: String
page =
  """<!doctype html>
<html><head><meta charset="utf-8"><title>PureScript Credo verifier</title>
<style>
 body{font-family:system-ui,sans-serif;max-width:40rem;margin:2rem auto;padding:0 1rem}
 img{width:20rem;image-rendering:pixelated} pre{background:#f4f4f4;padding:1rem;overflow:auto}
 .ok{color:#080}.bad{color:#b00}
</style></head>
<body>
<h1>Verify a credential</h1>
<p>Scan with BC Wallet. The request is defined by the verifier's proof request template.</p>
<button id="go">New verification</button>
<div id="out"></div>
<script>
const out = document.getElementById("out");
let timer;
document.getElementById("go").onclick = async () => {
  clearInterval(timer);
  const v = await (await fetch("/verifications", { method: "POST" })).json();
  out.innerHTML = `<p><img src="${v.qr}" alt="QR"></p><p><a href="${v.invitationUrl}">invitation link</a></p><p id="st">waiting…</p><pre id="res"></pre>`;
  timer = setInterval(async () => {
    const s = await (await fetch("/verifications/" + v.id)).json();
    const st = document.getElementById("st");
    st.textContent = s.state + (s.isVerified === true ? " ✔ verified" : s.isVerified === false ? " ✘ NOT verified" : "");
    st.className = s.isVerified ? "ok" : s.isVerified === false || s.state === "abandoned" || s.state === "declined" ? "bad" : "";
    if (s.presentation || s.errorMessage) document.getElementById("res").textContent = JSON.stringify(s.presentation ?? s.errorMessage, null, 2);
    if (["done", "abandoned", "declined"].includes(s.state)) clearInterval(timer);
  }, 1500);
};
</script>
</body></html>
"""
