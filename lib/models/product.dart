class Product {
  final String id;
  final String name;
  final String description;
  final double price;
  final String unit;
  final int stock;
  final double rating;
  final String category;
  final String sellerId;
  final String sellerName;
  final String storeId;
  final String storeName;
  final List<String> imageUrls;
  final int totalSold;

  const Product({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.unit,
    required this.stock,
    this.rating = 0.0,
    required this.category,
    required this.sellerId,
    required this.sellerName,
    required this.storeId,
    required this.storeName,
    this.imageUrls = const [],
    this.totalSold = 0,
  });

  bool get inStock => stock > 0;
  bool get isLowStock => stock > 0 && stock <= 5;
}