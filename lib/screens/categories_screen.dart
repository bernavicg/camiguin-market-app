import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import 'category_products_screen.dart';

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  final List<Map<String, dynamic>> _categories = const [
    {'name': 'Fruits & Vegetables', 'icon': Icons.eco, 'color': Color(0xFF4CAF50), 'count': 128},
    {'name': 'Seafood', 'icon': Icons.set_meal, 'color': Color(0xFF2196F3), 'count': 45},
    {'name': 'Meat & Poultry', 'icon': Icons.egg, 'color': Color(0xFFF44336), 'count': 62},
    {'name': 'Rice & Grains', 'icon': Icons.grass, 'color': Color(0xFFFF9800), 'count': 34},
    {'name': 'Grocery', 'icon': Icons.shopping_basket, 'color': Color(0xFF9C27B0), 'count': 210},
    {'name': 'Bakery', 'icon': Icons.cake, 'color': Color(0xFF795548), 'count': 28},
    {'name': 'Clothing', 'icon': Icons.checkroom, 'color': Color(0xFFE91E63), 'count': 56},
    {'name': 'Electronics', 'icon': Icons.devices, 'color': Color(0xFF607D8B), 'count': 41},
    {'name': 'Home & Living', 'icon': Icons.home, 'color': Color(0xFF009688), 'count': 73},
    {'name': 'Beauty', 'icon': Icons.face, 'color': Color(0xFFFF5722), 'count': 39},
    {'name': 'Handicrafts', 'icon': Icons.handyman, 'color': Color(0xFF8D6E63), 'count': 25},
    {'name': 'Camiguin Products', 'icon': Icons.landscape, 'color': Color(0xFF00796B), 'count': 18},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {},
          ),
        ],
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          childAspectRatio: 1.3,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: _categories.length,
        itemBuilder: (context, index) {
          final cat = _categories[index];
          return Card(
                          child: InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CategoryProductsScreen(categoryName: cat['name'] as String),
                  ),
                ),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: (cat['color'] as Color).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        cat['icon'] as IconData,
                        color: cat['color'] as Color,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      cat['name'] as String,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${cat['count']} items',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}