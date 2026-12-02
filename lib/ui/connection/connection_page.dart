import 'package:material_ui/material_ui.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:obd_core/obd_core.dart';

import '../../platform/android_transports.dart';
import '../../platform/ble_transport.dart';
import '../../platform/classic_bluetooth.dart';
import '../../platform/linux_rfcomm.dart' show isBdAddr;
import '../../platform/serial_transport.dart';
import '../../state/connection_controller.dart';
import '../../state/connection_settings.dart';
import '../common/status_colors.dart';

class ConnectionPage extends StatefulWidget {
  const ConnectionPage({super.key, required this.controller});

  final ConnectionController controller;

  @override
  State<ConnectionPage> createState() => _ConnectionPageState();
}

class _ConnectionPageState extends State<ConnectionPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  List<SerialPortEntry> _serialPorts = const [];

  ConnectionController get c => widget.controller;
  ConnectionSettings get s => c.settings;

  @override
  void initState() {
    super.initState();
    _host = TextEditingController(text: s.host);
    _port = TextEditingController(text: '${s.port}');
    _refreshPorts();
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  void _refreshPorts() {
    try {
      _serialPorts = SerialTransport.listPorts();
    } catch (e) {
      _serialPorts = const [];
    }
    if (s.serialPort == null && _serialPorts.isNotEmpty) {
      s.serialPort = _serialPorts.first.name;
    }
    if (mounted) setState(() {});
  }

  void _applyFields() {
    s.host = _host.text.trim();
    s.port = int.tryParse(_port.text.trim()) ?? 35000;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final locked = c.isBusy || c.isConnected;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _settingsCard(context, locked),
                    const SizedBox(height: 16),
                    _statusCard(context),
                    if (c.info != null) ...[
                      const SizedBox(height: 16),
                      _infoCard(context, c.info!),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _settingsCard(BuildContext context, bool locked) {
    final kinds = TransportKind.values
        .where((k) => k != TransportKind.serial || SerialTransport.isSupported)
        .where((k) => k != TransportKind.ble || BleTransport.isSupported)
        .where((k) => k != TransportKind.btClassic || ClassicBluetooth.isSupported)
        .where((k) => k != TransportKind.usb || UsbOtgTransport.isSupported)
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Adapter', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            DropdownButtonFormField<TransportKind>(
              initialValue: kinds.contains(s.kind) ? s.kind : TransportKind.demo,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Connection type'),
              items: [
                for (final k in kinds) DropdownMenuItem(value: k, child: Text(k.label)),
              ],
              onChanged: locked ? null : (k) => setState(() => s.kind = k!),
            ),
            const SizedBox(height: 12),
            ..._transportFields(locked),
            const SizedBox(height: 12),
            DropdownButtonFormField<ObdProtocol>(
              initialValue: s.protocol,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'OBD protocol',
                helperText: 'Automatic works for almost every car. A fixed protocol connects faster.',
              ),
              items: [
                for (final p in ObdProtocol.values)
                  DropdownMenuItem(
                    value: p,
                    child: Text('${p.code}  ${p.description}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: locked ? null : (p) => setState(() => s.protocol = p!),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reconnect automatically'),
              subtitle: const Text('If the link drops, try again a few times and resume live data.'),
              value: s.autoReconnect,
              onChanged: (v) => setState(() {
                s.autoReconnect = v;
                s.save();
              }),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (c.isConnected || c.isBusy)
                  OutlinedButton.icon(
                    onPressed: c.isBusy ? null : c.disconnect,
                    icon: const Icon(Icons.link_off),
                    label: const Text('Disconnect'),
                  )
                else
                  FilledButton.icon(
                    onPressed: () {
                      _applyFields();
                      c.connect();
                    },
                    icon: const Icon(Icons.link),
                    label: const Text('Connect'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _transportFields(bool locked) {
    switch (s.kind) {
      case TransportKind.demo:
        return [
          const Text(
            'Uses a built-in simulated car (CAN, two ECUs, stored/pending '
            'DTCs, VIN, live data). No adapter needed.',
          ),
        ];
      case TransportKind.wifi:
        return [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _host,
                  enabled: !locked,
                  decoration: const InputDecoration(labelText: 'Host / IP'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _port,
                  enabled: !locked,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Port'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Join the adapter\'s Wi-Fi network first. Most adapters use 192.168.0.10:35000.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
      case TransportKind.ble:
        final chosen = s.bleDeviceId == null
            ? 'No adapter chosen'
            : '${s.bleDeviceName?.isNotEmpty == true ? s.bleDeviceName : 'Unnamed device'}  (${s.bleDeviceId})';
        return [
          Row(
            children: [
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Adapter'),
                  child: Text(chosen, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: locked ? null : _scanBle,
                icon: const Icon(Icons.bluetooth_searching),
                label: const Text('Scan'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'For BLE adapters such as Vgate iCar Pro BLE, OBDLink CX or Veepeak BLE. '
            'No pairing needed: plug the adapter in, turn the ignition on, then scan. '
            'Classic Bluetooth adapters (PIN 1234/0000) use the Serial option instead.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
      case TransportKind.btClassic:
        final chosen = s.btAddress == null
            ? 'No adapter chosen'
            : '${s.btName?.isNotEmpty == true ? s.btName : 'Unnamed'}  (${s.btAddress})';
        return [
          Row(
            children: [
              Expanded(
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Adapter'),
                  child: Text(chosen, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: locked ? null : _pickClassic,
                icon: const Icon(Icons.bluetooth),
                label: const Text('Choose'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Choose a paired adapter, or search for nearby ones: pairing first is not needed. '
            'If the adapter asks for a PIN (usually 1234 or 0000), your system will prompt for it.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
      case TransportKind.usb:
        return [
          DropdownButtonFormField<int>(
            initialValue: SerialTransport.baudRates.contains(s.baudRate) ? s.baudRate : 38400,
            decoration: const InputDecoration(labelText: 'Baud rate', helperText: 'Most USB adapters: 38400'),
            items: [
              for (final b in SerialTransport.baudRates) DropdownMenuItem(value: b, child: Text('$b')),
            ],
            onChanged: locked ? null : (b) => setState(() => s.baudRate = b!),
          ),
          const SizedBox(height: 4),
          Text(
            'Plug the USB adapter into the phone with an OTG cable. Android asks for permission on the first '
            'connect. FTDI, CH340, CP210x and PL2303 adapters are supported.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
      case TransportKind.serial:
        final names = _serialPorts.map((p) => p.name).toList();
        final current = names.contains(s.serialPort) ? s.serialPort : null;
        return [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('ports:${names.join(',')}'),
                  initialValue: current,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Port'),
                  hint: Text(names.isEmpty ? 'No serial ports found' : 'Choose a port'),
                  items: [
                    for (final p in _serialPorts)
                      DropdownMenuItem(
                        value: p.name,
                        child: Text(
                          p.description.isEmpty ? p.name : '${p.name}  (${p.description})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: locked ? null : (v) => setState(() => s.serialPort = v),
                ),
              ),
              IconButton(
                tooltip: 'Refresh ports',
                onPressed: locked ? null : _refreshPorts,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: SerialTransport.baudRates.contains(s.baudRate) ? s.baudRate : 38400,
            decoration: const InputDecoration(
              labelText: 'Baud rate',
              helperText: 'Most USB adapters: 38400. Bluetooth ports ignore this.',
            ),
            items: [
              for (final b in SerialTransport.baudRates)
                DropdownMenuItem(value: b, child: Text('$b')),
            ],
            onChanged: locked ? null : (b) => setState(() => s.baudRate = b!),
          ),
          const SizedBox(height: 4),
          Text(
            'Bluetooth adapters: pair them in your OS first. They then appear here '
            'as a port (Windows COMx, macOS /dev/cu.*, Linux /dev/rfcomm0 after '
            '"rfcomm bind"). On Linux your user must be in the "uucp" group '
            '(Arch) or "dialout" group (Debian/Ubuntu).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ];
    }
  }

  Future<void> _pickClassic() async {
    final picked = await showDialog<ClassicDevice>(context: context, builder: (_) => const _ClassicPickerDialog());
    if (picked == null) return;
    setState(() {
      s.btAddress = picked.address;
      s.btName = picked.name;
    });
    await s.save();
  }

  Future<void> _scanBle() async {
    final picked = await showDialog<BleFoundDevice>(context: context, builder: (_) => const _BleScanDialog());
    if (picked == null) return;
    setState(() {
      s.bleDeviceId = picked.id;
      s.bleDeviceName = picked.name;
    });
    await s.save();
  }

  Widget _statusCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (c.status) {
      LinkStatus.connected => (Icons.check_circle, StatusColors.of(context).good),
      LinkStatus.connecting => (Icons.hourglass_top, scheme.primary),
      LinkStatus.reconnecting => (Icons.sync_problem, StatusColors.of(context).warning),
      LinkStatus.error => (Icons.error, scheme.error),
      LinkStatus.disconnected => (Icons.power_off, scheme.outline),
    };
    return Card(
      child: ListTile(
        leading: c.isBusy
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3))
            : Icon(icon, color: color),
        title: Text(c.message ?? 'Not connected'),
        subtitle: c.status == LinkStatus.error
            ? const Text('See the Terminal page for the full adapter traffic.')
            : null,
      ),
    );
  }

  Widget _infoCard(BuildContext context, AdapterInfo info) {
    final rows = <(String, String)>[
      ('Adapter', info.identity),
      if (info.deviceDescription != null) ('Description', info.deviceDescription!),
      ('Protocol', info.protocolDescription ?? info.protocol?.description ?? 'Unknown'),
      if (info.protocol != null)
        ('Protocol no.', '${info.protocol!.code}${info.protocolAuto ? ' (auto-detected)' : ''}'),
      ('Battery', info.voltage == null ? 'n/a' : '${info.voltage!.toStringAsFixed(1)} V'),
      ('Vehicle', info.vehicleResponded ? 'Responding' : (info.vehicleError ?? 'Not responding')),
      if (info.unsupportedCommands.isNotEmpty)
        ('Rejected cmds', info.unsupportedCommands.join(', ')),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Adapter info', style: Theme.of(context).textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: 'Re-read battery voltage',
                  onPressed: c.isConnected ? c.refreshVoltage : null,
                  icon: const Icon(Icons.battery_charging_full),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(k, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                    ),
                    Expanded(child: SelectableText(v)),
                  ],
                ),
              ),
            if (info.likelyClone) ...[
              const SizedBox(height: 8),
              Text(
                'This looks like a clone adapter. It should still work, but some '
                'features may be slower or unavailable.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: StatusColors.of(context).warningText),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BleScanDialog extends StatefulWidget {
  const _BleScanDialog();

  @override
  State<_BleScanDialog> createState() => _BleScanDialogState();
}

class _BleScanDialogState extends State<_BleScanDialog> {
  List<BleFoundDevice> _devices = const [];
  StreamSubscription<List<BleFoundDevice>>? _sub;
  bool _scanning = false;
  bool _showAll = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _sub?.cancel();
    setState(() {
      _scanning = true;
      _error = null;
    });
    _sub = BleTransport.scan().listen(
      (d) => setState(() => _devices = d),
      onError: (Object e) => setState(() {
        _error = e is TransportException ? e.message : e.toString();
        _scanning = false;
      }),
      onDone: () => setState(() => _scanning = false),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    final shown = _devices.where((d) => _showAll || d.likelyObd || (d.name?.isNotEmpty ?? false)).toList();
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Bluetooth LE adapters')),
          if (_scanning)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            IconButton(tooltip: 'Scan again', onPressed: _start, icon: const Icon(Icons.refresh)),
        ],
      ),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          children: [
            if (_error != null) ErrorText(_error!),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Show unnamed devices'),
              value: _showAll,
              onChanged: (v) => setState(() => _showAll = v),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        _scanning ? 'Scanning…' : 'No devices found. Is the adapter plugged in and the ignition on?',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: outline),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final d in shown)
                          ListTile(
                            leading: Icon(d.likelyObd ? Icons.directions_car : Icons.bluetooth),
                            title: Text(d.name?.isNotEmpty == true ? d.name! : 'Unnamed device'),
                            subtitle: Text([
                              d.id,
                              if (d.rssi != null) '${d.rssi} dBm',
                              if (d.likelyObd) 'looks like an OBD adapter',
                            ].join(' · ')),
                            onTap: () => Navigator.pop(context, d),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      );
}

/// Bluetooth Classic adapters: paired ones, a live search of nearby ones,
/// and manual entry of an address.
class _ClassicPickerDialog extends StatefulWidget {
  const _ClassicPickerDialog();

  @override
  State<_ClassicPickerDialog> createState() => _ClassicPickerDialogState();
}

class _ClassicPickerDialogState extends State<_ClassicPickerDialog> {
  List<ClassicDevice> _paired = const [];
  List<ClassicDevice> _found = const [];
  String? _pairedError;
  String? _searchError;
  bool _searching = false;
  StreamSubscription<List<ClassicDevice>>? _sub;
  final _manual = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPaired();
    _search();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _loadPaired() async {
    try {
      final p = await ClassicBluetooth.paired();
      if (mounted) setState(() => _paired = p);
    } catch (e) {
      if (mounted) setState(() => _pairedError = e is TransportException ? e.message : '$e');
    }
  }

  void _search() {
    _sub?.cancel();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    _sub = ClassicBluetooth.discover().listen(
      (d) => setState(() => _found = d.where((x) => !x.paired).toList()),
      onError: (Object e) => setState(() {
        _searchError = e is TransportException ? e.message : '$e';
        _searching = false;
      }),
      onDone: () => setState(() => _searching = false),
    );
  }

  Widget _tile(ClassicDevice d) => ListTile(
        dense: true,
        leading: Icon(d.likelyObd ? Icons.directions_car : Icons.bluetooth),
        title: Text(d.name.isEmpty ? 'Unnamed device' : d.name),
        subtitle: Text([
          d.address,
          if (d.rssi != null) '${d.rssi} dBm',
          if (d.likelyObd) 'looks like an OBD adapter',
        ].join(' · ')),
        onTap: () => Navigator.pop(context, d),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outline = theme.colorScheme.outline;
    Widget header(String t, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 0, 4),
          child: Row(children: [
            Expanded(child: Text(t, style: theme.textTheme.labelLarge?.copyWith(color: outline))),
            if (trailing != null) trailing,
          ]),
        );
    final manualOk = isBdAddr(_manual.text);
    return AlertDialog(
      title: const Text('Bluetooth adapters'),
      content: SizedBox(
        width: 480,
        height: 460,
        child: ListView(
          children: [
            header('Paired'),
            if (_pairedError != null) Text(_pairedError!, style: TextStyle(color: theme.colorScheme.error)),
            if (_pairedError == null && _paired.isEmpty) Text('None', style: TextStyle(color: outline)),
            for (final d in _paired) _tile(d),
            header(
              'Nearby (not paired)',
              trailing: _searching
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : TextButton(onPressed: _search, child: const Text('Search again')),
            ),
            if (_searchError != null) Text(_searchError!, style: TextStyle(color: theme.colorScheme.error)),
            if (_searchError == null && _found.isEmpty)
              Text(_searching ? 'Searching… plug in the adapter and turn the ignition on.' : 'Nothing found.',
                  style: TextStyle(color: outline)),
            for (final d in _found) _tile(d),
            header('Address'),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _manual,
                  decoration: const InputDecoration(hintText: '00:1D:A5:68:98:8B', isDense: true),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: manualOk
                    ? () => Navigator.pop(
                          context,
                          ClassicDevice(address: _manual.text.trim().toUpperCase(), name: '', paired: false),
                        )
                    : null,
                child: const Text('Use'),
              ),
            ]),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
