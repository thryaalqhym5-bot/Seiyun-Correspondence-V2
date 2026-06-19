// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

Widget buildDocxViewer(String url) {
  final viewId = 'docx-viewer-${url.hashCode}';
  
  // ignore: undefined_prefixed_name
  ui_web.platformViewRegistry.registerViewFactory(
    viewId,
    (int viewId) => html.IFrameElement()
      ..src = 'https://docs.google.com/gview?url=${Uri.encodeComponent(url)}&embedded=true'
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%',
  );
  
  return HtmlElementView(viewType: viewId);
}
