import process from 'node:process';
import { Client, Databases, ID, Permission, Query, Role } from 'node-appwrite';

const ENDPOINT = process.env.APPWRITE_ENDPOINT;
const PROJECT_ID = process.env.APPWRITE_PROJECT_ID;
const API_KEY = process.env.APPWRITE_API_KEY;

if (!ENDPOINT || !PROJECT_ID || !API_KEY) {
  console.error(
    'seed-categories: set APPWRITE_ENDPOINT, APPWRITE_PROJECT_ID and APPWRITE_API_KEY (see .env.example)',
  );
  process.exit(1);
}

const CATEGORIES = [
  ['Vegetables', 'vegetables', 1],
  ['Fruit', 'fruit', 2],
  ['Seafood', 'seafood', 3],
  ['Rice & grains', 'rice-grains', 4],
  ['Native delicacies', 'native-delicacies', 5],
  ['Livestock & poultry', 'livestock-poultry', 6],
  ['Handicrafts', 'handicrafts', 7],
];

const client = new Client().setEndpoint(ENDPOINT).setProject(PROJECT_ID).setKey(API_KEY);
const databases = new Databases(client);

let created = 0;

for (const [name, slug, sortOrder] of CATEGORIES) {
  const existing = await databases.listDocuments('market', 'categories', [
    Query.equal('slug', slug),
    Query.limit(1),
  ]);

  if (existing.documents.length > 0) {
    console.log(`skip ${slug} (already there)`);
    continue;
  }

  await databases.createDocument(
    'market',
    'categories',
    ID.unique(),
    { name, slug, sortOrder },
    [Permission.read(Role.any())],
  );

  created += 1;
  console.log(`created ${slug}`);
}

console.log(`seed-categories: ${created} created, ${CATEGORIES.length - created} already present`);
