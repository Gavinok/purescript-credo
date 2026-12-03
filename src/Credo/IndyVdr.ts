export const fetchTextImpl = async (url: string): Promise<string> => {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`GET ${url}: ${res.status} ${res.statusText}`);
  return res.text();
};

/** BCovrin Test lets anyone register an endorser DID from a seed. Returns the unqualified DID. */
export const registerBcovrinDidImpl = async ({ seed, alias }: { seed: string; alias: string }): Promise<string> => {
  const res = await fetch("https://test.bcovrin.vonx.io/register", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ seed, alias, role: "ENDORSER" }),
  });
  if (!res.ok) throw new Error(`BCovrin register: ${res.status} ${await res.text()}`);
  const body = (await res.json()) as { did?: string };
  if (!body.did) throw new Error(`BCovrin register: no did in ${JSON.stringify(body)}`);
  return body.did;
};
