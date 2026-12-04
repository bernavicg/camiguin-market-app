import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../models/product.dart';
import '../widgets/product_card.dart';
import 'product_details_screen.dart';

class CategoryProductsScreen extends StatelessWidget {
  final String categoryName;

  const CategoryProductsScreen({super.key, required this.categoryName});

  static const List<Product> _allProducts = [
    Product(id: '1', name: 'Fresh Camote', description: 'Fresh sweet potato from Camiguin highlands.', price: 45.00, unit: 'kg', stock: 120, rating: 4.7, category: 'Fruits & Vegetables', sellerId: 's1', sellerName: 'Kamote King', storeId: 'st1', storeName: 'Kamote King', totalSold: 340),
    Product(id: '2', name: 'Dried Mango', description: 'Premium dried mango slices, sun-dried.', price: 120.00, unit: 'pack', stock: 50, rating: 4.9, category: 'Grocery', sellerId: 's2', sellerName: 'Camiguin Delights', storeId: 'st2', storeName: 'Camiguin Delights', totalSold: 520),
    Product(id: '3', name: 'Fresh Fish', description: 'Fresh catch of the day from Sagay waters.', price: 180.00, unit: 'kg', stock: 30, rating: 4.5, category: 'Seafood', sellerId: 's3', sellerName: 'Fresh Catch Co.', storeId: 'st3', storeName: 'Fresh Catch Co.', totalSold: 180),
    Product(id: '4', name: 'Native Rice', description: 'Locally grown native rice, unpolished.', price: 65.00, unit: 'kg', stock: 200, rating: 4.8, category: 'Rice & Grains', sellerId: 's1', sellerName: 'Kamote King', storeId: 'st1', storeName: 'Kamote King', totalSold: 890),
    Product(id: '5', name: 'Pan de Sal', description: 'Freshly baked Filipino bread rolls.', price: 5.00, unit: 'piece', stock: 100, rating: 4.6, category: 'Bakery', sellerId: 's2', sellerName: 'Camiguin Delights', storeId: 'st2', storeName: 'Camiguin Delights', totalSold: 1200),
    Product(id: '6', name: 'Handwoven Bag', description: 'Traditional Camiguin handwoven bag.', price: 350.00, unit: 'piece', stock: 15, rating: 4.8, category: 'Handicrafts', sellerId: 's4', sellerName: 'Island Handicrafts', storeId: 'st4', storeName: 'Island Handicrafts', totalSold: 45),
  ];

  @override
  Widget build(BuildContext context) {
    final products = _allProducts
        .where((p) => p.category == categoryName)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(categoryName)),
      body: products.isEmpty
          ? const Center(
              child: Text(
                'No products in this category yet.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 0.75,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: products.length,
              itemBuilder: (context, index) {
                final product = products[index];
                return ProductCard(
                  product: product,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProductDetailsScreen(product: product),
                    ),
                  ),
                );
              },
            ),
    );
  }
}