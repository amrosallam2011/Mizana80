import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/ledger.dart';
import '../../core/strings.dart';

class ReceiptsSheet extends StatefulWidget {
  const ReceiptsSheet(this.repo, this.txnId, {super.key});
  final LedgerRepository repo;
  final String txnId;
  @override
  State<ReceiptsSheet> createState() => _ReceiptsSheetState();
}

class _ReceiptsSheetState extends State<ReceiptsSheet> {
  late Future<List<Map<String, dynamic>>> _items =
      widget.repo.attachments(widget.txnId);
  bool _busy = false;

  void _reload() =>
      setState(() => _items = widget.repo.attachments(widget.txnId));

  void _failed() => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.tr('failed'))));

  Future<void> _add(ImageSource source) async {
    try {
      final photo = await ImagePicker()
          .pickImage(source: source, maxWidth: 1600, imageQuality: 80);
      if (photo == null) return;
      setState(() => _busy = true);
      await widget.repo.addAttachment(widget.txnId, await photo.readAsBytes());
    } catch (_) {
      if (mounted) _failed();
    }
    if (mounted) {
      setState(() => _busy = false);
      _reload();
    }
  }

  Future<void> _view(Map<String, dynamic> a) async {
    final String url;
    try {
      url = await widget.repo.attachmentUrl(a['path']);
    } catch (_) {
      if (mounted) _failed();
      return;
    }
    if (!mounted) return;
    final remove = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: InteractiveViewer(child: Image.network(url))),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(c.tr('close'))),
            TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(c.tr('delete'))),
          ]),
        ]),
      ),
    );
    if (remove != true) return;
    try {
      await widget.repo.deleteAttachment(a);
    } catch (_) {
      if (mounted) _failed();
    }
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
          Row(spacing: 8, children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(context.tr('camera')),
              onPressed: _busy ? null : () => _add(ImageSource.camera),
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.photo_library_outlined),
              label: Text(context.tr('gallery')),
              onPressed: _busy ? null : () => _add(ImageSource.gallery),
            ),
          ]),
          if (_busy) const LinearProgressIndicator(),
          FutureBuilder(
            future: _items,
            builder: (context, snap) {
              if (snap.hasError) return Text(context.tr('failed'));
              if (!snap.hasData) return const LinearProgressIndicator();
              if (snap.data!.isEmpty) return Text(context.tr('noReceipts'));
              return Wrap(spacing: 8, runSpacing: 8, children: [
                for (final a in snap.data!)
                  InkWell(
                    onTap: () => _view(a),
                    child: SizedBox(
                      width: 88,
                      height: 88,
                      child: FutureBuilder(
                        future: widget.repo.attachmentUrl(a['path']),
                        builder: (_, url) => url.hasData
                            ? Image.network(url.data!, fit: BoxFit.cover)
                            : const ColoredBox(color: Colors.black12),
                      ),
                    ),
                  ),
              ]);
            },
          ),
        ]),
      );
}
