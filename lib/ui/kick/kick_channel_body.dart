import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// True while the chat divider is being dragged. The web chat is an iframe,
/// which takes every pointer event over it from Flutter, so a fast drag that
/// outruns the handle onto the chat stalls; the web panel listens and turns its
/// frame's pointer events off for the duration.
final chatResizing = ValueNotifier<bool>(false);

/// The channel page under the top bar: the stage, [header], [stats], optional
/// [videos], [about] and the chat — beside the stage from 1024 px wide, below
/// it otherwise. Both builds draw it, so a layout change cannot reach only one
/// of them.
///
/// [nav] is an optional column on the left (the desktop's sidebar); a
/// [chatOpen] that is false leaves a Chat button over the stage when [chat] is
/// present.
class KickChannelBody extends StatefulWidget {
  const KickChannelBody({
    required this.stage,
    required this.header,
    required this.stats,
    required this.about,
    this.chat,
    this.chatOpen = false,
    this.onOpenChat,
    this.videos,
    this.nav,
    this.theaterMode = false,
    super.key,
  });

  final Widget stage;
  final Widget header;
  final Widget stats;
  final Widget about;

  /// Null for a page with no chat (a past broadcast): no column and no Chat button.
  final Widget? chat;
  final bool chatOpen;
  final VoidCallback? onOpenChat;

  /// Past broadcasts, between the header and About.
  final Widget? videos;
  final Widget? nav;
  final bool theaterMode;

  @override
  State<KickChannelBody> createState() => _KickChannelBodyState();
}

class _KickChannelBodyState extends State<KickChannelBody> {
  static const _minChat = 280.0;
  static const _minStage = 480.0;
  static const _headerReserve = 190.0; // header: avatar, title, tags + padding
  static const _minStageHeight = 240.0;

  static const _key = 'kick.chatWidth';

  // SharedPreferencesAsync, not the desktop's injected cache: the web build has
  // no such store, and this is the one value both builds share.
  final _store = SharedPreferencesAsync();
  // Keeps the player surface mounted when theaterMode reparents it out of the
  // page ListView and back.
  final _stageKey = GlobalKey();
  double _chatWidth = 340;
  double _dragStartX = 0, _dragStartWidth = 0;

  @override
  void initState() {
    super.initState();
    _store.getDouble(_key).then((w) {
      if (w != null && mounted) setState(() => _chatWidth = w);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final nav = widget.nav, stage = widget.stage, chat = widget.chat;
      final chatOpen = widget.chatOpen;
      final wide = box.maxWidth >= 1024;
      final showNav = wide && !widget.theaterMode && nav != null;
      final maxChat = (box.maxWidth - (showNav ? 260 : 0) - _minStage).clamp(
        _minChat,
        double.infinity,
      );
      final stageStack = Stack(
        children: [
          Positioned.fill(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: KeyedSubtree(key: _stageKey, child: stage),
            ),
          ),
          if (chat != null && !chatOpen)
            Positioned(
              top: 8,
              right: 8,
              child: FilledButton.tonalIcon(
                onPressed: widget.onOpenChat,
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Chat'),
              ),
            ),
        ],
      );
      final chatColumn = [
        MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Dragging left widens the chat. The width follows the pointer
            // from where the drag began, so hitting a limit and coming
            // back does not leave the handle out of step with the cursor.
            onHorizontalDragStart: (d) {
              chatResizing.value = true;
              // From what is drawn: a stored width beyond today's limit
              // would otherwise swallow the first stretch of a drag.
              _dragStartX = d.globalPosition.dx;
              _dragStartWidth = _chatWidth.clamp(_minChat, maxChat);
            },
            onHorizontalDragUpdate: (d) => setState(
              () => _chatWidth =
                  (_dragStartWidth - (d.globalPosition.dx - _dragStartX)).clamp(
                    _minChat,
                    maxChat,
                  ),
            ),
            onHorizontalDragCancel: () => chatResizing.value = false,
            onHorizontalDragEnd: (_) {
              chatResizing.value = false;
              _store.setDouble(_key, _chatWidth);
            },
            child: SizedBox(
              width: 10,
              child: Center(
                child: Container(
                  width: 4,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: _chatWidth.clamp(_minChat, maxChat), child: chat),
      ];
      if (widget.theaterMode) {
        if (!wide && chatOpen && chat != null) {
          return Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * .65),
                child: AspectRatio(aspectRatio: 16 / 9, child: stageStack),
              ),
              Expanded(child: chat),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(key: const ValueKey('kick-center'), child: stageStack),
            if (wide && chatOpen && chat != null) ...chatColumn,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showNav) nav,
          Expanded(
            key: const ValueKey('kick-center'),
            child: ListView(
              primary: false,
              // A lazy list disposes the stage once it scrolls out of the
              // cache, which stopped the stream and reloaded it on the way
              // back. The page is a handful of widgets; build them all.
              // Finite on purpose: Flutter 3.50's viewport semantics asserts
              // on a non-finite rect, and this is far taller than any page.
              scrollCacheExtent: const ScrollCacheExtent.pixels(100000),
              children: [
                // On a short, wide window 16:9 is taller than the viewport and
                // pushes the header below the fold. Cap the height so stage and
                // header fit; the surface letterboxes inside, as in theater mode.
                LayoutBuilder(
                  builder: (context, c) => SizedBox(
                    height: math.min(
                      c.maxWidth * 9 / 16,
                      math.max(box.maxHeight - _headerReserve, _minStageHeight),
                    ),
                    child: stageStack,
                  ),
                ),
                widget.header,
                widget.stats,
                if (!wide && chatOpen && chat != null)
                  SizedBox(height: box.maxHeight * .65, child: chat),
                if (widget.videos case final videos?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: videos,
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: widget.about,
                ),
              ],
            ),
          ),
          if (wide && chatOpen && chat != null) ...chatColumn,
        ],
      );
    },
  );
}
