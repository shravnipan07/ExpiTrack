import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:exp2/database/db_helper.dart';
import 'package:exp2/home_screen.dart';
import 'package:exp2/notification_service.dart';

class TextRecognitionScreen extends StatefulWidget {
  final String userId;
  const TextRecognitionScreen({required this.userId, Key? key})
    : super(key: key);

  @override
  State<TextRecognitionScreen> createState() => _TextRecognitionScreenState();
}

class _TextRecognitionScreenState extends State<TextRecognitionScreen> {
  File? _image;
  bool _isLoading = false;
  final _picker = ImagePicker();
  final _productController = TextEditingController();
  final _mfgController = TextEditingController();
  final _expController = TextEditingController();
  final dbHelper = DBHelper();

  Future<void> _pickImage() async {
    final picked = await _picker.pickImage(source: ImageSource.camera);
    if (picked == null) return;
    setState(() => _image = File(picked.path));
    await _processImage(File(picked.path));
  }

  Future<void> _processImage(File image) async {
    setState(() => _isLoading = true);
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final inputImage = InputImage.fromFile(image);
    final RecognizedText recognizedText = await textRecognizer.processImage(
      inputImage,
    );

    String fullText = recognizedText.text;
    debugPrint("🔍 OCR TEXT: $fullText");

    fullText = fullText
        .toLowerCase()
        .replaceAll('\n', ' ')
        .replaceAll(':', ' ');

    final RegExp datePattern = RegExp(
      r'(\b\d{1,2}[\/\-.]\d{1,2}[\/\-.]\d{2,4}\b|'
      r'\b\d{1,2}\s*(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\s*\d{2,4}\b|'
      r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\s*\d{2,4}\b|'
      r'\b\d{2,4}\s*(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)\b)',
      caseSensitive: false,
    );

    final matches = datePattern
        .allMatches(fullText)
        .map((m) => m.group(0)!)
        .toList();
    String? mfg;
    String? exp;

    for (final match in matches) {
      final idx = fullText.indexOf(match);
      if (idx == -1) continue;
      final window = fullText.substring(
        (idx - 25).clamp(0, fullText.length),
        (idx + 25).clamp(0, fullText.length),
      );
      if (window.contains('mfg') ||
          window.contains('manufact') ||
          window.contains('packed')) {
        mfg ??= match;
      } else if (window.contains('exp') ||
          window.contains('expiry') ||
          window.contains('best') ||
          window.contains('use by')) {
        exp ??= match;
      }
    }

    if (mfg == null && matches.isNotEmpty) mfg = matches.first;
    if (exp == null && matches.length > 1) exp = matches.last;

    _mfgController.text = mfg ?? '';
    _expController.text = exp ?? '';

    await textRecognizer.close();
    setState(() => _isLoading = false);

    if (mfg == null && exp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.warning_rounded, color: Colors.white),
              SizedBox(width: 8),
              Expanded(
                child: Text('Could not detect dates. Please enter manually.'),
              ),
            ],
          ),
          backgroundColor: Colors.red.shade600,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Colors.white),
              SizedBox(width: 8),
              Expanded(
                child: Text('Dates detected. Please verify before saving.'),
              ),
            ],
          ),
          backgroundColor: Colors.green.shade600,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }
  }

  /// 🧩 Save item & schedule notifications
  Future<void> _saveToLocalDB() async {
    final product = _productController.text.trim();
    final mfg = _mfgController.text.trim();
    final exp = _expController.text.trim();

    if (product.isEmpty || exp.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.error_outline_rounded, color: Colors.white),
              SizedBox(width: 8),
              Expanded(
                child: Text('Please enter Product Name and Expiry Date.'),
              ),
            ],
          ),
          backgroundColor: Colors.orange.shade700,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      return;
    }

    // Save item in local DB
    await dbHelper.insertItem({
      'userId': widget.userId,
      'productName': product,
      'manufactureDate': mfg.isEmpty ? 'Unknown' : mfg,
      'expiryDate': exp,
      'imagePath': _image?.path ?? '',
    });

    debugPrint("🧠 Scheduling reminders for product: $product, expiry: $exp");

    try {
      var dateArray = [];
      if (exp.contains('/')) {
        dateArray = exp.split('/');
      } else {
        dateArray = exp.split('.');
      }
      final expiryDate = DateTime(
        int.parse(dateArray[2]),
        int.parse(dateArray[1]),
        int.parse(dateArray[0]),
      );
      final reminderOffsets = [
        const Duration(days: 30),
        const Duration(days: 14),
        const Duration(days: 7),
        const Duration(days: 3),
        const Duration(days: 1),
        Duration.zero,
      ];

      for (final offset in reminderOffsets) {
        final reminderTime = expiryDate.subtract(offset);
        final now = DateTime.now();
        final delay = reminderTime.isAfter(now)
            ? reminderTime.difference(now)
            : const Duration(seconds: 5);

        print(delay);

        await NotificationService.scheduleNotification(
          title: 'Expiry Reminder ⏰',
          body: offset == Duration.zero
              ? '$product expires today! Use it soon.'
              : '$product will expire on $exp. Reminder: $offset before expiry.',
          delay: delay,
        );

        debugPrint(
          '🔔 Reminder scheduled for ${now.add(delay)} (offset: $offset)',
        );
      }
    } catch (e) {
      debugPrint('⚠️ Could not schedule reminders: $e');
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Colors.white),
            SizedBox(width: 8),
            Expanded(child: Text('Item saved & reminders scheduled!')),
          ],
        ),
        backgroundColor: Colors.teal.shade700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );

    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(userId: widget.userId)),
      );
    }
  }

  @override
  void dispose() {
    _productController.dispose();
    _mfgController.dispose();
    _expController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        elevation: 0,
        title: const Text(
          'Add New Product',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 20),
        ),
        backgroundColor: Colors.teal.shade700,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Image Preview Section
            Container(
              height: 240,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 15,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: _image != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(_image!, fit: BoxFit.cover),
                          if (_isLoading)
                            Container(
                              color: Colors.black.withOpacity(0.5),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 3,
                                    ),
                                    const SizedBox(height: 16),
                                    const Text(
                                      'Scanning image...',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.teal.shade50,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.camera_alt_rounded,
                            size: 48,
                            color: Colors.teal.shade400,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No image captured yet',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Tap the camera button below',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ),
            ),

            const SizedBox(height: 28),

            // Form Fields
            if (!_isLoading) ...[
              // Product Name Field
              _buildTextField(
                controller: _productController,
                label: 'Product Name',
                hint: 'Enter product name',
                icon: Icons.inventory_2_rounded,
                iconColor: Colors.blue.shade600,
              ),

              const SizedBox(height: 16),

              // Manufacturing Date Field
              _buildTextField(
                controller: _mfgController,
                label: 'Manufacturing Date',
                hint: 'e.g. 12/08/2024',
                icon: Icons.factory_rounded,
                iconColor: Colors.orange.shade600,
              ),

              const SizedBox(height: 16),

              // Expiry Date Field
              _buildTextField(
                controller: _expController,
                label: 'Expiry Date',
                hint: 'e.g. 12/12/2025',
                icon: Icons.event_rounded,
                iconColor: Colors.red.shade600,
              ),

              const SizedBox(height: 24),

              // Save Button
              Container(
                height: 56,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.teal.shade600, Colors.teal.shade700],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.teal.withOpacity(0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _saveToLocalDB,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(Icons.save_rounded, size: 22),
                      SizedBox(width: 8),
                      Text(
                        'Save Product',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      floatingActionButton: Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: Colors.teal.withOpacity(0.4),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          onPressed: _pickImage,
          backgroundColor: Colors.teal.shade700,
          elevation: 0,
          icon: const Icon(Icons.camera_alt_rounded, size: 24),
          label: const Text(
            'Scan Product',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: Colors.grey.shade600,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          hintText: hint,
          hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
          prefixIcon: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: Colors.teal.shade400, width: 2),
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
      ),
    );
  }
}
