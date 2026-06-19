import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class StaffActivityFeedWidget extends StatelessWidget {
  final List<Map<String, dynamic>> recentActivities;
  final bool isLoadingStats;

  const StaffActivityFeedWidget({
    super.key,
    required this.recentActivities,
    required this.isLoadingStats,
  });

  @override
  Widget build(BuildContext context) {
    const surfaceColor = Color(0xFF112240);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.history, color: Colors.white70),
                SizedBox(width: 8),
                Text(
                  'آخر المعاملات',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 24),
            isLoadingStats
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(
                        child: CircularProgressIndicator(color: Colors.blueAccent)))
                : recentActivities.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(
                            child: Text('لا توجد نشاطات حديثة',
                                style: TextStyle(color: Colors.white54))))
                    : ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: recentActivities.length,
                        itemBuilder: (context, index) {
                          final data = recentActivities[index];
                          final subject = data['subject'] ?? 'بدون عنوان';
                          final timestamp = data['created_at'] as Timestamp?;
                          final timeStr = timestamp != null
                              ? '${timestamp.toDate().year}/${timestamp.toDate().month}/${timestamp.toDate().day}'
                              : 'غير معروف';

                          final priority = data['priority'] ?? 'normal';
                          IconData priorityIcon = Icons.info_outline;
                          Color priorityColor = Colors.blueAccent;

                          if (priority == 'urgent') {
                            priorityIcon = Icons.warning_amber_rounded;
                            priorityColor = Colors.orangeAccent;
                          } else if (priority == 'highly_confidential' || priority == 'top_secret') {
                            priorityIcon = Icons.security;
                            priorityColor = Colors.redAccent;
                          }

                          return _ActivityTile(
                            title: subject,
                            subtitle: timeStr,
                            icon: priorityIcon,
                            color: priorityColor,
                          );
                        },
                      ),
          ],
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _ActivityTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.02)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
