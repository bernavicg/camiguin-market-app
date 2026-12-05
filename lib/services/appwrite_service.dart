import 'dart:io';

import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;

import '../models/product.dart';

const _endpoint = 'https://sgp.cloud.appwrite.io/v1';
const _projectId = '6b1155dc0036000f2be2';
const _databaseId = 'market';

/// Storage bucket that holds product photos.
const _bucketId = '6b12af51003368c11070';

class AppwriteService {
  late final Client _client;
  late final Account _account;
  late final Databases _databases;
  late final Storage _storage;

  /// When true, the Appwrite client is initialized on first use rather than
  /// in the constructor. This allows constructing the service in environments
  /// where platform channels (e.g. path_provider) are not available, such as
  /// widget tests.
  bool _initialized = false;

  AppwriteService() {
    _client = Client()
      ..setEndpoint(_endpoint)
      ..setProject(_projectId);
    _account = Account(_client);
    _databases = Databases(_client);
    _storage = Storage(_client);
  }

  /// Initialize the client (platform channels, cookies, device info).
  ///
  /// Safe to call multiple times; only the first call does work. In test
  /// environments where the platform is unavailable this is skipped.
  Future<void> init() async {
    if (_initialized) return;
    // The Appwrite ClientIO.init() calls getApplicationDocumentsDirectory(),
    // which requires platform channels. In tests, skip this gracefully.
    try {
      await (_client as dynamic).init();
    } catch (_) {
      // Platform channels unavailable (e.g. widget tests); continue.
    }
    _initialized = true;
  }

  /// Sign in with email and password.
  Future<models.Session> login(String email, String password) async {
    return await _account.createEmailPasswordSession(
      email: email,
      password: password,
    );
  }

