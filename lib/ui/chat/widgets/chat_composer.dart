import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/kick_emote.dart';
import '../controllers/kick_chat_controller.dart';
import 'chat_inline.dart';

/// The chat's message box, with an emote and emoji picker above it.
///
/// Signed out it stays a disabled box that says so: watching a chat never
/// needs an account, only talking in it does. The picker opens inline rather
/// than as a popup — the column is too narrow to anchor one to.
class ChatComposer extends ConsumerStatefulWidget {
  const ChatComposer({required this.channel, required this.tabId, super.key});

  final String channel;
  final int tabId;

  @override
  ConsumerState<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends ConsumerState<ChatComposer> {
  /// Kick's own limit for a chat message.
  static const _maxLength = 500;

  final _text = _EmoteTextController();
  final _focus = FocusNode();
  var _pickerOpen = false;
  var _sending = false;
  String? _error;

  /// Matches `:smi` just before the cursor, at the start or after a space.
  static final _trigger = RegExp(r'(?:^|\s)(:[\w+-]{2,})$');
  static const _maxSuggestions = 5;

  List<_Suggestion> _suggestions = const [];

  /// Bumped per lookup so a slow answer never overwrites a newer one.
  var _lookup = 0;

  @override
  void initState() {
    super.initState();
    _text.addListener(_suggest);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _suggest() async {
    final request = ++_lookup;
    final sel = _text.selection;
    final before = sel.isValid && sel.isCollapsed
        ? _text.text.substring(0, sel.start)
        : '';
    final word = _trigger.firstMatch(before)?.group(1);
    if (word == null) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = const []);
      return;
    }
    final query = word.substring(1).toLowerCase();

    final found = <_Suggestion>[];
    try {
      final sets = await ref.read(kickEmotesProvider(widget.channel).future);
      final emotes =
          [for (final set in sets) ...set.emotes]
              .where((e) => e.name.toLowerCase().contains(query))
              .toList()
            ..sort((a, b) {
              final pa = a.name.toLowerCase().startsWith(query) ? 0 : 1;
              final pb = b.name.toLowerCase().startsWith(query) ? 0 : 1;
              return pa.compareTo(pb);
            });
      found.addAll(emotes.take(4).map(_Suggestion.emote));
      final emoji = await EmojiPickerUtils().searchEmoji(
        query,
        defaultEmojiSet,
      );
      found.addAll(emoji.take(_maxSuggestions).map(_Suggestion.emoji));
    } on Object {
      // No suggestions beats an error under the box.
    }
    if (!mounted || request != _lookup) return;
    setState(() => _suggestions = found.take(_maxSuggestions).toList());
  }

  /// Swaps the `:query` before the cursor for [suggestion].
  void _accept(_Suggestion suggestion) {
    final at = _text.selection.start;
    final start = _trigger.firstMatch(_text.text.substring(0, at))?.start;
    if (start == null) return;
    final colon = _text.text.indexOf(':', start);
    final emote = suggestion.emote;
    final value = '${emote == null ? suggestion.insert : _text.encode(emote)} ';
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(colon, at, value),
      selection: TextSelection.collapsed(offset: colon + value.length),
    );
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final text = _text.wire.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await ref
        .read(kickChatProvider(widget.tabId).notifier)
        .send(text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
      if (error == null) _text.clear();
    });
    _focus.requestFocus();
  }

  /// Inserts [value] at the cursor (or the end, if the field never had one).
  void _insert(String value) {
    final sel = _text.selection;
    final at = sel.isValid ? sel.start : _text.text.length;
    final end = sel.isValid ? sel.end : at;
    final next = _text.text.replaceRange(at, end, value);
    if (next.length > _maxLength) return;
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + value.length),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(kickAuthProvider.select((a) => a.value != null));
    final theme = Theme.of(context);
    // Scrolls rather than overflows when the window is too short for the
    // picker or the suggestions; reversed so the box itself stays in view.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: SingleChildScrollView(
        reverse: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_pickerOpen && signedIn)
              SizedBox(
                height: 440,
                child: _Picker(
                  channel: widget.channel,
                  text: _text,
                  onEmote: (e) => _insert('${_text.encode(e)} '),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_suggestions.isNotEmpty)
                    _SuggestionList(items: _suggestions, onPick: _accept),
                  Focus(
                    // Tab takes the first suggestion instead of moving focus.
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.tab &&
                          _suggestions.isNotEmpty) {
                        _accept(_suggestions.first);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      enabled: signedIn,
                      maxLength: _maxLength,
                      maxLines: 1,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        counterText: '',
                        hintText: signedIn
                            ? 'Send a message'
                            : 'Sign in to Kick in Settings to chat',
                        prefixIcon: IconButton(
                          tooltip: 'Emotes and emoji',
                          icon: Icon(
                            _pickerOpen
                                ? Icons.keyboard
                                : Icons.sentiment_satisfied_alt,
                          ),
                          onPressed: signedIn
                              ? () => setState(() => _pickerOpen = !_pickerOpen)
                              : null,
                        ),
                        suffixIcon: IconButton(
                          tooltip: 'Send',
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.send),
                          onPressed: signedIn && !_sending ? _send : null,
                        ),
                      ),
                    ),
                  ),
                  if (_error case final error?)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        error,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One autocomplete candidate: a Kick emote or a Unicode emoji.
