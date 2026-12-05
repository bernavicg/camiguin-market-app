import 'package:flutter/material.dart';
import 'package:appwrite/models.dart' as models;
import '../theme/app_colors.dart';
import '../services/appwrite_service.dart';
import '../services/cloudinary_service.dart';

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

class SellerCenterScreen extends StatefulWidget {
  const SellerCenterScreen({super.key});

  @override
  State<SellerCenterScreen> createState() => _SellerCenterScreenState();
}

class _SellerCenterScreenState extends State<SellerCenterScreen> {
  late final AppwriteService _appwrite;
  late Future<List> _productsFuture;
  String? uploadedImageUrl;

  @override
  void initState() {
    super.initState();
    _appwrite = AppwriteService();
    _productsFuture = _appwrite.getProducts();
  }

  /// Show a product form dialog.
  Future<void> _addProductDialog() async {
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    final descriptionController = TextEditingController();
    final stockController = TextEditingController();
    bool isLoading = false;

    await showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add Product'),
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
                onPressed: isLoading ? null : () async {
                  final name = nameController.text.trim();
                  final priceStr = priceController.text.trim();
                  final stockStr = stockController.text.trim();

                  if (name.isEmpty || priceStr.isEmpty || stockStr.isEmpty) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please fill all required fields (*)')),
                      );
                    }
                    return;
                  }

                  final price = double.tryParse(priceStr);
                  final stock = int.tryParse(stockStr);
                  if (price == null || stock == null) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Invalid price or stock value')),
                      );
                    }
                    return;
                  }

                  setState(() => isLoading = true);

                  // Upload image via Cloudinary.
                  String? imageResult;
                  try {
                    imageResult = await CloudinaryService.uploadImage('assets/placeholder.jpg');
                  } catch (e) {
                    imageResult = null;
                  }

                  // Update class field for potential use in build.
                  if (mounted) {
                    setState(() => uploadedImageUrl = imageResult);
                  }

                  // Persist product to Appwrite DB.
                  try {
                    await _appwrite.createProduct(
                      name: name,
                      price: price,
                      description: descriptionController.text.trim(),
                      stock: stock,
                      imageUrl: imageResult ?? '',
                    );
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Error: $e')),
                      );
                    }
                    return;
                  }

                  // Refresh the product list so the new item appears.
                  if (mounted) {
                    setState(() => _productsFuture = _appwrite.getProducts());
                  }

                  setState(() => isLoading = false);

                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Product added successfully!')),
                    );
                  }
                },
                child: isLoading ? const CircularProgressIndicator() : const Text('Save'),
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
      text: _productField(product, 'price')?.toString() ?? '',
    );
    final descriptionController = TextEditingController(
      text: _productField(product, 'description')?.toString() ?? '',
    );
    final stockController = TextEditingController(
      text: _productField(product, 'stock')?.toString() ?? '',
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
                              'price': price,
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
                    final priceNum =
                        (_productField(product, 'price') ?? 0).toDouble();
                    final priceFormatted = '₱${priceNum.toStringAsFixed(2)}';
                    final stock = _productField(product, 'stock') ?? 0;
                    final unit = _productField(product, 'unit') ?? 'piece';
                    final image = _productField(product, 'imageUrl') ?? '';
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Row(
                          children: [
                            // Product image
                            Container(
                              width: 60,
                              height: 60,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                image: image.isNotEmpty
                                    ? DecorationImage(
                                        image: NetworkImage(image),
                                        fit: BoxFit.cover,
                                      )
                                    : null,
                              ),
                              child: image.isEmpty
                                  ? const Icon(Icons.image, size: 60, color: AppColors.textSecondary)
                                  : null,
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
                            const Spacer(),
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