import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models/kick_follow.dart';
import 'kick_data.dart';
import 'kick_theme.dart';

/// Inline Kick channel input with live channel suggestions underneath.
class KickFindChannelField extends ConsumerStatefulWidget {
  const KickFindChannelField({required this.onSubmit, super.key});

  final ValueChanged<String> onSubmit;

  @override
  ConsumerState<KickFindChannelField> createState() =>
      _KickFindChannelFieldState();
}

class _KickFindChannelFieldState extends ConsumerState<KickFindChannelField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _link = LayerLink();
  final _overlay = OverlayPortalController();
  final _fieldKey = GlobalKey();

  Timer? _debounce;
  int _requestId = 0;
  bool _loading = false;
  List<KickChannelStatus> _suggestions = const [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (_focus.hasFocus) {
      if (_loading || _suggestions.isNotEmpty) _overlay.show();
    } else {
      _overlay.hide();
    }
  }

  double _fieldWidth() {
    final box = _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.size.width ?? 300;
  }

  void _onChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    final query = value.trim();
    final bare = query.startsWith('@') ? query.substring(1) : query;
    // Kick's search endpoint rejects < 3 chars, and URLs don't need search.
    if (bare.length < 3 || bare.contains('/') || bare.contains('.')) {
      _requestId++;
      if (_loading || _suggestions.isNotEmpty) {
        setState(() {
          _loading = false;
          _suggestions = const [];
        });
      }
      _overlay.hide();
      return;
    }

    setState(() => _loading = true);
    if (_focus.hasFocus) _overlay.show();
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(bare));
  }

  Future<void> _search(String query) async {
    final id = ++_requestId;
    try {
      final results = await ref
          .read(kickChannelSourceProvider)
          .searchChannels(query);
      if (!mounted || id != _requestId) return;
      setState(() {
        _loading = false;
        _suggestions = results;
      });
      if (_focus.hasFocus && results.isNotEmpty) {
        _overlay.show();
      } else {
        _overlay.hide();
      }
    } catch (_) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _loading = false;
        _suggestions = const [];
      });
      _overlay.hide();
    }
  }

  void _submit(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    _requestId++;
    _overlay.hide();
    _focus.unfocus();
    widget.onSubmit(trimmed);
  }

  void _clear() {
    _debounce?.cancel();
    _requestId++;
    _controller.clear();
    setState(() {
      _loading = false;
      _suggestions = const [];
    });
    _overlay.hide();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _overlay,
        overlayChildBuilder: (context) => Positioned(
          width: _fieldWidth(),
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomLeft,
            followerAnchor: Alignment.topLeft,
            offset: const Offset(0, 6),
            child: TextFieldTapRegion(
              child: _SuggestionsDropdown(
                loading: _loading,
                suggestions: _suggestions,
                onSelect: (channel) {
                  _controller.text = channel.slug;
                  _controller.selection = TextSelection.collapsed(
                    offset: channel.slug.length,
                  );
                  _submit(channel.slug);
                },
              ),
            ),
          ),
        ),
        child: SizedBox(
          key: _fieldKey,
          height: 38,
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            style: const TextStyle(fontSize: 13),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_\-/:.@]')),
            ],
            textInputAction: TextInputAction.search,
            onChanged: _onChanged,
            onSubmitted: _submit,
            decoration: InputDecoration(
              hintText: 'Find channel',
              hintStyle: const TextStyle(color: kickMuted, fontSize: 13),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 9,
              ),
              prefixIcon: const Icon(Icons.search, size: 18, color: kickMuted),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 36,
              ),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.close, size: 16, color: kickMuted),
                      onPressed: _clear,
                    ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 32,
                minHeight: 32,
              ),
              filled: true,
              fillColor: kickSurface,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: kickLine),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: kickGreen),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestionsDropdown extends StatelessWidget {
  const _SuggestionsDropdown({
    required this.loading,
    required this.suggestions,
    required this.onSelect,
  });

  final bool loading;
  final List<KickChannelStatus> suggestions;
  final ValueChanged<KickChannelStatus> onSelect;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kickSurface,
      elevation: 8,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: kickLine),
          borderRadius: BorderRadius.circular(8),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: loading && suggestions.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: kickGreen,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  shrinkWrap: true,
                  itemCount: suggestions.length,
                  itemBuilder: (context, index) {
                    final channel = suggestions[index];
                    final display = channel.name ?? channel.slug;
                    return InkWell(
                      onTap: () => onSelect(channel),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            _SuggestionAvatar(
                              label: display,
                              url: channel.avatarUrl,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          display,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (channel.verified)
                                        const Padding(
                                          padding: EdgeInsets.only(left: 4),
                                          child: Icon(
                                            Icons.verified,
                                            size: 14,
                                            color: kickGreen,
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (display.toLowerCase() != channel.slug)
                                    Text(
                                      '@${channel.slug}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: kickMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (channel.isLive) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: kickGreen,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'LIVE',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _SuggestionAvatar extends StatelessWidget {
  const _SuggestionAvatar({required this.label, this.url});

  final String label;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final initial = label.isEmpty ? '?' : label[0].toUpperCase();
    return CircleAvatar(
      radius: 14,
      backgroundColor: kickLine,
      foregroundImage: url != null && url!.isNotEmpty
          ? NetworkImage(url!)
          : null,
      onForegroundImageError: url != null && url!.isNotEmpty ? (_, _) {} : null,
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white70,
        ),
      ),
    );
  }
}
