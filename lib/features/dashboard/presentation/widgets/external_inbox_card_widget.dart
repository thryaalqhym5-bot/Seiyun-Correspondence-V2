import 'package:flutter/material.dart';
import '../../../communications/data/communications_repository.dart';

class ExternalInboxCardWidget extends StatelessWidget {
  final VoidCallback onTap;

  const ExternalInboxCardWidget({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final repo = CommunicationsRepository();
    return StreamBuilder<int>(
      stream: repo.getUnreadExternalCount(),
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF112240),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: count > 0
                      ? Colors.orangeAccent.withValues(alpha: 0.6)
                      : Colors.white.withValues(alpha: 0.05),
                  width: count > 0 ? 1.5 : 1,
                ),
                boxShadow: count > 0
                    ? [
                        BoxShadow(
                          color: Colors.orangeAccent.withValues(alpha: 0.1),
                          blurRadius: 12,
                          spreadRadius: 1,
                        )
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.orangeAccent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(Icons.markunread_mailbox_outlined,
                            color: Colors.orangeAccent, size: 32),
                      ),
                      if (count > 0)
                        Positioned(
                          top: -6,
                          right: -6,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: const BoxDecoration(
                              color: Colors.redAccent,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              count > 9 ? '9+' : count.toString(),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('وارد خارجي',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Text(
                          count > 0
                              ? '$count خطاب جديد بانتظار المراجعة'
                              : 'لا توجد خطابات جديدة',
                          style: TextStyle(
                              color: count > 0
                                  ? Colors.orangeAccent
                                  : Colors.white54,
                              fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.arrow_forward_ios,
                      color: Colors.white.withValues(alpha: 0.2), size: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