final class _Suggestion {
  const _Suggestion({
    required this.label,
    required this.insert,
    this.url,
    this.emote,
  });

  _Suggestion.emote(KickEmote e)
    : this(label: e.name, insert: e.token, url: e.url, emote: e);

  _Suggestion.emoji(Emoji e) : this(label: e.name, insert: e.emoji);

  final String label;

  /// What replaces the typed `:query`.
  final String insert;

  final KickEmote? emote;

  /// Set for an emote; an emoji is drawn as its own character.
  final String? url;
}

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({required this.items, required this.onPick});

  final List<_Suggestion> items;
  final ValueChanged<_Suggestion> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF12151B),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in items)
            InkWell(
              onTap: () => onPick(item),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: item.url != null
                          ? ChatImage(
                              url: item.url!,
                              height: 24,
                              width: 24,
                              fallback: item.label,
                            )
                          : Text(
                              item.insert,
                              style: const TextStyle(fontSize: 20),
                            ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.label,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Kick emotes in one tab, Unicode emoji in the other.
class _Picker extends StatelessWidget {
  const _Picker({
    required this.channel,
    required this.text,
    required this.onEmote,
  });

  final String channel;
  final TextEditingController text;
  final ValueChanged<KickEmote> onEmote;

  static const _background = Color(0xFF12151B);

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: ColoredBox(
        color: _background,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: 'Emotes'),
                Tab(text: 'Emoji'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _EmoteGrid(channel: channel, onPick: onEmote),
                  EmojiPicker(
                    textEditingController: text,
                    config: const Config(
                      height: null,
                      emojiViewConfig: EmojiViewConfig(
                        columns: 8,
                        backgroundColor: _background,
                      ),
                      categoryViewConfig: CategoryViewConfig(
                        backgroundColor: _background,
                      ),
                      // Only for its search button; backspace is the keyboard's.
                      bottomActionBarConfig: BottomActionBarConfig(
                        showBackspaceButton: false,
                        backgroundColor: _background,
                        buttonColor: _background,
                      ),
                      searchViewConfig: SearchViewConfig(
                        backgroundColor: _background,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmoteGrid extends ConsumerWidget {
  const _EmoteGrid({required this.channel, required this.onPick});

  final String channel;
  final ValueChanged<KickEmote> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sets = ref.watch(kickEmotesProvider(channel));
    return sets.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(child: Text('Could not load emotes.')),
      data: (sets) => sets.isEmpty
          ? const Center(child: Text('No emotes available.'))
          : ListView(
              padding: const EdgeInsets.all(8),
              children: [
                for (final set in sets) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                    child: Text(
                      set.name,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final emote in set.emotes)
                        Tooltip(
                          message: emote.subscribersOnly
                              ? '${emote.name} (subscribers)'
                              : emote.name,
                          child: InkWell(
                            onTap: () => onPick(emote),
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Opacity(
                                opacity: emote.subscribersOnly ? 0.45 : 1,
                                child: ChatImage(
                                  url: emote.url,
                                  height: 32,
                                  width: 32,
                                  fallback: emote.name,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

/// A text controller that draws emotes as pictures.
///
/// Each emote in the field is one private-use character, so it is one code
/// unit like the image that replaces it and the cursor, selection and
/// backspace all behave as for any other character. [wire] turns them back
/// into the `[emote:id:name]` text Kick expects.
final class _EmoteTextController extends TextEditingController {
  static const _first = 0xE000;
  static const _size = 22.0;

  final _byChar = <int, KickEmote>{};
  final _charOf = <int, int>{};

  String encode(KickEmote emote) {
    final code = _charOf.putIfAbsent(emote.id, () {
      final next = _first + _byChar.length;
      _byChar[next] = emote;
      return next;
    });
    return String.fromCharCode(code);
  }

  String get wire =>
      text.runes.map((r) => _byChar[r]?.token ?? String.fromCharCode(r)).join();

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_byChar.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final children = <InlineSpan>[];
    final plain = StringBuffer();
    void flush() {
      if (plain.isEmpty) return;
      children.add(TextSpan(text: plain.toString()));
      plain.clear();
    }

    for (final unit in text.codeUnits) {
      if (_byChar[unit] case final emote?) {
        flush();
        children.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: ChatImage(
              url: emote.url,
              height: _size,
              width: _size,
              fallback: emote.name,
            ),
          ),
        );
      } else {
        plain.writeCharCode(unit);
      }
    }
    flush();
    return TextSpan(style: style, children: children);
  }
}
