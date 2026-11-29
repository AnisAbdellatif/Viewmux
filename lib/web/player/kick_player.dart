import 'package:flutter/material.dart';

/// STUB — the player task replaces this. Plays [slug]'s live stream with the
/// Amazon IVS Player in a `<video>` element, with its own controls.
class KickPlayer extends StatelessWidget {
  const KickPlayer({required this.slug, super.key});
  final String slug;

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: Colors.black, child: Center(child: Text('player: $slug')));
}
