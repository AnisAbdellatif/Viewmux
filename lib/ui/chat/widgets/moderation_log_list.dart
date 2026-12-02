import 'package:material_ui/material_ui.dart';

import '../../../domain/models/kick_chat.dart';

/// The moderation log's rows, shared by the desktop panel and the web one.
class ModerationLogList extends StatelessWidget {
  const ModerationLogList({
    required this.entries,
    this.emptyText = 'No moderation actions since you opened this chat.',
    super.key,
  });

  final List<ModLogEntry> entries;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            emptyText,
            style: const TextStyle(color: Color(0xFFA9ADB5)),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(12),
      separatorBuilder: (_, _) =>
          const Divider(height: 1, color: Color(0xFF24272C)),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final local = entry.at.toLocal();
        final clock =
            '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
        final label = switch (entry.action) {
          ModAction.banned => 'banned',
          ModAction.timedOut =>
            entry.duration == null
                ? 'timed out'
                : 'timed out for ${entry.duration}',
          ModAction.unbanned => 'unbanned',
          ModAction.timeoutLifted => 'timeout lifted',
          ModAction.chatCleared => 'Chat cleared',
          ModAction.deleted => 'message deleted',
        };

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  clock,
                  style: const TextStyle(
                    color: Color(0xFFA9ADB5),
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        style: const TextStyle(fontSize: 13),
                        children: [
                          if (entry.target case final target?) ...[
                            TextSpan(
                              text: target,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            TextSpan(
                              text: ' $label',
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ] else
                            TextSpan(
                              text: label,
                              style: const TextStyle(color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                    if (entry.moderator case final moderator?)
                      Text(
                        'by $moderator',
                        style: const TextStyle(
                          color: Color(0xFFA9ADB5),
                          fontSize: 12,
                        ),
                      ),
                    if (entry.text case final text? when text.isNotEmpty)
                      Text(
                        '“$text”',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFA9ADB5),
                          fontSize: 13,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
