import 'package:appwrite/appwrite.dart';
import 'package:appwrite/models.dart' as models;

const _endpoint = 'https://sgp.cloud.appwrite.io/v1';
const _projectId = '6b1155dc0036000f2be2';

class AppwriteService {
  late final Client _client;
  late final Account _account;
  late final Databases _databases;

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
        databaseId: 'market',
        collectionId: 'profiles',
        queries: [Query.equal('userId', user.$id), Query.limit(1)],
      );
      if (docs.documents.isEmpty) {
        // No profile row yet; create it.
        await ensureProfile(user);
      }
      // Find the document ID to update.
      final updatedDocs = await _databases.listDocuments(
        databaseId: 'market',
        collectionId: 'profiles',
        queries: [Query.equal('userId', user.$id), Query.limit(1)],
      );
      if (updatedDocs.documents.isEmpty) return false;
      final docId = updatedDocs.documents.first.$id;
      await _databases.updateDocument(
        databaseId: 'market',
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
              databaseId: 'market',
              collectionId: 'profiles',
              queries: [Query.equal('userId', user.$id), Query.limit(1)],
            );
            if (retryDocs.documents.isNotEmpty) {
              final retryDocId = retryDocs.documents.first.$id;
              await _databases.updateDocument(
                databaseId: 'market',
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
      databaseId: 'market',
      collectionId: 'profiles',
      queries: [Query.equal('userId', user.$id), Query.limit(1)],
    );
    if (existing.documents.isNotEmpty) return;
    try {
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
    } on AppwriteException catch (error) {
      // 409 = another call created it first (race); anything else is real.
      if (error.code != 409) rethrow;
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
      throw Exception('Failed to fetch users: $e');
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
        collectionId: 'products',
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