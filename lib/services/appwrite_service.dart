import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;

const _endpoint = 'https://sgp.cloud.appwrite.io/v1';
const _projectId = '6b1155dc0036000f2be2';

class AppwriteService {
  late final Client _client;
  late final Account _account;
  late final Databases _databases;

  AppwriteService() {
    _client = Client()
      ..setEndpoint(_endpoint)
      ..setProject(_projectId);
    _account = Account(_client);
    _databases = Databases(_client);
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
      final user = await _account.get();
      await _ensureProfile(user);
      return user;
    } catch (_) {
      // Appwrite throws (e.g. 401) instead of returning null without a session.
      return null;
    }
  }

  /// The error from the last failed `profiles` document creation, if any.
  ///
  /// Profile creation must not block signing in, so it is not thrown here;
  /// callers that can show it (e.g. the login screen) read it afterwards.
  Object? profileError;

  /// Create the signed-in user's `profiles` document when it is missing.
  ///
  /// Registering only creates the Appwrite account, but the app lists users
  /// from the `profiles` collection, so without a document the account is
  /// invisible in Admin → Users. The `userId` attribute is unique.
  Future<void> _ensureProfile(models.User user) async {
    profileError = null;
    try {
      final existing = await _databases.listDocuments(
        databaseId: 'market',
        collectionId: 'profiles',
        queries: [Query.equal('userId', user.$id), Query.limit(1)],
      );
      if (existing.documents.isNotEmpty) return;
      await _databases.createDocument(
        databaseId: 'market',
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
    } catch (error) {
      // A missing profile must never block using the app, but keep the error
      // so the screen that signed in can show it.
      profileError = error;
    }
  }

  /// --- Database helpers (DB 'market'; collections: products, profiles, orders) ---

  /// List products from the Appwrite DB.
  Future<List> getProducts() async {
    try {
      final result = await _databases.listDocuments(
        databaseId: 'market',
        collectionId: 'products',
      );
      return result.documents;
    } catch (e) {
      throw Exception('Failed to fetch products: $e');
    }
  }

  /// List users from the Appwrite DB (profiles collection).
  Future<List> getUsers() async {
    try {
      final result = await _databases.listDocuments(
        databaseId: 'market',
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
        databaseId: 'market',
        collectionId: 'orders',
      );
      return result.documents;
    } catch (e) {
      throw Exception('Failed to fetch orders: $e');
    }
  }

  /// Create a product document.
  Future<models.Document> createProduct({
    required String name,
    required double price,
    required String description,
    required int stock,
    String imageUrl = '',
    String sellerId = '',
  }) async {
    try {
      return await _databases.createDocument(
        databaseId: 'market',
        collectionId: 'products',
        documentId: ID.unique(),
        data: {
          'name': name,
          'price': price,
          'description': description,
          'stock': stock,
          'imageUrl': imageUrl,
          'sellerId': sellerId,
        },
      );
    } catch (e) {
      throw Exception('Failed to create product: $e');
    }
  }

  /// Update a product document.
  Future<void> updateProduct(String productId, Map<String, dynamic> data) async {
    try {
      await _databases.updateDocument(
        databaseId: 'market',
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
        databaseId: 'market',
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
        databaseId: 'market',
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