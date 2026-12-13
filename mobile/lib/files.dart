// A file the PC offers (a 📎 line of Claude's in the chat, a window of Pantalla), fetched by its id from /file
// (lib\mobile.ps1): pictures and plain text shown here, anything else (PDF, Word, video...) handed to the phone's own
// apps through MainActivity. Refresh asks for it again: for a window, that is a new capture.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'logic.dart';
import 'strings.dart';

const _channel = MethodChannel('claudemaxxing/files');

void openPcFile(BuildContext context, Api api, String id, String name, String mime) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => PcFilePage(api: api, id: id, name: name, mime: mime)));
}

/// Saved in the cache (the folder MainActivity's FileProvider shares) and opened with the app the user picks.
Future<bool> openOutside(Uint8List bytes, String name, String mime) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/files');
  await dir.create(recursive: true);
  final file = File('${dir.path}/${safeFileName(name, mime)}');
  await file.writeAsBytes(bytes, flush: true);
  try {
    return await _channel.invokeMethod<bool>('open', {'path': file.path, 'mime': mime}) ?? false;
  } on PlatformException {
    return false;
  }
}

class PcFilePage extends StatefulWidget {
  const PcFilePage({super.key, required this.api, required this.id, required this.name, required this.mime});

  final Api api;
  final String id;
  final String name;
  final String mime;

  @override
  State<PcFilePage> createState() => _PcFilePageState();
}

class _PcFilePageState extends State<PcFilePage> {
  Uint8List? _bytes;
  String? _error;
  bool _loading = false;
  late final FileView _view = fileView(widget.mime);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final bytes = await widget.api.file(widget.id);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _error = null;
        _loading = false;
      });
      // A PDF or a document goes straight to the phone's viewer; this page stays to open it again.
      if (_view == FileView.external) await _outside();
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _outside() async {
    final bytes = _bytes;
    if (bytes == null) return;
    final ok = await openOutside(bytes, widget.name, widget.mime);
    if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.noAppForFile)));
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: S.refresh, onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
          IconButton(tooltip: S.openWith, onPressed: bytes == null ? null : _outside, icon: const Icon(Icons.open_in_new)),
        ],
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(4), child: LinearProgressIndicator()) : null,
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : bytes == null
              ? const SizedBox.shrink()
              : switch (_view) {
                  FileView.image => InteractiveViewer(
                      maxScale: 8,
                      child: Center(child: Image.memory(bytes, gaplessPlayback: true, errorBuilder: (_, __, ___) => Text(S.noAppForFile))),
                    ),
                  FileView.text => SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(utf8.decode(bytes, allowMalformed: true), style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                    ),
                  FileView.external => Center(
                      child: FilledButton.icon(onPressed: _outside, icon: const Icon(Icons.open_in_new), label: Text(S.openWith)),
                    ),
                },
    );
  }
}
