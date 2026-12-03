export const requestImpl = async (method: string, url: string): Promise<{ status: number; body: unknown }> => {
  const res = await fetch(url, { method });
  return { status: res.status, body: await res.json() };
};
