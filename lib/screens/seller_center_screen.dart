import 'dart:io';

import 'package:flutter/material.dart';
import 'package:appwrite/models.dart' as models;
import 'package:image_picker/image_picker.dart';
import '../theme/app_colors.dart';
import '../services/appwrite_service.dart';

/// Read a field from an Appwrite document (or a plain map).
dynamic _productField(dynamic product, String key) {
  if (product is models.Document) return product.data[key];
  if (product is Map) return product[key];
  return null;
}

/// Read the document id from an Appwrite document (or a plain map).
String _productId(dynamic product) {
  if (product is models.Document) return product.$id;
  if (product is Map) return (product['\$id'] ?? product['id'] ?? '').toString();
  return '';
}

/// The stored price is in centavos.
double _productPrice(dynamic product) =>
    ((_productField(product, 'priceCentavos') as num?)?.toDouble() ?? 0) / 100;

/// The first photo of the product, or an empty string when it has none.
String _productImage(dynamic product) {
  final ids = (_productField(product, 'imageIds') as List?)
          ?.whereType<String>()
          .toList() ??
      const <String>[];
  return ids.isEmpty ? '' : AppwriteService.imageUrl(ids.first);
}

class SellerCenterScreen extends StatefulWidget {
  const SellerCenterScreen({super.key});

  @override
  State<SellerCenterScreen> createState() => _SellerCenterScreenState();
}

class _SellerCenterScreenState extends State<SellerCenterScreen> {
  late final AppwriteService _appwrite;
  late Future<List> _productsFuture;
  late Future<List<models.Document>> _categoriesFuture;

  @override
  void initState() {
    super.initState();
    _appwrite = AppwriteService();
    _productsFuture = _appwrite.getProducts();
    _categoriesFuture = _appwrite.getCategories();
  }

