import 'package:flutter/material.dart';

/// The channel page under the top bar: the stage, [header], [about] and the
/// chat — beside the stage from 1024 px wide, below it otherwise. Both builds
/// draw it, so a layout change cannot reach only one of them.
///
/// [nav] is an optional column on the left (the desktop's sidebar); a
/// [chatOpen] that is false leaves a Chat button over the stage.
class KickChannelBody extends StatelessWidget {
  const KickChannelBody({
    required this.stage,
    required this.header,
    required this.about,
    required this.chat,
    required this.chatOpen,
    required this.onOpenChat,
    this.nav,
    super.key,
  });

  final Widget stage;
  final Widget header;
  final Widget about;
  final Widget chat;
  final bool chatOpen;
  final VoidCallback onOpenChat;
  final Widget? nav;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 1024;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?(wide ? nav : null),
          Expanded(
            child: ListView(
              primary: false,
              children: [
                Stack(
                  children: [
                    AspectRatio(aspectRatio: 16 / 9, child: stage),
                    if (!chatOpen)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: FilledButton.tonalIcon(
                          onPressed: onOpenChat,
                          icon: const Icon(Icons.chat_outlined),
                          label: const Text('Chat'),
                        ),
                      ),
                  ],
                ),
                header,
                if (!wide && chatOpen)
                  SizedBox(height: box.maxHeight * .65, child: chat),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: about,
                ),
              ],
            ),
          ),
          if (wide && chatOpen) SizedBox(width: 340, child: chat),
        ],
      );
    },
  );
}
