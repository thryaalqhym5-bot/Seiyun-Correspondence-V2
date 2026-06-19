import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/models/notification_model.dart';
import '../../../../core/models/communication_model.dart';
import '../../../../features/communications/presentation/pages/create_communication_page.dart';

class NotificationsBellWidget extends StatefulWidget {
  const NotificationsBellWidget({super.key});

  @override
  State<NotificationsBellWidget> createState() => _NotificationsBellWidgetState();
}

class _NotificationsBellWidgetState extends State<NotificationsBellWidget> {
  final surfaceColor = const Color(0xFF112240);

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    return StreamBuilder<List<NotificationModel>>(
      stream: NotificationService().streamUnreadNotifications(uid),
      builder: (context, snapshot) {
        final notifications = snapshot.data ?? [];
        final count = notifications.length;

        return PopupMenuButton<NotificationModel>(
          tooltip: 'التنبيهات',
          offset: const Offset(0, 50),
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: surfaceColor, shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.05))),
                child: const Icon(Icons.notifications_none, color: Colors.white70, size: 20),
              ),
              if (count > 0)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                  ),
                ),
            ],
          ),
          itemBuilder: (context) {
            if (notifications.isEmpty) {
              return [const PopupMenuItem(enabled: false, child: Text('لا توجد تنبيهات'))];
            }
            return notifications.map((notif) {
              IconData icon = Icons.notifications;
              Color color = Colors.blueAccent;
              
              if (notif.type == 'draft_request') {
                icon = Icons.edit_document;
                color = Colors.orange;
              } else if (notif.title.contains('مرفوضة') || notif.title.contains('تعديل')) {
                icon = Icons.cancel;
                color = Colors.red;
              } else if (notif.title.contains('محالة') || notif.title.contains('خارجية')) {
                icon = Icons.forward;
                color = Colors.green;
              }

              return PopupMenuItem<NotificationModel>(
                value: notif,
                child: Row(
                  children: [
                    Icon(icon, color: color, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(notif.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text(notif.body, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList();
          },
          onSelected: (notif) async {
            if (notif.id != null) {
              await NotificationService().markAsRead(notif.id!);
            }
            
            if (notif.type == 'draft_request' && notif.relatedDocId != null) {
              final doc = await FirebaseFirestore.instance.collection('communications').doc(notif.relatedDocId).get();
              if (doc.exists) {
                final data = doc.data() as Map<String, dynamic>;
                final draft = CommunicationModel.fromJson(data, doc.id);
                if (!context.mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CreateCommunicationPage(draftToEdit: draft),
                  ),
                );
              }
            }
          },
        );
      },
    );
  }
}
