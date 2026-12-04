import { Account, Client } from 'node-appwrite';

/** Resolves the caller from `x-appwrite-user-jwt`. The user-id header is only a logged hint and never authorizes. */
export async function resolveCaller({ headers = {}, endpoint, projectId, log }) {
  const hint = headers['x-appwrite-user-id'] ?? '';
  if (log) log(`caller hint (not trusted): ${hint || 'none'}`);

  const jwt = headers['x-appwrite-user-jwt'] ?? '';
  if (!jwt) return null;

  const client = new Client().setEndpoint(endpoint).setProject(projectId).setJWT(jwt);

  try {
    const user = await new Account(client).get();
    return { id: user.$id, labels: Array.isArray(user.labels) ? user.labels : [] };
  } catch {
    return null;
  }
}
