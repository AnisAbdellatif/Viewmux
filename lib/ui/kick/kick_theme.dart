/// kick.com's palette and number formats, shared by the desktop and web
/// builds so the two cannot drift. Web-safe: nothing here may import dart:io.
library;

import 'package:material_ui/material_ui.dart';

const kickPage = Color(0xff090b0f);
const kickSurface = Color(0xff181b1f);
const kickLine = Color(0xff24272c);
const kickGreen = Color(0xff53fc18);
const kickMuted = Color(0xffa9adb5);

/// A fall, beside kickGreen's rise.
const kickRed = Color(0xffff5c5c);

/// 1.2K, 3M: how Kick abbreviates a count.
String compactCount(int n) => switch (n) {
  >= 1000000 => '${(n / 1000000).toStringAsFixed(1)}M',
  >= 1000 => '${(n / 1000).toStringAsFixed(1)}K',
  _ => '$n',
}.replaceFirst('.0', '');

/// 12,345: a count written out in full.
String groupedCount(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
