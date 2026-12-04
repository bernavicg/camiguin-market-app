import 'package:flutter/foundation.dart';
import '../models/product.dart';
import '../models/cart_item.dart';

class CartService extends ChangeNotifier {
  CartService._();
  static final CartService instance = CartService._();

  final List<CartItem> _items = [];

  List<CartItem> get items => List.unmodifiable(_items);

  int get itemCount => _items.fold(0, (sum, item) => sum + item.quantity);

  double get subtotal =>
      _items.fold(0.0, (sum, item) => sum + item.subtotal);

  double get shippingFee => _items.isEmpty ? 0.0 : 50.0;

  double get total => subtotal + shippingFee;

  bool get isEmpty => _items.isEmpty;

  CartItem? _findItem(String productId) {
    for (final item in _items) {
      if (item.product.id == productId) return item;
    }
    return null;
  }

  void addItem(Product product, {int quantity = 1}) {
    final existing = _findItem(product.id);
    if (existing != null) {
      existing.quantity += quantity;
      if (existing.quantity > product.stock && product.stock > 0) {
        existing.quantity = product.stock;
      }
    } else {
      _items.add(CartItem(product: product, quantity: quantity));
    }
    notifyListeners();
  }

  void removeItem(String productId) {
    _items.removeWhere((item) => item.product.id == productId);
    notifyListeners();
  }

  void updateQuantity(String productId, int quantity) {
    final item = _findItem(productId);
    if (item == null) return;
    if (quantity <= 0) {
      removeItem(productId);
      return;
    }
    if (item.product.stock > 0 && quantity > item.product.stock) {
      quantity = item.product.stock;
    }
    item.quantity = quantity;
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
}
