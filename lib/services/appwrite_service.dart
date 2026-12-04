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

  /// Register a new account with email and password.
  Future<models.User> register(String email, String password) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    return await _account.create(
      userId: id,
      email: email,
      password: password,
      name: '',
    );
  }

  /// Clear the local session.
  Future<void> logout() async {
    await _account.deleteSession(sessionId: 'current');
  }

  /// Retrieve the currently logged-in user.
  Future<models.User?> getCurrentUser() async {
    return await _account.get();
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
}