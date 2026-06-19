import 'package:flutter/material.dart';

class StaffDashboardStatsWidget extends StatelessWidget {
  final int inboxCount;
  final int outboxCount;
  final int pendingCount;
  final int archiveCount;

  const StaffDashboardStatsWidget({
    super.key,
    required this.inboxCount,
    required this.outboxCount,
    required this.pendingCount,
    required this.archiveCount,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'نظرة سريعة',
          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: _MiniStatCard('وارد اليوم', inboxCount.toString(), Icons.move_to_inbox, Colors.greenAccent)),
            const SizedBox(width: 12),
            Expanded(child: _MiniStatCard('صادر اليوم', outboxCount.toString(), Icons.outbox, Colors.orangeAccent)),
            const SizedBox(width: 12),
            Expanded(child: _MiniStatCard('قيد الاعتماد', pendingCount.toString(), Icons.checklist_rtl, Colors.amberAccent)),
            const SizedBox(width: 12),
            Expanded(child: _MiniStatCard('الأرشيف', archiveCount.toString(), Icons.archive, Colors.purpleAccent)),
          ],
        ),
      ],
    );
  }
}

class _MiniStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _MiniStatCard(this.title, this.value, this.icon, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF112240),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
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
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
