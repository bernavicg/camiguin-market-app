import 'package:flutter/material.dart';
import 'package:appwrite/models.dart' as models;
import '../theme/app_colors.dart';
import '../services/appwrite_service.dart';

class StoreDirectoryScreen extends StatefulWidget {
  const StoreDirectoryScreen({super.key});

  @override
  State<StoreDirectoryScreen> createState() => _StoreDirectoryScreenState();
}

class _StoreDirectoryScreenState extends State<StoreDirectoryScreen> {
  final AppwriteService _appwrite = AppwriteService();
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _following = <String>{};
  late Future<List<models.Document>> _storesFuture;

  @override
  void initState() {
    super.initState();
    _storesFuture = _appwrite.getStores(status: 'approved');
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _storesFuture = _appwrite.getStores(status: 'approved');
    });
  }

  void _toggleFollow(String storeId) {
    setState(() {
      if (!_following.remove(storeId)) {
        _following.add(storeId);
      }
    });
  }

  List<models.Document> _filtered(List<models.Document> stores) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return stores;
    return stores.where((store) {
      final name = store.data['name']?.toString().toLowerCase() ?? '';
      final municipality =
          store.data['municipality']?.toString().toLowerCase() ?? '';
      return name.contains(query) || municipality.contains(query);
    }).toList();
  }

  Widget _logo(models.Document store) {
    final logoFileId = store.data['logoFileId']?.toString() ?? '';
    final fallback = Container(
      width: 60,
      height: 60,
      color: AppColors.primaryLight.withOpacity(0.15),
      child: const Icon(Icons.store, size: 32, color: AppColors.primary),
    );
    if (logoFileId.isEmpty) return fallback;
    return Image.network(
      AppwriteService.imageUrl(logoFileId),
      width: 60,
      height: 60,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Store Directory'),
      ),
      body: Column(
        children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search stores...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),

          Expanded(
            child: FutureBuilder<List<models.Document>>(
              future: _storesFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Could not load stores: ${snapshot.error}'),
                        TextButton(onPressed: _reload, child: const Text('Retry')),
                      ],
                    ),
                  );
                }
                final stores = _filtered(snapshot.data ?? const []);
                if (stores.isEmpty) {
                  return const Center(child: Text('No approved stores yet.'));
                }
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${stores.length} approved stores',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: stores.length,
                        itemBuilder: (context, index) {
                          final store = stores[index];
                          final name = store.data['name']?.toString() ?? 'Store';
                          final municipality =
                              store.data['municipality']?.toString() ?? 'Camiguin';
                          final address = store.data['address']?.toString() ?? '';
                          final isFollowing = _following.contains(store.$id);
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: _logo(store),
                                  ),
                                  const SizedBox(width: 12),
                                  // Store info
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.location_on,
                                              size: 14,
                                              color: AppColors.textSecondary,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                address.isEmpty
                                                    ? municipality
                                                    : '$municipality · $address',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppColors.textSecondary,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        const Row(
                                          children: [
                                            Icon(
                                              Icons.verified,
                                              size: 14,
                                              color: AppColors.success,
                                            ),
                                            SizedBox(width: 4),
                                            Text(
                                              'Approved seller',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Follow button (local only)
                                  OutlinedButton(
                                    onPressed: () => _toggleFollow(store.$id),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: isFollowing
                                          ? AppColors.primary
                                          : Colors.white,
                                      backgroundColor: isFollowing
                                          ? Colors.transparent
                                          : AppColors.primary,
                                      side: const BorderSide(color: AppColors.primary),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    child: Text(
                                      isFollowing ? 'Following' : 'Follow',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
