// Small HTTP client used by the example apps' end-to-end tests.

export const requestJsonImpl = async (method: string, url: string, body: unknown): Promise<{ status: number; body: unknown }> => {
  const res = await fetch(url, {
    method,
    ...(body === undefined ? {} : { headers: { "content-type": "application/json" }, body: JSON.stringify(body) }),
  });
  return { status: res.status, body: await res.json() };
};

export const getTextImpl = async (url: string): Promise<{ status: number; body: string }> => {
  const res = await fetch(url);
  return { status: res.status, body: await res.text() };
};

/** Submit an HTML form (urlencoded) without following the redirect. */
export const postFormImpl = async (url: string, fields: Record<string, string>): Promise<{ status: number; location: string }> => {
  const res = await fetch(url, { method: "POST", body: new URLSearchParams(fields), redirect: "manual" });
  return { status: res.status, location: res.headers.get("location") ?? "" };
};
