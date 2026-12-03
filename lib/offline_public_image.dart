import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class OfflinePublicImage extends StatefulWidget {
  final String url;
  final double? width, height;
  final BoxFit? fit;
  final ImageErrorWidgetBuilder? errorBuilder;
  const OfflinePublicImage(this.url, {super.key, this.width, this.height, this.fit, this.errorBuilder});
  @override
  State<OfflinePublicImage> createState() => _OfflinePublicImageState();
}
class _OfflinePublicImageState extends State<OfflinePublicImage> {
  late Future<File> image;
  @override
  void initState() { super.initState(); image = _load(); }
  @override
  void didUpdateWidget(covariant OfflinePublicImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) image = _load();
  }
  Future<File> _load() async {
    final uri = Uri.parse(widget.url);
    if (uri.scheme != 'https' || !['aytamaliraq.com', 'www.aytamaliraq.com'].contains(uri.host)) {
      throw StateError('Not a public site image');
    }
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/public_image_cache');
    await dir.create(recursive: true);
    final key = base64Url.encode(utf8.encode(uri.toString()));
    if (key.length > 220) throw StateError('Image URL too long');
    final file = File('${dir.path}/$key');
    if (await file.exists()) return file;
    final response = await http.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200 || !(response.headers['content-type'] ?? '').startsWith('image/') ||
        response.bodyBytes.length > 5 * 1024 * 1024) throw StateError('Image unavailable');
    final temp = await dir.createTemp('download_');
    try {
      final part = File('${temp.path}/image');
      await part.writeAsBytes(response.bodyBytes, flush: true);
      await part.rename(file.path);
    } finally { await temp.delete(recursive: true); }
    return file;
  }
  @override
  Widget build(BuildContext context) => FutureBuilder<File>(
    future: image,
    builder: (context, snapshot) {
      if (snapshot.hasData) return Image.file(snapshot.data!, width: widget.width, height: widget.height,
        fit: widget.fit, errorBuilder: widget.errorBuilder);
      if (snapshot.hasError) return Image.network(widget.url, width: widget.width, height: widget.height,
        fit: widget.fit, errorBuilder: widget.errorBuilder);
      return SizedBox(width: widget.width, height: widget.height, child: const Center(child: Icon(Icons.image_outlined)));
    },
  );
}
