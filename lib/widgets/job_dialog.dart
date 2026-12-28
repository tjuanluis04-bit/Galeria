import 'package:flutter/material.dart';
import '../services/file_job.dart';

/// Ejecuta [task] y, si tarda, muestra el progreso con botón para cancelar.
Future<T> runWithProgress<T>(
    BuildContext context, String title, FileJob job, Future<T> Function() task) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var finished = false;
  final future = task().whenComplete(() => finished = true);
  await Future.any<void>(
      [future.then<void>((_) {}), Future<void>.delayed(const Duration(milliseconds: 250))]);
  Route<void>? route;
  if (!finished && context.mounted) {
    route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: ListenableBuilder(
          listenable: job,
          builder: (_, __) => AlertDialog(
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: job.value),
                const SizedBox(height: 12),
                Text(job.label, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
            actions: [
              TextButton(
                onPressed: job.cancelled ? null : job.cancel,
                child: Text(job.cancelled ? 'Cancelando…' : 'Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
    navigator.push(route);
  }
  try {
    return await future;
  } finally {
    if (route != null && route.isActive) navigator.removeRoute(route);
  }
}
