import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// The search bar at the top of a tab.
///
/// Takes either a query or a YouTube link; the tab decides which it got. Owns
/// its own [TextEditingController] because the text is view state — nothing
/// else hears about it until submit.
class SearchField extends StatefulWidget {
  const SearchField({
    required this.onSubmit,
    required this.busy,
    this.initialText = '',
    this.enabled = true,
    super.key,
  });

  final ValueChanged<String> onSubmit;
  final bool busy;

  /// Seeds the field when the view is first built — used to show the tab's
  /// current video, the way an address bar does. Later edits are the field's
  /// own; this is not a controlled value.
  final String initialText;
  final bool enabled;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  late final _controller = TextEditingController(text: widget.initialText);
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  // The tab navigated (a channel opened from results, back/forward): show
  // where it is now, like an address bar.
  @override
  void didUpdateWidget(SearchField old) {
    super.didUpdateWidget(old);
    if (widget.initialText != old.initialText) {
      _controller.text = widget.initialText;
    }
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onTextChanged)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  // Keeps the clear button and the submit button's enabled state in step.
  void _onTextChanged() => setState(() {});

  bool get _canSubmit =>
      widget.enabled && !widget.busy && _controller.text.trim().isNotEmpty;

  void _submit() {
    if (!_canSubmit) return;
    _focusNode.unfocus();
    widget.onSubmit(_controller.text.trim());
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _controller.text = text;
    _submit();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            enabled: widget.enabled,
            autofocus: true,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'Search YouTube, or paste a link',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              isDense: true,
              suffixIcon: _controller.text.isEmpty
                  ? IconButton(
                      icon: const Icon(Icons.content_paste_go),
                      tooltip: 'Paste and go',
                      onPressed: widget.enabled ? _paste : null,
                    )
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear',
                      onPressed: _controller.clear,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          height: 44,
          child: FilledButton.icon(
            onPressed: _canSubmit ? _submit : null,
            icon: widget.busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward),
            label: Text(widget.busy ? 'Loading' : 'Go'),
          ),
        ),
      ],
    );
  }
}
