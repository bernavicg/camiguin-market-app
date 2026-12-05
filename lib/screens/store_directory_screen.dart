import 'package:flutter/material.dart';
import '../theme/app_colors.dart';


class StoreDirectoryScreen extends StatefulWidget {
  const StoreDirectoryScreen({super.key});

  @override
  State<StoreDirectoryScreen> createState() => _StoreDirectoryScreenState();
}

class _StoreDirectoryScreenState extends State<StoreDirectoryScreen> {
  final TextEditingController _searchController = TextEditingController();

  final List<Map<String, dynamic>> _stores = [
    {
      'name': 'Kamote King',
      'location': 'Mambajao, Camiguin',
      'rating': 4.8,
      'products': 24,
      'followers': 156,
      'image': 'https://via.placeholder.com/150',
      'isFollowing': false,
      'categories': ['Fruits & Vegetables', 'Rice & Grains'],
    },
    {
      'name': 'Fresh Catch Co.',
      'location': 'Sagay, Camiguin',
      'rating': 4.6,
      'products': 18,
      'followers': 89,
      'image': 'https://via.placeholder.com/150',
      'isFollowing': true,
      'categories': ['Seafood'],
    },
    {
      'name': 'Camiguin Delights',
      'location': 'Catarman, Camiguin',
      'rating': 4.9,
      'products': 32,
      'followers': 243,
      'image': 'https://via.placeholder.com/150',
      'isFollowing': false,
      'categories': ['Bakery', 'Grocery'],
    },
    {
      'name': 'Island Handicrafts',
      'location': 'Mahinog, Camiguin',
      'rating': 4.7,
      'products': 15,
      'followers': 67,
      'image': 'https://via.placeholder.com/150',
      'isFollowing': false,
      'categories': ['Handicrafts', 'Beauty'],
    },
    {
      'name': 'Tropical Harvest',
      'location': 'Guinsiliban, Camiguin',
      'rating': 4.5,
      'products': 41,
      'followers': 112,
      'image': 'https://via.placeholder.com/150',
      'isFollowing': false,
      'categories': ['Fruits & Vegetables', 'Grocery'],
    },
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleFollow(int index) {
    setState(() {
      _stores[index]['isFollowing'] = !(_stores[index]['isFollowing'] as bool);
      if (_stores[index]['isFollowing'] as bool) {
        _stores[index]['followers'] = (_stores[index]['followers'] as int) + 1;
      } else {
        _stores[index]['followers'] = (_stores[index]['followers'] as int) - 1;
      }
    });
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
          
          // Store count
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              '${_stores.length} approved stores',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          ),
          
          // Store list
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _stores.length,
              itemBuilder: (context, index) {
                final store = _stores[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: InkWell(
                    onTap: () {},
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              // Store logo
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.network(
                                  store['image'] as String,
                                  width: 60,
                                  height: 60,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) => Container(
                                    width: 60,
                                    height: 60,
                                    color: AppColors.primaryLight.withOpacity(0.15),
                                    child: const Icon(
                                      Icons.store,
                                      size: 32,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              // Store info
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      store['name'] as String,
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
                                        Text(
                                          store['location'] as String,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(Icons.star, size: 14, color: AppColors.accent),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${store['rating']}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          '${store['products']} products',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          '${store['followers']} followers',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              // Follow button
                              OutlinedButton(
                                onPressed: () => _toggleFollow(index),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: (store['isFollowing'] as bool)
                                      ? AppColors.primary
                                      : Colors.white,
                                  backgroundColor: (store['isFollowing'] as bool)
                                      ? Colors.transparent
                                      : AppColors.primary,
                                  side: const BorderSide(color: AppColors.primary),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: Text(
                                  (store['isFollowing'] as bool) ? 'Following' : 'Follow',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          // Categories
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: (store['categories'] as List<String>)
                                .map((cat) => Chip(
                                      label: Text(
                                        cat,
                                        style: const TextStyle(fontSize: 10),
                                      ),
                                      backgroundColor: AppColors.primaryLight.withOpacity(0.1),
                                      side: BorderSide.none,
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                    ))
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}