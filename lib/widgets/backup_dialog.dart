import 'dart:io';
import 'package:flutter/material.dart';
import '../services/backup_service.dart';

/// Menú de exportar/importar. Devuelve true si se importaron datos.
Future<bool> showBackupDialog(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  void notify(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));

  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Respaldo de datos'),
      children: [
        ListTile(
          leading: const Icon(Icons.upload_file),
          title: const Text('Exportar'),
          subtitle: const Text('Guarda favoritos, categorías y ajustes en Download'),
          onTap: () => Navigator.pop(ctx, 'export'),
        ),
        ListTile(
          leading: const Icon(Icons.file_download),
          title: const Text('Importar'),
          subtitle: const Text('Restaura un respaldo que esté en Download'),
          onTap: () => Navigator.pop(ctx, 'import'),
        ),
      ],
    ),
  );
  if (action == null) return false;
  try {
    if (action == 'export') {
      notify('Respaldo guardado en ${await BackupService.exportData()}');
      return false;
    }
    final files = await BackupService.list();
    if (!context.mounted) return false;
    if (files.isEmpty) {
      notify('No hay respaldos en Download');
      return false;
    }
    final file = await showDialog<File>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Elige un respaldo'),
        children: [
          for (final f in files)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: Text(f.path.split('/').last),
            ),
        ],
      ),
    );
    if (file == null) return false;
    await BackupService.importData(file);
    notify('Datos importados');
    return true;
  } catch (e) {
    notify('No se pudo completar: $e');
    return false;
  }
}
