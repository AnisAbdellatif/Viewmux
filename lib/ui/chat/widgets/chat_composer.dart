import 'dart:math' as math;

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:material_ui/material_ui.dart';
// The emoji plugin still depends on the SDK's distinct Material types.
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    as sdk
    show DefaultMaterialLocalizations, Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/kick_emote.dart';
import 'chat_inline.dart';

/// The chat's message box, with an emote and emoji picker above it.
///
/// Signed out it stays a disabled box that says so: watching a chat never
/// needs an account, only talking in it does. The picker opens inline rather
/// than as a popup — the column is too narrow to anchor one to.
///
/// Shared by the desktop chat and the web one: each hands in its own account
/// state, emote source and send path, so nothing here knows which it is in.
class ChatComposer extends ConsumerStatefulWidget {
  const ChatComposer({
    required this.signedIn,
    required this.emotes,
    required this.onSend,
    this.signedOutHint = 'Sign in to Kick in Settings to chat',
    this.accessory,
    super.key,
  });

  final bool signedIn;

  /// The emote sets the chat accepts; a failure should read as an empty list.
  final FutureProvider<List<KickEmoteSet>> emotes;

  /// Sends the wire text; returns Kick's refusal, or null once it went.
  final Future<String?> Function(String text) onSend;

  final String signedOutHint;

  /// Drawn right of the input, e.g. the channel-points pill.
  final Widget? accessory;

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

  /// Tab cycling: the suggestions Tab walks through, which one is in the
  /// text, and where it sits. Any edit or cursor move ends it.
  var _cycle = const <_Suggestion>[];
  var _cycleIndex = 0;
  var _cycleColon = 0;
  var _cycleEnd = 0;
  var _cycleText = '';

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

  /// True while Tab itself edits the text, so the listener leaves state alone.
  var _replacing = false;

  Future<void> _suggest() async {
    if (_replacing) return;
    final request = ++_lookup;
    final sel = _text.selection;
    if (_cycle.isNotEmpty &&
        (_text.text != _cycleText ||
            !sel.isCollapsed ||
            sel.start != _cycleEnd)) {
      _cycle = const [];
    }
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
      final sets = await ref.read(widget.emotes.future);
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
    _replace(suggestion, _text.text.indexOf(':', start), at);
  }

  /// Tab: the first suggestion, then each further Tab the next, wrapping.
  void _tab() {
    final cycling =
        _cycle.isNotEmpty &&
        _text.text == _cycleText &&
        _text.selection.isCollapsed &&
        _text.selection.start == _cycleEnd;
    if (cycling) {
      setState(() => _cycleIndex = (_cycleIndex + 1) % _cycle.length);
      _replace(_cycle[_cycleIndex], _cycleColon, _cycleEnd);
      return;
    }
    final items = _suggestions;
    final at = _text.selection.start;
    final start = _trigger.firstMatch(_text.text.substring(0, at))?.start;
    if (start == null) return;
    final colon = _text.text.indexOf(':', start);
    _replace(items.first, colon, at);
    setState(() {
      _cycle = items;
      _cycleIndex = 0;
    });
  }

  void _replace(_Suggestion suggestion, int colon, int at) {
    final emote = suggestion.emote;
    final value = '${emote == null ? suggestion.insert : _text.encode(emote)} ';
    _replacing = true;
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(colon, at, value),
      selection: TextSelection.collapsed(offset: colon + value.length),
    );
    _replacing = false;
    _cycleColon = colon;
    _cycleEnd = colon + value.length;
    _cycleText = _text.text;
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final text = _text.wire.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.onSend(text);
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
    final signedIn = widget.signedIn;
    final theme = Theme.of(context);
    final field = Focus(
      // Tab takes the first suggestion instead of moving focus.
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.tab &&
            (_suggestions.isNotEmpty || _cycle.isNotEmpty)) {
          _tab();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        controller: _text,
        focusNode: _focus,
        enabled: signedIn,
        maxLength: _maxLength,
        // Wraps and grows to 5 lines, then scrolls. keyboardType.text (not the
        // multiline default a maxLines > 1 implies) keeps Enter as "send".
        minLines: 1,
        maxLines: 5,
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.send,
        onSubmitted: (_) => _send(),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          counterText: '',
          hintText: signedIn ? 'Send a message' : widget.signedOutHint,
          prefixIcon: IconButton(
            tooltip: 'Emotes and emoji',
            icon: Icon(
              _pickerOpen ? Icons.keyboard : Icons.sentiment_satisfied_alt,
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
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send),
            onPressed: signedIn && !_sending ? _send : null,
          ),
        ),
      ),
    );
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
                  emotes: widget.emotes,
                  text: _text,
                  onEmote: (e) => _insert('${_text.encode(e)} '),
                  onEmoji: _insert,
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_suggestions.isNotEmpty)
                    _SuggestionList(
                      items: _suggestions,
                      selected: _cycle.isEmpty ? -1 : _cycleIndex,
                      onPick: _accept,
                    ),
                  if (widget.accessory == null)
                    field
                  else
                    Row(
                      children: [
                        Expanded(child: field),
                        const SizedBox(width: 8),
                        widget.accessory!,
                      ],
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
  const _SuggestionList({
    required this.items,
    required this.selected,
    required this.onPick,
  });

  final int selected;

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
          for (final (i, item) in items.indexed)
            InkWell(
              onTap: () => onPick(item),
              child: Container(
                color: i == selected ? const Color(0xFF2A3140) : null,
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
            ),
        ],
      ),
    );
  }
}

