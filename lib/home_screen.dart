import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:exp2/database/db_helper.dart';
import 'package:exp2/text_recognition_screen.dart';
import 'package:exp2/notification_service.dart';
import 'package:timezone/timezone.dart' as tz;

class HomeScreen extends StatefulWidget {
  final String userId;

  const HomeScreen({required this.userId, super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> items = [];
  final dbHelper = DBHelper();

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  /// Load items from DB and schedule reminders
  Future<void> _loadItems() async {
    final data = await dbHelper.getItemsByUser(widget.userId);
    setState(() {
      items = data;
    });

    // Schedule expiry reminders for all loaded items
    for (final item in data) {
      if (item['expiryDate'] != null &&
          item['expiryDate'].toString().isNotEmpty) {
        try {
          DateTime expiry = DateTime.parse(item['expiryDate']);
          await _scheduleReminders(item['productName'] ?? 'Product', expiry);
        } catch (e) {
          print("⚠️ Could not parse expiry date: ${item['expiryDate']} → $e");
        }
      }
    }
  }

  /// Delete item from DB
  Future<void> _deleteItem(int id) async {
    await dbHelper.deleteItem(id);
    _loadItems();
  }

  /// Logout
  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  /// 🔔 Schedule multiple reminders for a product using WorkManager
  Future<void> _scheduleReminders(String name, DateTime expiry) async {
    final reminders = {
      '1 month before': expiry.subtract(const Duration(days: 30)),
      '2 weeks before': expiry.subtract(const Duration(days: 14)),
      '1 week before': expiry.subtract(const Duration(days: 7)),
      '3 days before': expiry.subtract(const Duration(days: 3)),
      '1 day before': expiry.subtract(const Duration(days: 1)),
      'On expiry day': expiry,
    };

    final now = DateTime.now();

    for (final entry in reminders.entries) {
      final reminderTime = entry.value;

      if (reminderTime.isAfter(now)) {
        final delay = reminderTime.difference(now);

        await NotificationService.scheduleNotification(
          title: 'Expiry Reminder ⏰',
          body: '$name expires ${entry.key}!',
          delay: delay,
        );

        print(
          "✅ Scheduled '${entry.key}' notification for $name at $reminderTime "
          "(in ${delay.inSeconds} seconds)",
        );
      }
    }
  }

  /// 🔔 Manual test notification
  Future<void> _testNotification() async {
    final selectedTime =
        await showTimePicker(context: context, initialTime: TimeOfDay.now()) ??
        TimeOfDay.now();

    final now = DateTime.now();

    final delay = Duration(
      seconds: DateTime(
        now.year,
        now.month,
        now.day,
        selectedTime.hour,
        selectedTime.minute,
        0,
      ).difference(now).inSeconds,
    );
    print(delay.inSeconds);

    await NotificationService.scheduleNotification(
      title: 'Expiry Reminder ⏰',
      body:
          'Test notification for time ${selectedTime.hour.toString().padLeft(2, '0')}:${selectedTime.minute.toString().padLeft(2, '0')}',
      delay: Duration(seconds: delay.inSeconds),
    );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('✅ Test notification scheduled'),
        backgroundColor: Colors.teal.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// Get days until expiry and status color
  Map<String, dynamic> _getExpiryStatus(String? expiryDateStr) {
    if (expiryDateStr == null || expiryDateStr.isEmpty) {
      return {'days': null, 'color': Colors.grey, 'status': 'N/A'};
    }

    try {
      final expiry = DateTime.parse(expiryDateStr);
      final now = DateTime.now();
      final difference = expiry.difference(now).inDays;

      if (difference < 0) {
        return {
          'days': difference,
          'color': Colors.red.shade700,
          'status': 'Expired',
        };
      } else if (difference == 0) {
        return {'days': 0, 'color': Colors.orange.shade700, 'status': 'Today'};
      } else if (difference <= 3) {
        return {
          'days': difference,
          'color': Colors.orange.shade600,
          'status': '$difference days',
        };
      } else if (difference <= 7) {
        return {
          'days': difference,
          'color': Colors.amber.shade700,
          'status': '$difference days',
        };
      } else {
        return {
          'days': difference,
          'color': Colors.green.shade600,
          'status': '$difference days',
        };
      }
    } catch (e) {
      return {'days': null, 'color': Colors.grey, 'status': 'Invalid'};
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        elevation: 0,
        title: const Text(
          'My Inventory',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 22),
        ),
        backgroundColor: Colors.teal.shade700,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadItems,
            tooltip: 'Refresh',
          ),
          IconButton(
            icon: const Icon(Icons.notifications_active_rounded),
            onPressed: _testNotification,
            tooltip: 'Test Notification',
          ),
        ],
      ),
      body: items.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 80,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No items yet',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tap the + button to add your first item',
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade500),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final expiryStatus = _getExpiryStatus(item['expiryDate']);

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.05),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          // Could add detail view here
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              // Image Container
                              Container(
                                width: 70,
                                height: 70,
                                decoration: BoxDecoration(
                                  color: Colors.teal.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.teal.shade100,
                                    width: 2,
                                  ),
                                ),
                                child:
                                    item['imagePath'] != null &&
                                        item['imagePath'] != ''
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.file(
                                          File(item['imagePath']),
                                          fit: BoxFit.cover,
                                        ),
                                      )
                                    : Icon(
                                        Icons.inventory_2_rounded,
                                        color: Colors.teal.shade300,
                                        size: 32,
                                      ),
                              ),
                              const SizedBox(width: 12),
                              // Product Info
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item['productName'] ?? 'Unnamed Product',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.black87,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.calendar_today_rounded,
                                          size: 14,
                                          color: Colors.grey.shade600,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          item['expiryDate'] ??
                                              'No expiry date',
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    // Expiry Status Badge
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: expiryStatus['color']
                                            .withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: expiryStatus['color']
                                              .withOpacity(0.3),
                                          width: 1,
                                        ),
                                      ),
                                      child: Text(
                                        expiryStatus['status'],
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: expiryStatus['color'],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Delete Button
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: IconButton(
                                  icon: Icon(
                                    Icons.delete_rounded,
                                    color: Colors.red.shade600,
                                  ),
                                  onPressed: () => _deleteItem(item['id']),
                                  tooltip: 'Delete',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TextRecognitionScreen(userId: widget.userId),
            ),
          );
        },
        backgroundColor: Colors.teal.shade700,
        elevation: 4,
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Add Item',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
