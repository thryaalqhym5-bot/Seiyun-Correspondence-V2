import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_card.dart';

class GuestRequestsPage extends StatefulWidget {
  const GuestRequestsPage({super.key});

  @override
  State<GuestRequestsPage> createState() => _GuestRequestsPageState();
}

class _GuestRequestsPageState extends State<GuestRequestsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> _openAttachment(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا يمكن فتح الملف')));
    }
  }

  Future<void> _updateStatus(String docId, String newStatus, String comment) async {
    await _firestore.collection('communications').doc(docId).update({
      'status': newStatus,
      'secretary_comment': comment,
      'updated_at': FieldValue.serverTimestamp(),
    });
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث حالة الطلب')));
  }

  void _showActionDialog(Map<String, dynamic> data, String docId) {
    final commentController = TextEditingController(text: data['secretary_comment'] ?? '');
    
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('إجراء على طلب الزائر', style: TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: commentController,
                style: const TextStyle(color: Colors.white),
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'الرد / التعليق (يظهر للزائر)',
                  labelStyle: TextStyle(color: Colors.white70),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              const Text('اختر الإجراء المناسب:', style: TextStyle(color: Colors.white70)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () {
                _updateStatus(docId, 'rejected', commentController.text.trim());
                Navigator.pop(context);
              },
              child: const Text('رفض الطلب', style: TextStyle(color: Colors.white)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.greenAccent, foregroundColor: Colors.black),
              onPressed: () {
                _updateStatus(docId, 'approved', commentController.text.trim());
                Navigator.pop(context);
              },
              child: const Text('موافقة / استلام'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('طلبات الزوار والجمهور'),
        backgroundColor: AppColors.primary,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: StreamBuilder<QuerySnapshot>(
            stream: _firestore
                .collection('communications')
                .where('type', isEqualTo: 'guest_request')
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
                return const Center(child: Text('لا توجد طلبات زوار جديدة', style: TextStyle(color: Colors.white54, fontSize: 18)));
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

              return ListView.builder(
                itemCount: sortedDocs.length,
                itemBuilder: (context, index) {
                  final data = sortedDocs[index].data() as Map<String, dynamic>;
                  final docId = sortedDocs[index].id;
                  
                  final subject = data['subject'] ?? 'بدون عنوان';
                  final senderName = data['sender_name'] ?? 'مجهول';
                  final phone = data['sender_phone'] ?? 'غير متوفر';
                  final status = data['status'] ?? 'pending';
                  
                  final date = data['created_at'] != null 
                      ? DateFormat('yyyy/MM/dd HH:mm').format((data['created_at'] as Timestamp).toDate()) 
                      : '';

                  List attachments = data['attachments'] ?? [];
                  String? fileUrl = attachments.isNotEmpty ? attachments.first['url'] : null;

                  Color cardColor = AppColors.surface;
                  if (status == 'pending') cardColor = Colors.orangeAccent.withOpacity(0.1);
                  else if (status == 'rejected') cardColor = Colors.redAccent.withOpacity(0.1);
                  else if (status == 'approved') cardColor = Colors.greenAccent.withOpacity(0.1);

                  return AppCard(
                    child: Container(
                      color: cardColor,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(subject, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                              Text(date, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                            ],
                          ),
                          const Divider(color: Colors.white10, height: 24),
                          Row(
                            children: [
                              const Icon(Icons.person, color: Colors.white54, size: 16),
                              const SizedBox(width: 8),
                              Text('مقدم الطلب: $senderName', style: const TextStyle(color: Colors.white70)),
                              const SizedBox(width: 24),
                              const Icon(Icons.phone, color: Colors.white54, size: 16),
                              const SizedBox(width: 8),
                              Text('الجوال: $phone', style: const TextStyle(color: Colors.white70)),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (fileUrl != null)
                                TextButton.icon(
                                  onPressed: () => _openAttachment(fileUrl),
                                  icon: const Icon(Icons.attach_file, color: Colors.blueAccent),
                                  label: const Text('عرض المرفق', style: TextStyle(color: Colors.blueAccent)),
                                ),
                              const SizedBox(width: 16),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                                onPressed: () => _showActionDialog(data, docId),
                                icon: const Icon(Icons.edit, color: Colors.white, size: 16),
                                label: const Text('إجراء', style: TextStyle(color: Colors.white)),
                              ),
                            ],
                          )
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
