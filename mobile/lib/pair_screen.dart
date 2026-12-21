// Agregar PC: scan the QR that ClaudeMaxxing shows in Celular and pair with that PC.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'api.dart';
import 'strings.dart';
import 'ui.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key});

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _name = TextEditingController(text: S.defaultDeviceName);
  final _scanner = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    _scanner.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
    if (raw == null) return;
    final info = PairInfo.parse(raw);
    if (info == null) {
      setState(() => _error = S.notAQr);
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final name = _name.text.trim().isEmpty ? S.defaultDeviceName : _name.text.trim();
      final pc = await pair(info, name);
      await HapticFeedback.mediumImpact();
      if (mounted) Navigator.of(context).pop(pc);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.status == 401 ? S.codeRefused : S.unreachable(e.message);
      });
    }
  }

  Widget _cover(String text, {required Widget icon, Widget? action}) => ColoredBox(
        color: Colors.black87,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            icon,
            const SizedBox(height: 14),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35)),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 16), child: action),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(S.addPc)),
      body: ListView(padding: EdgeInsets.only(top: 8, bottom: MediaQuery.paddingOf(context).bottom + 16), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(fit: StackFit.expand, children: [
                MobileScanner(
                  controller: _scanner,
                  onDetect: _onDetect,
                  errorBuilder: (context, error, _) => _cover(
                    error.errorCode == MobileScannerErrorCode.permissionDenied ? S.cameraDenied : S.cameraFailed,
                    icon: const Icon(Icons.no_photography_outlined, color: Colors.white, size: 40),
                    action: FilledButton(onPressed: () => _scanner.start(), child: Text(S.retry)),
                  ),
                ),
                if (_busy) _cover(S.pairing, icon: const CircularProgressIndicator()),
              ]),
            ),
          ),
        ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 14),
            child: Semantics(liveRegion: true, child: Text(_error, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error))),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 24),
          child: Column(children: [
            Text(S.scanTitle, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(S.scanHelp, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
          ]),
        ),
        Group(footer: S.deviceNameHelp, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(controller: _name, decoration: InputDecoration(labelText: S.deviceName, border: InputBorder.none)),
          ),
        ]),
      ]),
    );
  }
}