  /// Let the seller pick a photo from the gallery.
  Future<File?> _pickImage() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return null;
    return File(picked.path);
  }

  /// Show a product form dialog.
  Future<void> _addProductDialog() async {
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    final descriptionController = TextEditingController();
    final stockController = TextEditingController();
    final unitController = TextEditingController(text: 'pc');

    List<models.Document> categories;
    try {
      categories = await _categoriesFuture;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load categories: $e')),
        );
      }
      return;
    }
    if (!mounted) return;
    if (categories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No product categories found.')),
      );
      return;
    }

    String selectedCategoryId = categories.first.$id;
    File? pickedImage;
    bool isLoading = false;

    await showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add Product'),
          content: SingleChildScrollView(
            child: Column(
              children: [
                // Product photo
                GestureDetector(
                  onTap: () async {
                    final image = await _pickImage();
                    if (image != null) {
                      setDialogState(() => pickedImage = image);
                    }
                  },
                  child: Container(
                    width: double.infinity,
                    height: 140,
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.textHint),
                    ),
                    child: pickedImage == null
                        ? const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_photo_alternate,
                                  size: 40, color: AppColors.primary),
                              SizedBox(height: 4),
                              Text('Tap to choose a product photo'),
                            ],
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(
                              pickedImage!,
                              fit: BoxFit.cover,
                              width: double.infinity,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Product Name*'),
                ),
                TextField(
                  controller: priceController,
                  decoration: const InputDecoration(labelText: 'Price (PHP)*'),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                TextField(
                  controller: unitController,
                  decoration:
                      const InputDecoration(labelText: 'Unit (kg, pc, pack...)'),
                ),
                TextField(
                  controller: descriptionController,
                  decoration: const InputDecoration(labelText: 'Description'),
                  maxLines: 3,
                ),
                TextField(
                  controller: stockController,
                  decoration: const InputDecoration(labelText: 'Stock*'),
                  keyboardType: TextInputType.number,
                ),
                DropdownButtonFormField<String>(
                  value: selectedCategoryId,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: categories
                      .map(
                        (category) => DropdownMenuItem(
                          value: category.$id,
                          child: Text(category.data['name']?.toString() ?? 'Category'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => selectedCategoryId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: isLoading
                      ? null
                      : () async {
                          final name = nameController.text.trim();
                          final priceStr = priceController.text.trim();
                          final stockStr = stockController.text.trim();

                          if (name.isEmpty || priceStr.isEmpty || stockStr.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Please fill all required fields (*)'),
                              ),
                            );
                            return;
                          }

                          final price = double.tryParse(priceStr);
                          final stock = int.tryParse(stockStr);
                          if (price == null || stock == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Invalid price or stock value'),
                              ),
                            );
                            return;
                          }

                          setDialogState(() => isLoading = true);

                          try {
                            // Products belong to a store; create the seller's
                            // store the first time they upload something.
                            final store = await _appwrite.ensureMyStore();

                            final imageIds = <String>[];
                            if (pickedImage != null) {
                              imageIds.add(
                                await _appwrite.uploadProductImage(pickedImage!),
                              );
                            }

                            await _appwrite.createProduct(
                              name: name,
                              price: price,
                              description: descriptionController.text.trim(),
                              stock: stock,
                              unit: unitController.text.trim().isEmpty
                                  ? 'pc'
                                  : unitController.text.trim(),
                              storeId: store.$id,
                              categoryId: selectedCategoryId,
                              imageIds: imageIds,
                            );
                          } catch (e) {
                            setDialogState(() => isLoading = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Error: $e')),
                              );
                            }
                            return;
                          }

                          if (!mounted) return;
                          setDialogState(() => isLoading = false);
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          _refreshProducts();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Product added successfully!')),
                          );
                        },
                  child: isLoading
                      ? const CircularProgressIndicator()
                      : const Text('Save'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  /// Refresh the product list after a change.
  void _refreshProducts() {
    if (mounted) {
      setState(() => _productsFuture = _appwrite.getProducts());
    }
  }

  /// Show a pre-filled form to edit an existing product.
  Future<void> _editProductDialog(dynamic product) async {
    final nameController = TextEditingController(
      text: _productField(product, 'name')?.toString() ?? '',
    );
    final priceController = TextEditingController(
      text: _productPrice(product).toStringAsFixed(2),
    );
    final descriptionController = TextEditingController(
      text: _productField(product, 'description')?.toString() ?? '',
    );
    final stockController = TextEditingController(
      text: _productField(product, 'stock')?.toString() ?? '',
    );
    final unitController = TextEditingController(
      text: _productField(product, 'unit')?.toString() ?? 'pc',
    );
    final productId = _productId(product);
    bool isLoading = false;

    await showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Edit Product'),
          content: SingleChildScrollView(
            child: Column(
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Product Name*'),
                ),
                TextField(
                  controller: priceController,
                  decoration: const InputDecoration(labelText: 'Price (PHP)*'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
                TextField(
                  controller: unitController,
                  decoration: const InputDecoration(labelText: 'Unit'),
                ),
                TextField(
                  controller: descriptionController,
                  decoration: const InputDecoration(labelText: 'Description'),
                  maxLines: 3,
                ),
                TextField(
                  controller: stockController,
                  decoration: const InputDecoration(labelText: 'Stock*'),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: isLoading
                      ? null
                      : () async {
                          final name = nameController.text.trim();
                          final price = double.tryParse(priceController.text.trim());
                          final stock = int.tryParse(stockController.text.trim());

                          if (name.isEmpty || price == null || stock == null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Please enter a valid name, price and stock (*)'),
                              ),
                            );
                            return;
                          }

                          setDialogState(() => isLoading = true);

                          try {
                            await _appwrite.updateProduct(productId, {
                              'name': name,
                              'priceCentavos': (price * 100).round(),
                              'unit': unitController.text.trim().isEmpty
                                  ? 'pc'
                                  : unitController.text.trim(),
                              'description': descriptionController.text.trim(),
                              'stock': stock,
                            });
                          } catch (e) {
                            setDialogState(() => isLoading = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Error: $e')),
                              );
                            }
                            return;
                          }

                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          _refreshProducts();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Product updated!')),
                            );
                          }
                        },
                  child: isLoading
                      ? const CircularProgressIndicator()
                      : const Text('Save'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  /// Confirm and delete a product.
  Future<void> _deleteProductDialog(dynamic product) async {
    final name = _productField(product, 'name')?.toString() ?? 'this product';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Product'),
        content: Text('Delete "$name"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _appwrite.deleteProduct(_productId(product));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
      return;
    }

    _refreshProducts();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Product deleted')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Seller Center'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<List>(
              future: _productsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                final products = snapshot.data;
                if (products == null || products.isEmpty) {
                  return const Center(child: Text('No products yet.'));
                }
                return ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (context, index) {
                    final product = products[index];
                    final name = _productField(product, 'name') ?? 'Unnamed';
                    final priceFormatted =
                        '₱${_productPrice(product).toStringAsFixed(2)}';
                    final stock = _productField(product, 'stock') ?? 0;
                    final unit = _productField(product, 'unit') ?? 'piece';
                    final image = _productImage(product);
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Row(
                          children: [
                            // Product image
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 60,
                                height: 60,
                                child: image.isEmpty
                                    ? Container(
                                        color: AppColors.primaryLight.withOpacity(0.15),
                                        child: const Icon(
                                          Icons.image,
                                          color: AppColors.primary,
                                        ),
                                      )
                                    : Image.network(
                                        image,
                                        fit: BoxFit.cover,
                                        errorBuilder: (context, error, stackTrace) =>
                                            Container(
                                          color: AppColors.primaryLight.withOpacity(0.15),
                                          child: const Icon(
                                            Icons.broken_image,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            // Product details
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  Text('Stock: $stock $unit', style: const TextStyle(color: AppColors.textSecondary)),
                                  const SizedBox(height: 4),
                                  Text('Price: $priceFormatted', style: const TextStyle(fontSize: 14)),
                                  const SizedBox(height: 4),
                                  Text('ID: ${_productId(product)}', style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                                ],
                              ),
                            ),
                            // Action menu: edit or delete the product.
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_vert),
                              tooltip: 'Product actions',
                              onSelected: (action) async {
                                if (action == 'edit') {
                                  await _editProductDialog(product);
                                } else if (action == 'delete') {
                                  await _deleteProductDialog(product);
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: 'edit', child: Text('Edit')),
                                PopupMenuItem(value: 'delete', child: Text('Delete')),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          // Floating action button to add product
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: FloatingActionButton(
              onPressed: _addProductDialog,
              tooltip: 'Add Product',
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
    );
  }
}
