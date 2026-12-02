import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/connection_controller.dart';

/// Raw AT/OBD command console with a timestamped traffic log.
class TerminalPage extends StatefulWidget {
  const TerminalPage({super.key, required this.controller});

  final ConnectionController controller;

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final List<String> _history = [];
  int _historyPos = 0;
  bool _followTail = true;

  static const _quick = [
    ('ATI', 'Adapter version'),
    ('ATRV', 'Battery voltage'),
    ('ATDP', 'Protocol name'),
    ('0100', 'Supported PIDs 01-20'),
    ('0101', 'MIL + readiness'),
    ('010C', 'Engine RPM'),
    ('03', 'Stored DTCs'),
    ('07', 'Pending DTCs'),
    ('0902', 'VIN'),
  ];

  TrafficLog get _log => widget.controller.log;

  @override
  void initState() {
    super.initState();
    _log.addListener(_onLog);
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final atEnd = _scroll.position.pixels >= _scroll.position.maxScrollExtent - 24;
      if (atEnd != _followTail) setState(() => _followTail = atEnd);
    });
  }

  @override
  void dispose() {
    _log.removeListener(_onLog);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onLog() {
    if (!mounted) return;
    setState(() {});
    if (_followTail) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  void _send([String? text]) {
    final cmd = (text ?? _input.text).trim();
    if (cmd.isEmpty) return;
    if (_history.isEmpty || _history.last != cmd) _history.add(cmd);
    _historyPos = _history.length;
    _input.clear();
    _followTail = true;
    widget.controller.sendRaw(cmd);
    _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _history.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _historyPos = (_historyPos - 1).clamp(0, _history.length - 1);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _historyPos = (_historyPos + 1).clamp(0, _history.length);
    } else {
      return KeyEventResult.ignored;
    }
    final text = _historyPos < _history.length ? _history[_historyPos] : '';
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = _log.entries;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (cmd, tip) in _quick)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Tooltip(
                            message: tip,
                            child: ActionChip(label: Text(cmd), onPressed: () => _send(cmd)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy log',
                icon: const Icon(Icons.copy_all),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _log.export()));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Log copied to clipboard')),
                  );
                },
              ),
              IconButton(
                tooltip: 'Clear log',
                icon: const Icon(Icons.delete_sweep),
                onPressed: _log.clear,
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: SelectionArea(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: entries.length,
              itemBuilder: (context, i) => _line(entries[i], scheme),
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: _onKey,
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(
                      hintText: 'AT or OBD command, e.g. ATZ, 010C, 03',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _send, child: const Text('Send')),
            ],
          ),
        ),
      ],
    );
  }

  Widget _line(TrafficEntry e, ColorScheme scheme) {
    final (prefix, color) = switch (e.kind) {
      TrafficKind.tx => ('>', scheme.primary),
      TrafficKind.rx => ('<', scheme.onSurface),
      TrafficKind.info => ('·', scheme.outline),
      TrafficKind.error => ('!', scheme.error),
    };
    final t = e.time;
    String two(int v) => v.toString().padLeft(2, '0');
    final ts = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
    return Text(
      '$ts $prefix ${e.text}',
      style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: color, height: 1.35),
    );
  }
}
