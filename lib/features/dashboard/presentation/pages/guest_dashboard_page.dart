import 'package:universal_io/io.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../auth/presentation/pages/login_page.dart';

class GuestDashboardPage extends StatefulWidget {
  const GuestDashboardPage({super.key});

  @override
  State<GuestDashboardPage> createState() => _GuestDashboardPageState();
}

class _GuestDashboardPageState extends State<GuestDashboardPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _subjectController = TextEditingController();
  final _phoneController = TextEditingController();
  
  PlatformFile? _selectedFile;
  bool _isSubmitting = false;

  void _logout() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
    }
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
      withData: true,
    );
    if (result != null && result.files.isNotEmpty) {
      setState(() {
        _selectedFile = result.files.first;
      });
    }
  }

  Future<void> _submitRequest() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الرجاء إرفاق ملف الطلب (PDF أو صورة)')));
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw 'غير مسجل الدخول';

      // رفع الملف
      final origName = _selectedFile!.name;
      final safeName = '${DateTime.now().millisecondsSinceEpoch}_$origName';
      final attRef = FirebaseStorage.instance.ref().child('guest_requests/${user.uid}/$safeName');
      
      String contentType = 'application/octet-stream';
      if (origName.toLowerCase().endsWith('.pdf')) contentType = 'application/pdf';
      else if (origName.toLowerCase().endsWith('.jpg') || origName.toLowerCase().endsWith('.jpeg')) contentType = 'image/jpeg';
      else if (origName.toLowerCase().endsWith('.png')) contentType = 'image/png';

      final metadata = SettableMetadata(contentType: contentType);
      
      if (_selectedFile!.bytes != null) {
        await attRef.putData(_selectedFile!.bytes!, metadata);
      } else if (_selectedFile!.path != null) {
        await attRef.putFile(File(_selectedFile!.path!), metadata);
      }

      final fileUrl = await attRef.getDownloadURL();

      final commRef = FirebaseFirestore.instance.collection('communications').doc();
      
      await commRef.set({
        'type': 'guest_request',
        'subject': _subjectController.text.trim(),
        'sender_id': user.uid,
        'sender_name': _nameController.text.trim(),
        'sender_phone': _phoneController.text.trim(),
        'status': 'pending',
        'attachments': [{
          'name': origName,
          'url': fileUrl,
        }],
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
        'target_role': 'university_president', 
      });

      _nameController.clear();
      _subjectController.clear();
      _phoneController.clear();
      setState(() => _selectedFile = null);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إرسال طلبك بنجاح!')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFF0A192F),
      appBar: AppBar(
        title: const Text('بوابة الزوار والضيوف - جامعة سيئون'),
        backgroundColor: AppColors.primary,
        actions: [
          TextButton.icon(
            onPressed: _logout,
            icon: const Icon(Icons.exit_to_app, color: Colors.white),
            label: const Text('خروج', style: TextStyle(color: Colors.white)),
          )
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: AppCard(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('تقديم طلب جديد', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 24),
                        TextFormField(
                          controller: _nameController,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(labelText: 'مقدم الطلب (الاسم الرباعي)', labelStyle: TextStyle(color: Colors.white70)),
                          validator: (v) => v!.isEmpty ? 'مطلوب' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _subjectController,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(labelText: 'موضوع الطلب', labelStyle: TextStyle(color: Colors.white70)),
                          validator: (v) => v!.isEmpty ? 'مطلوب' : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _phoneController,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(labelText: 'رقم الجوال للتواصل (اختياري)', labelStyle: TextStyle(color: Colors.white70)),
                        ),
                        const SizedBox(height: 24),
                        OutlinedButton.icon(
                          onPressed: _pickFile,
                          icon: const Icon(Icons.upload_file),
                          label: Text(_selectedFile == null ? 'إرفاق ملف الطلب (PDF / صورة) *' : _selectedFile!.name),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _selectedFile == null ? Colors.white70 : Colors.greenAccent,
                            padding: const EdgeInsets.all(16),
                          ),
                        ),
                        const SizedBox(height: 32),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _isSubmitting ? null : _submitRequest,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              padding: const EdgeInsets.all(16),
                            ),
                            child: _isSubmitting 
                                ? const CircularProgressIndicator(color: Colors.white)
                                : const Text('إرسال الطلب', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                flex: 3,
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('متابعة طلباتي السابقة', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 16),
                      if (user == null) 
                        const Text('الرجاء تسجيل الدخول', style: TextStyle(color: Colors.white70))
                      else
                        Expanded(
                          child: StreamBuilder<QuerySnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection('communications')
                                .where('sender_id', isEqualTo: user.uid)
                                .snapshots(),
                            builder: (context, snapshot) {
                              if (snapshot.connectionState == ConnectionState.waiting) {
                                return const Center(child: CircularProgressIndicator());
                              }
                              if (snapshot.hasError) {
                                return Center(child: Text('خطأ: ${snapshot.error}', style: const TextStyle(color: Colors.red)));
                              }
                              final docs = snapshot.data?.docs ?? [];
                              if (docs.isEmpty) {
                                return const Center(child: Text('لا توجد طلبات سابقة', style: TextStyle(color: Colors.white54)));
                              }
                              
                              final sortedDocs = docs.toList()..sort((a, b) {
                                final aData = a.data() as Map<String, dynamic>;
                                final bData = b.data() as Map<String, dynamic>;
                                final aTime = aData['created_at'] as Timestamp?;
                                final bTime = bData['created_at'] as Timestamp?;
                                if (aTime == null && bTime == null) return 0;
                                if (aTime == null) return 1;
                                if (bTime == null) return -1;
                                return bTime.compareTo(aTime);
                              });

                              return ListView.separated(
                                itemCount: sortedDocs.length,
                                separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                                itemBuilder: (context, index) {
                                  final data = sortedDocs[index].data() as Map<String, dynamic>;
                                  final subject = data['subject'] ?? 'بدون عنوان';
                                  final status = data['status'] ?? 'pending';
                                  final comment = data['secretary_comment'];
                                  final date = data['created_at'] != null 
                                      ? DateFormat('yyyy/MM/dd HH:mm').format((data['created_at'] as Timestamp).toDate()) 
                                      : '';

                                  String statusText = 'قيد المراجعة';
                                  Color statusColor = Colors.orangeAccent;
                                  if (status == 'approved' || status == 'processed') {
                                    statusText = 'تم استلام الطلب وتوجيهه';
                                    statusColor = Colors.greenAccent;
                                  } else if (status == 'rejected') {
                                    statusText = 'مرفوض';
                                    statusColor = Colors.redAccent;
                                  }

                                  return ListTile(
                                    title: Text(subject, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                    subtitle: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(date, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                                        const SizedBox(height: 4),
                                        if (comment != null && comment.toString().isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withOpacity(0.05), 
                                              borderRadius: BorderRadius.circular(4)
                                            ),
                                            child: Text('رد الإدارة: $comment', style: const TextStyle(color: Colors.amberAccent)),
                                          ),
                                      ],
                                    ),
                                    trailing: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: statusColor.withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: statusColor.withOpacity(0.5)),
                                      ),
                                      child: Text(statusText, style: TextStyle(color: statusColor, fontSize: 12)),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
