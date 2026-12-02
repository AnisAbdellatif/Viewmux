import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import 'settings_layout.dart';

/// A cookies.txt the viewer exported themselves.
///
/// A plain path field rather than a file picker: a native dialog needs another
/// package, and anyone exporting a cookie jar already knows where they put it.
class CookieFileField extends ConsumerStatefulWidget {
  const CookieFileField({super.key});

  @override
  ConsumerState<CookieFileField> createState() => _CookieFileFieldState();
}

class _CookieFileFieldState extends ConsumerState<CookieFileField> {
  late final _controller = TextEditingController(
    text: ref.read(preferencesProvider).cookieFile ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = ref.watch(
      preferencesProvider.select((preferences) => preferences.cookieFile),
    );
    final theme = Theme.of(context);
    // Checked here rather than at resolve time, where a missing file comes
    // back as a yt-dlp error with no obvious cause.
    final missing = path != null && !File(path).existsSync();

    return SettingsField(
      label: '',
      hint:
          'Path to a Netscape-format cookies.txt, exported from a browser you '
          'are signed into YouTube with — any "cookies.txt" extension does it. '
          'The jar goes stale when that session does, so re-export if streams '
          'stop resolving.',
      child: TextField(
        controller: _controller,
        style: theme.textTheme.bodySmall,
        decoration: InputDecoration(
          isDense: true,
          border: const OutlineInputBorder(),
          hintText: r'C:\Users\you\cookies.txt',
          errorText: missing ? 'No file at that path' : null,
          suffixIcon: IconButton(
            tooltip: 'Save path',
            icon: const Icon(Icons.check, size: 18),
            onPressed: () => ref
                .read(preferencesProvider.notifier)
                .setCookieFile(_controller.text),
          ),
        ),
        onSubmitted: ref.read(preferencesProvider.notifier).setCookieFile,
      ),
    );
  }
}
