import { badRequest } from './errors.js';

const MUNICIPALITIES = ['Mambajao', 'Mahinog', 'Guinsiliban', 'Sagay', 'Catarman'];
const UNITS = ['kg', 'piece', 'bundle', 'liter', 'pack'];
const PRODUCT_STATUSES = ['draft', 'active', 'archived'];
const REVIEW_DECISIONS = ['approve', 'suspend'];
const ORDER_STATUSES = ['pending', 'confirmed', 'shipped', 'delivered', 'cancelled'];

const SLUG = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const ID36 = /^[A-Za-z0-9][A-Za-z0-9._-]{0,35}$/;
const MAX_PRICE_CENTAVOS = 100000000;
const MAX_STOCK = 1000000;

const text = (max, required = false) => ({ kind: 'string', max, required });
const oneOf = (values, required = false) => ({ kind: 'enum', values, required });
const ref = (required = false) => ({ kind: 'id', required });
const int = (min, max, required = false) => ({ kind: 'int', min, max, required });

const SPECS = {
  'profile.upsert': {
    displayName: text(60, true),
    phone: text(20),
    municipality: oneOf(MUNICIPALITIES),
    barangay: text(60),
    bio: text(500),
    avatarFileId: { kind: 'media' },
  },
  'store.create': {
    name: text(80, true),
    slug: { kind: 'slug', required: true },
    description: text(1000),
    municipality: oneOf(MUNICIPALITIES),
    address: text(200),
    phone: text(20),
    logoFileId: { kind: 'media' },
  },
  'store.update': {
    storeId: ref(true),
    name: text(80),
    description: text(1000),
    municipality: oneOf(MUNICIPALITIES),
    address: text(200),
    phone: text(20),
    logoFileId: { kind: 'media' },
  },
  'product.create': {
    storeId: ref(true),
    categoryId: ref(true),
    name: text(100, true),
    description: text(2000),
    priceCentavos: { kind: 'money', required: true },
    unit: oneOf(UNITS, true),
    stock: { kind: 'stock', required: true },
    imageIds: { kind: 'images' },
  },
  'product.update': {
    productId: ref(true),
    categoryId: ref(),
    name: text(100),
    description: text(2000),
    priceCentavos: { kind: 'money' },
    unit: oneOf(UNITS),
    stock: { kind: 'stock' },
    imageIds: { kind: 'images' },
  },
  'product.setStatus': {
    productId: ref(true),
    status: oneOf(PRODUCT_STATUSES, true),
  },
  'product.list': {
    limit: int(1, 100),
    offset: int(0, 100000),
    categoryId: ref(),
    storeId: ref(),
  },
  'product.get': {
    productId: ref(true),
  },
  'store.review': {
    storeId: ref(true),
    decision: oneOf(REVIEW_DECISIONS, true),
  },
  'order.create': {
    storeId: ref(true),
    items: { kind: 'orderItems', required: true },
    deliveryAddress: text(300),
    municipality: oneOf(MUNICIPALITIES),
    notes: text(500),
    idempotencyKey: text(64),
  },
  'order.get': {
    orderId: ref(true),
  },
  'order.listMine': {
    limit: int(1, 100),
    offset: int(0, 100000),
  },
  'order.listForStore': {
    storeId: ref(true),
    limit: int(1, 100),
    offset: int(0, 100000),
  },
  'order.listAll': {
    status: oneOf(ORDER_STATUSES),
    limit: int(1, 100),
    offset: int(0, 100000),
  },
  'order.confirm': {
    orderId: ref(true),
  },
  'order.ship': {
    orderId: ref(true),
  },
  'order.deliver': {
    orderId: ref(true),
  },
  'order.cancel': {
    orderId: ref(true),
    reason: text(200),
  },
};

function check(key, rule, value) {
  switch (rule.kind) {
    case 'string':
      if (typeof value !== 'string') badRequest(`${key}_must_be_string`);
      if (value.length > rule.max) badRequest(`${key}_too_long`);
      if (rule.required && value.trim().length === 0) badRequest(`missing_field:${key}`);
      return value;
    case 'enum':
      if (!rule.values.includes(value)) badRequest(`${key}_invalid`);
      return value;
    case 'slug':
      if (typeof value !== 'string' || value.length > 80 || !SLUG.test(value)) {
        badRequest('slug_invalid');
      }
      return value;
    case 'id':
      if (typeof value !== 'string' || !ID36.test(value)) badRequest(`${key}_invalid`);
      return value;
    case 'money':
      if (!Number.isInteger(value) || value < 0 || value > MAX_PRICE_CENTAVOS) {
        badRequest('priceCentavos_invalid');
      }
      return value;
    case 'stock':
      if (!Number.isInteger(value) || value < 0 || value > MAX_STOCK) badRequest('stock_invalid');
      return value;
    case 'images':
      if (!Array.isArray(value) || value.length > 6) badRequest('imageIds_invalid');
      for (const id of value) {
        if (typeof id !== 'string' || !ID36.test(id)) badRequest('imageIds_invalid');
      }
      return value;
    case 'media':
      // Media references arrive with the R2 work (step 5); M1 must not store dangling file IDs.
      if (value !== null) badRequest('media_not_supported_in_m1');
      return null;
    case 'int':
      if (!Number.isInteger(value) || value < (rule.min ?? 0) || value > (rule.max ?? Number.MAX_SAFE_INTEGER)) {
        badRequest(`${key}_invalid`);
      }
      return value;
    case 'orderItems':
      if (!Array.isArray(value) || value.length === 0 || value.length > 50) badRequest('items_invalid');
      return value.map((item) => {
        if (item === null || typeof item !== 'object' || Array.isArray(item)) badRequest('items_invalid');
        const productId = item.productId;
        const quantity = item.quantity;
        if (typeof productId !== 'string' || !ID36.test(productId)) badRequest('items_invalid');
        if (!Number.isInteger(quantity) || quantity < 1) badRequest('items_invalid');
        return { productId, quantity };
      });
    default:
      badRequest('unknown_rule');
  }
}

export function validate(action, data, { partial = false, allowEmpty = false } = {}) {
  const spec = SPECS[action];
  if (!spec) badRequest('unknown_action');
  if (data === null || typeof data !== 'object' || Array.isArray(data)) {
    badRequest('data_must_be_object');
  }

  for (const key of Object.keys(data)) {
    if (!Object.hasOwn(spec, key)) badRequest(`field_not_allowed:${key}`);
  }

  const clean = {};
  let provided = 0;

  for (const [key, rule] of Object.entries(spec)) {
    const value = data[key];
    if (value === undefined) {
      // Ids are always required; other required fields only when creating.
      if (rule.required && (rule.kind === 'id' || !partial)) badRequest(`missing_field:${key}`);
      continue;
    }
    // Ids identify the document; they are not an update by themselves.
    if (rule.kind !== 'id') provided += 1;
    clean[key] = check(key, rule, value);
  }

  if (!allowEmpty && provided === 0) badRequest('no_fields_to_update');
  return clean;
}
