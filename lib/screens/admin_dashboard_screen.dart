import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../services/appwrite_service.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late final AppwriteService _appwrite;
  late Future<List> _usersFuture;
  late Future<List> _ordersFuture;

  int _userCount = 0;
  int _orderCount = 0;
  double _totalRevenue = 0.0;

  @override
  void initState() {
    super.initState();
    _appwrite = AppwriteService();
    _usersFuture = _appwrite.getUsers();
    _ordersFuture = _appwrite.getOrders();

    // Kick off KPI computation once; do NOT call setState inside build().
    _usersFuture.then((List? usersList) {
      if (mounted) setState(() => _userCount = usersList?.length ?? 0);
    });
    _ordersFuture.then((List? ordersList) {
      if (mounted) {
        setState(() {
          _orderCount = ordersList?.length ?? 0;
          _totalRevenue = ordersList?.fold<double>(0, (sum, order) {
                final totalStr = order.data['total']?.toString() ?? '0';
                final totalNum = double.tryParse(totalStr) ?? 0.0;
                return sum + totalNum;
              }) ??
              0.0;
        });
      }
    });
  }

  /// Build a KPI card widget.
  Widget _kpiCard({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(label, style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Return color based on order status.
  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'pending':
        return AppColors.warning;
      case 'shipped':
      case 'confirmed':
        return AppColors.primary;
      case 'delivered':
        return AppColors.success;
      case 'cancelled':
        return AppColors.error;
      default:
        return AppColors.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Dashboard'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // KPIs row
            Row(
              children: [
                _kpiCard(
                  label: 'Total Users',
                  value: _userCount.toString(),
                  icon: Icons.people,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 12),
                _kpiCard(
                  label: 'Total Orders',
                  value: _orderCount.toString(),
                  icon: Icons.shopping_cart,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 12),
                _kpiCard(
                  label: 'Total Revenue',
                  value: '₱${_totalRevenue.toStringAsFixed(2)}',
                  icon: Icons.attach_money,
                  color: AppColors.success,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Users section
            const Text(
              'Users',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List>(
              future: _usersFuture,
              builder: (context, usersSnapshot) {
                if (usersSnapshot.connectionState == ConnectionState.waiting) {
                  return const CircularProgressIndicator();
                }
                if (usersSnapshot.hasError) {
                  return Text('Error loading users: ${usersSnapshot.error}');
                }
                final users = usersSnapshot.data;
                if (users == null || users.isEmpty) {
                  return const Text('No users yet.');
                }
                return DataTable(
                  columns: const [
                    DataColumn(label: Text('Display name')),
                    DataColumn(label: Text('User ID')),
                  ],
                  rows: users.map((user) {
                    final rawName =
                        user.data['displayName']?.toString().trim() ?? '';
                    final userId = (user.data['userId'] ?? user.$id).toString();
                    // Old rows stored the user ID as the display name; treat
                    // those (and blanks) as unnamed instead of repeating the ID.
                    final hasName =
                        rawName.isNotEmpty && rawName != userId;
                    final name = hasName ? rawName : 'Unnamed shopper';
                    final shortId =
                        userId.length > 8 ? '${userId.substring(0, 8)}...' : userId;
                    return DataRow(cells: [
                      DataCell(Text(name)),
                      DataCell(Text(shortId)),
                    ]);
                  }).toList(),
                );
              },
            ),
            const Divider(height: 32),

            // Orders section
            const Text(
              'Orders',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List>(
              future: _ordersFuture,
              builder: (context, ordersSnapshot) {
                if (ordersSnapshot.connectionState == ConnectionState.waiting) {
                  return const CircularProgressIndicator();
                }
                if (ordersSnapshot.hasError) {
                  return Text('Error loading orders: ${ordersSnapshot.error}');
                }
                final orders = ordersSnapshot.data;
                if (orders == null || orders.isEmpty) {
                  return const Text('No orders yet.');
                }
                return DataTable(
                  columns: const [
                    DataColumn(label: Text('Order #')),
                    DataColumn(label: Text('Total')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Created')),
                  ],
                  rows: orders.map((order) {
                    final total = order.data['total']?.toString() ?? '0';
                    final status = order.data['status']?.toString() ?? 'pending';
                    final created = order.$createdAt.isNotEmpty
                        ? order.$createdAt.substring(0, 10)
                        : 'unknown';
                    return DataRow(cells: [
                      DataCell(Text('#${order.$id}')),
                      DataCell(Text('₱$total')),
                      DataCell(Text(status)),
                      DataCell(Text(created)),
                    ]);
                  }).toList(),
                );
              },
            ),
            const Divider(height: 32),

            // Orders status chart (simple bar chart using rows)
            const Text(
              'Orders by Status',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List>(
              future: _ordersFuture,
              builder: (context, ordersSnapshot) {
                if (ordersSnapshot.connectionState == ConnectionState.waiting) {
                  return const CircularProgressIndicator();
                }
                if (ordersSnapshot.hasError) {
                  return Text('Error: ${ordersSnapshot.error}');
                }
                final orders = ordersSnapshot.data;
                if (orders == null || orders.isEmpty) {
                  return const Text('No orders to chart.');
                }
                // Count orders by status
                final statusCounts = <String, int>{};
                for (var order in orders) {
                  final status = order.data['status']?.toString() ?? 'unknown';
                  statusCounts[status] = (statusCounts[status] ?? 0) + 1;
                }
                if (statusCounts.isEmpty) {
                  return const Text('No status data available.');
                }
                final maxCount = statusCounts.values.isNotEmpty
                    ? statusCounts.values.reduce((a, b) => a > b ? a : b)
                    : 0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: statusCounts.entries.map((entry) {
                    final count = entry.value;
                    final barFlex = maxCount > 0 ? count : 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Row(
                        children: [
                          // Status label
                          Expanded(
                            flex: 1,
                            child: Text(entry.key, style: const TextStyle(fontSize: 12)),
                          ),
                          // Bar proportional to count
                          Expanded(
                            flex: barFlex,
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                color: _statusColor(entry.key),
                                borderRadius: BorderRadius.circular(8),

                              ),
                            ),
                          ),
                          // Count text
                          Expanded(
                            flex: 1,
                            child: Text('$count', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}