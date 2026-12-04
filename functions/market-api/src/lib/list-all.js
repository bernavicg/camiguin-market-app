import { Query } from 'node-appwrite';

const PAGE_SIZE = 100;

/**
 * Reads every page. Appwrite caps a single `listDocuments` call, so an update that matters for
 * security (like hiding a suspended store's products) must not stop after the first page.
 */
export async function listAll(databases, database, collection, queries = []) {
  const documents = [];

  for (let offset = 0; ; offset += PAGE_SIZE) {
    const page = await databases.listDocuments(database, collection, [
      ...queries,
      Query.limit(PAGE_SIZE),
      Query.offset(offset),
    ]);

    documents.push(...page.documents);
    if (page.documents.length < PAGE_SIZE) break;
  }

  return documents;
}