  /// Register a new account with email and password, then sign it in.
  Future<models.User> register(String email, String password) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final user = await _account.create(
      userId: id,
      email: email,
      password: password,
      name: _displayName(email),
    );
    // Current Appwrite versions no longer start a session on account creation.
    await login(email, password);
    return user;
  }

  /// A display name for [email]; Appwrite requires 1-128 characters.
  static String _displayName(String email) {
    final local = email.split('@').first.trim();
    if (local.isEmpty) return 'Shopper';
    return local.length <= 128 ? local : local.substring(0, 128);
  }

  /// Clear the local session.
  Future<void> logout() async {
    await _account.deleteSession(sessionId: 'current');
  }

  /// Retrieve the currently logged-in user, or null when there is no session.
  Future<models.User?> getCurrentUser() async {
    try {
      return await _account.get();
    } on AppwriteException catch (_) {
      // Appwrite throws (e.g. 401) instead of returning null without a session.
      return null;
    }
  }

  /// Update the signed-in user's profile displayName.
  ///
  /// Returns true on success, false on failure (e.g. no session, no profile row).
  Future<bool> updateProfileDisplayName(String displayName) async {
    try {
      final user = await getCurrentUser();
      if (user == null) return false;
      final docs = await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'profiles',
        queries: [Query.equal('userId', user.$id), Query.limit(1)],
      );
      if (docs.documents.isEmpty) {
        // No profile row yet; create it.
        await ensureProfile(user);
      }
      // Find the document ID to update.
      final updatedDocs = await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'profiles',
        queries: [Query.equal('userId', user.$id), Query.limit(1)],
      );
      if (updatedDocs.documents.isEmpty) return false;
      final docId = updatedDocs.documents.first.$id;
      await _databases.updateDocument(
        databaseId: _databaseId,
        collectionId: 'profiles',
        documentId: docId,
        data: {'displayName': displayName},
      );
      return true;
    } on AppwriteException catch (error) {
      if (error.code == 404) {
        // Document doesn't exist yet; create it instead.
        final user = await getCurrentUser();
        if (user != null) {
          await ensureProfile(user);
          // Retry the update after ensuring the profile exists — use a loop guard
          // to prevent recursive loops (max 3 attempts).
          for (int i = 0; i < 3; i++) {
            final retryDocs = await _databases.listDocuments(
              databaseId: _databaseId,
              collectionId: 'profiles',
              queries: [Query.equal('userId', user.$id), Query.limit(1)],
            );
            if (retryDocs.documents.isNotEmpty) {
              final retryDocId = retryDocs.documents.first.$id;
              await _databases.updateDocument(
                databaseId: _databaseId,
                collectionId: 'profiles',
                documentId: retryDocId,
                data: {'displayName': displayName},
              );
              return true;
            }
          }
          return false;
        }
      }
      return false;
    }
  }

  /// Create the signed-in user's `profiles` document when it is missing.
  ///
  /// Registering only creates the Appwrite account, but the app lists users
  /// from the `profiles` collection, so without a document the account is
  /// invisible in Admin → Users. The `userId` attribute is unique, so a
  /// concurrent creation (race) is treated as success rather than an error.
  ///
  /// Throws on failure so callers can surface it; never call this from a path
  /// that must stay signed in without catching the error.
  Future<void> ensureProfile(models.User user) async {
    final existing = await _databases.listDocuments(
      databaseId: _databaseId,
      collectionId: 'profiles',
      queries: [Query.equal('userId', user.$id), Query.limit(1)],
    );
    if (existing.documents.isNotEmpty) return;
    try {
      await _databases.createDocument(
        databaseId: _databaseId,
        collectionId: 'profiles',
        documentId: ID.unique(),
        data: {
          'userId': user.$id,
          'displayName': user.name.isEmpty ? _displayName(user.email) : user.name,
        },
        permissions: [
          Permission.read(Role.users()),
          Permission.read(Role.user(user.$id)),
          Permission.update(Role.user(user.$id)),
        ],
      );
    } on AppwriteException catch (error) {
      // 409 = another call created it first (race); anything else is real.
      if (error.code != 409) rethrow;
    }
  }

  /// --- Storage ---

  /// Public URL for a file in the product image bucket.
  static String imageUrl(String fileId) =>
      '$_endpoint/storage/buckets/$_bucketId/files/$fileId/view?project=$_projectId';

  /// Upload a product photo for the signed-in seller; returns the file id to
  /// store in `products.imageIds`.
  Future<String> uploadProductImage(File file) async {
    try {
      final result = await _storage.createFile(
        bucketId: _bucketId,
        fileId: ID.unique(),
        file: InputFile.fromPath(
          path: file.path,
          filename: file.path.split('/').last,
        ),
      );
      return result.$id;
    } catch (e) {
      throw Exception('Failed to upload image: $e');
    }
  }

  /// --- Database helpers (DB 'market'; collections: products, profiles, orders) ---

  /// List products from the Appwrite DB.
  Future<List> getProducts() async {
    try {
      final result = await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'products',
      );
      return result.documents;
    } catch (e) {
      throw Exception('Failed to fetch products: $e');
    }
  }

  /// Products mapped to the app's [Product] model, newest first.
  ///
  /// The stored schema uses `priceCentavos` and `imageIds`; store and category
  /// names are resolved so cards can show a seller and a category.
  Future<List<Product>> getProductModels({int limit = 60}) async {
    try {
      final results = await Future.wait([
        _databases.listDocuments(
          databaseId: _databaseId,
          collectionId: 'products',
          queries: [Query.orderDesc('\$createdAt'), Query.limit(limit)],
        ),
        _databases.listDocuments(
          databaseId: _databaseId,
          collectionId: 'stores',
          queries: [Query.limit(100)],
        ),
        _databases.listDocuments(
          databaseId: _databaseId,
          collectionId: 'categories',
          queries: [Query.limit(100)],
        ),
      ]);

      final stores = <String, Map<String, dynamic>>{
        for (final store in results[1].documents) store.$id: store.data,
      };
      final categories = <String, Map<String, dynamic>>{
        for (final category in results[2].documents)
          category.$id: category.data,
      };

      return results[0].documents.map((doc) {
        final data = doc.data;
        final store = stores[data['storeId']] ?? <String, dynamic>{};
        final category = categories[data['categoryId']] ?? <String, dynamic>{};
        final imageIds =
            (data['imageIds'] as List?)?.whereType<String>().toList() ??
                const <String>[];
        final storeName = store['name']?.toString() ?? 'Camiguin seller';
        return Product(
          id: doc.$id,
          name: data['name']?.toString() ?? 'Unnamed product',
          description: data['description']?.toString() ?? '',
          price: ((data['priceCentavos'] as num?)?.toDouble() ?? 0) / 100,
          unit: data['unit']?.toString() ?? 'pc',
          stock: (data['stock'] as num?)?.toInt() ?? 0,
          category: category['name']?.toString() ?? 'Others',
          sellerId: store['ownerId']?.toString() ?? '',
          sellerName: storeName,
          storeId: data['storeId']?.toString() ?? '',
          storeName: storeName,
          imageUrls: imageIds.map(AppwriteService.imageUrl).toList(),
        );
      }).toList();
    } catch (e) {
      throw Exception('Failed to fetch products: $e');
    }
  }

  /// List categories, ordered the way they are shown in the app.
  Future<List<models.Document>> getCategories() async {
    try {
      return (await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'categories',
        queries: [Query.orderAsc('sortOrder'), Query.limit(100)],
      ))
          .documents;
    } catch (e) {
      throw Exception('Failed to fetch categories: $e');
    }
  }

  /// List stores, optionally filtered by review status.
  Future<List<models.Document>> getStores({String? status}) async {
    try {
      return (await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'stores',
        queries: [
          if (status != null) Query.equal('status', status),
          Query.limit(100),
        ],
      ))
          .documents;
    } catch (e) {
      throw Exception('Failed to fetch stores: $e');
    }
  }

  /// The signed-in seller's store, created on first use when missing.
  ///
  /// Products must belong to a store, and a new seller has none yet, so the
  /// Seller Center calls this before saving a product.
  Future<models.Document> ensureMyStore() async {
    final user = await getCurrentUser();
    if (user == null) {
      throw Exception('Please sign in again to manage your store.');
    }
    final existing = await _databases.listDocuments(
      databaseId: _databaseId,
      collectionId: 'stores',
      queries: [Query.equal('ownerId', user.$id), Query.limit(1)],
    );
    if (existing.documents.isNotEmpty) return existing.documents.first;

    final profiles = await _databases.listDocuments(
      databaseId: _databaseId,
      collectionId: 'profiles',
      queries: [Query.equal('userId', user.$id), Query.limit(1)],
    );
    final rawName = profiles.documents.isNotEmpty
        ? profiles.documents.first.data['displayName']?.toString() ?? ''
        : '';
    final storeName =
        rawName.trim().isEmpty ? 'My Camiguin Store' : '${rawName.trim()} Store';

    return await _databases.createDocument(
      databaseId: _databaseId,
      collectionId: 'stores',
      documentId: ID.unique(),
      data: {
        'ownerId': user.$id,
        'name': storeName.length > 80 ? storeName.substring(0, 80) : storeName,
        'slug': 'store-${user.$id}',
        'status': 'pending',
      },
      permissions: [
        Permission.read(Role.any()),
        Permission.update(Role.user(user.$id)),
        Permission.delete(Role.user(user.$id)),
      ],
    );
  }

  /// List users from the Appwrite DB (profiles collection).
  Future<List> getUsers() async {
    try {
      final result = await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'profiles',
      );
      return result.documents;
    } catch (e) {
      throw Exception('Failed to fetch users: $e');
    }
  }

  /// List orders from the Appwrite DB.
  Future<List> getOrders() async {
    try {
      final result = await _databases.listDocuments(
        databaseId: _databaseId,
        collectionId: 'orders',
      );
      return result.documents;
    } catch (e) {
      throw Exception('Failed to fetch orders: $e');
    }
  }

  /// Create a product document for the signed-in seller.
  ///
  /// Prices are stored in centavos and photos as Appwrite file ids, matching
  /// the live `products` collection schema.
  Future<models.Document> createProduct({
    required String name,
    required double price,
    required String description,
    required int stock,
    required String unit,
    required String storeId,
    required String categoryId,
    List<String> imageIds = const [],
  }) async {
    try {
      final user = await getCurrentUser();
      return await _databases.createDocument(
        databaseId: _databaseId,
        collectionId: 'products',
        documentId: ID.unique(),
        data: {
          'name': name,
          'description': description,
          'priceCentavos': (price * 100).round(),
          'unit': unit,
          'stock': stock,
          'status': 'active',
          'storeId': storeId,
          'categoryId': categoryId,
          'imageIds': imageIds,
        },
        permissions: [
          Permission.read(Role.any()),
          if (user != null) ...[
            Permission.update(Role.user(user.$id)),
            Permission.delete(Role.user(user.$id)),
          ],
        ],
      );
    } catch (e) {
      throw Exception('Failed to create product: $e');
    }
  }

  /// Update a product document.
  Future<void> updateProduct(String productId, Map<String, dynamic> data) async {
    try {
      await _databases.updateDocument(
        databaseId: _databaseId,
        collectionId: 'products',
        documentId: productId,
        data: data,
      );
    } catch (e) {
      throw Exception('Failed to update product: $e');
    }
  }

  /// Delete a product document.
  Future<void> deleteProduct(String productId) async {
    try {
      await _databases.deleteDocument(
        databaseId: _databaseId,
        collectionId: 'products',
        documentId: productId,
      );
    } catch (e) {
      throw Exception('Failed to delete product: $e');
    }
  }

  /// Create an order document.
  Future<models.Document> createOrder({
    required String buyerId,
    required List<String> productIds,
    required double total,
    String status = 'pending',
  }) async {
    try {
      return await _databases.createDocument(
        databaseId: _databaseId,
        collectionId: 'orders',
        documentId: ID.unique(),
        data: {
          'buyerId': buyerId,
          'productIds': productIds,
          'total': total,
          'status': status,
        },
      );
    } catch (e) {
      throw Exception('Failed to create order: $e');
    }
  }
}
