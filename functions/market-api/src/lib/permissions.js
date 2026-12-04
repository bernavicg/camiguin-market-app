import { Permission, Role } from 'node-appwrite';

const ADMIN = [
  Permission.read(Role.label('admin')),
  Permission.update(Role.label('admin')),
];

/** Owner + admins only: drafts, profiles, pending and suspended stores. */
export const privateDoc = (userId) => [
  Permission.read(Role.user(userId)),
  Permission.update(Role.user(userId)),
  ...ADMIN,
];

/** Publicly readable, but only the owner (and admins) may change it. */
export const publicDoc = (userId) => [
  Permission.read(Role.any()),
  Permission.update(Role.user(userId)),
  ...ADMIN,
];