/// Kick emotes in one tab, Unicode emoji in the other, each with a box that
/// filters what is above it.
class _Picker extends StatefulWidget {
  const _Picker({
    required this.emotes,
    required this.text,
    required this.onEmote,
    required this.onEmoji,
  });

  final FutureProvider<List<KickEmoteSet>> emotes;
  final TextEditingController text;
  final ValueChanged<KickEmote> onEmote;
  final ValueChanged<String> onEmoji;

  static const _background = Color(0xFF12151B);

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  var _emoteQuery = '';
  var _emojiQuery = '';

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: ColoredBox(
        color: _Picker._background,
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
                  _Searchable(
                    hint: 'Search emotes',
                    onChanged: (q) => setState(() => _emoteQuery = q),
                    child: _EmoteGrid(
                      emotes: widget.emotes,
                      query: _emoteQuery,
                      onPick: widget.onEmote,
                    ),
                  ),
                  _Searchable(
                    hint: 'Search emoji',
                    onChanged: (q) => setState(() => _emojiQuery = q),
                    child: _emojiQuery.trim().isEmpty
                        // The plugin uses SDK Material types, not material_ui's.
                        ? Localizations.override(
                            context: context,
                            delegates: const [
                              sdk.DefaultMaterialLocalizations.delegate,
                            ],
                            child: sdk.Material(
                              type: sdk.MaterialType.transparency,
                              child: EmojiPicker(
                                textEditingController: widget.text,
                                config: const Config(
                                  height: null,
                                  emojiViewConfig: EmojiViewConfig(
                                    columns: 8,
                                    backgroundColor: _Picker._background,
                                  ),
                                  categoryViewConfig: CategoryViewConfig(
                                    backgroundColor: _Picker._background,
                                  ),
                                  // The box below replaces the built-in search.
                                  bottomActionBarConfig: BottomActionBarConfig(
                                    enabled: false,
                                  ),
                                ),
                              ),
                            ),
                          )
                        : _EmojiResults(
                            key: ValueKey(_emojiQuery.trim()),
                            query: _emojiQuery.trim(),
                            onPick: widget.onEmoji,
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

/// [child] with a text box under it that reports each change.
class _Searchable extends StatelessWidget {
  const _Searchable({
    required this.hint,
    required this.onChanged,
    required this.child,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: child),
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              isDense: true,
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.search, size: 18),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmojiResults extends StatefulWidget {
  const _EmojiResults({required this.query, required this.onPick, super.key});

  final String query;
  final ValueChanged<String> onPick;

  @override
  State<_EmojiResults> createState() => _EmojiResultsState();
}

class _EmojiResultsState extends State<_EmojiResults> {
  late final _results = EmojiPickerUtils().searchEmoji(
    widget.query,
    defaultEmojiSet,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Emoji>>(
      future: _results,
      builder: (context, snapshot) {
        final found = snapshot.data;
        if (found == null) return const SizedBox.shrink();
        if (found.isEmpty) return const Center(child: Text('No emoji found.'));
        return GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 8,
          ),
          padding: const EdgeInsets.all(8),
          itemCount: found.length,
          itemBuilder: (_, index) {
            final emoji = found[index];
            return Tooltip(
              message: emoji.name,
              child: InkWell(
                onTap: () => widget.onPick(emoji.emoji),
                child: Center(
                  child: Text(
                    emoji.emoji,
                    style: const TextStyle(fontSize: 24),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _EmoteGrid extends ConsumerWidget {
  const _EmoteGrid({
    required this.emotes,
    required this.query,
    required this.onPick,
  });

  final FutureProvider<List<KickEmoteSet>> emotes;
  final String query;
  final ValueChanged<KickEmote> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sets = ref.watch(emotes);
    return sets.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(child: Text('Could not load emotes.')),
      data: (all) {
        final q = query.trim().toLowerCase();
        final sets = [
          for (final set in all)
            (
              name: set.name,
              emotes: [
                for (final e in set.emotes)
                  if (e.name.toLowerCase().contains(q)) e,
              ],
            ),
        ].where((set) => set.emotes.isNotEmpty).toList();
        return sets.isEmpty
            ? Center(
                child: Text(
                  all.isEmpty ? 'No emotes available.' : 'No emotes found.',
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) {
                  // Match the old Wrap's 36 px tiles and 4 px gaps.
                  final width = constraints.maxWidth - 16;
                  final columns = math.max(1, ((width + 4) / 40).floor());
                  final remainder = math.max(0.0, width - (columns * 40 - 4));
                  return CustomScrollView(
                    slivers: [
                      for (final (index, set) in sets.indexed) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              12,
                              index == 0 ? 16 : 8,
                              12,
                              4,
                            ),
                            child: Text(
                              set.name,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(8, 0, 8 + remainder, 0),
                          sliver: SliverGrid.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  mainAxisExtent: 36,
                                  crossAxisSpacing: 4,
                                  mainAxisSpacing: 4,
                                ),
                            itemCount: set.emotes.length,
                            itemBuilder: (_, index) {
                              final emote = set.emotes[index];
                              return Tooltip(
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
                              );
                            },
                          ),
                        ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 8)),
                    ],
                  );
                },
              );
      },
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
