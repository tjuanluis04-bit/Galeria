import 'dart:io';
import 'package:flutter/material.dart';
import '../main.dart' show rootStoragePath;
import '../services/storage_roots.dart';
import '../utils/file_utils.dart';

/// Navegador de carpetas con casillero: se puede entrar a las subcarpetas
/// para elegir cualquier nivel, y cada carpeta tiene su propio check
/// independiente de si entrás a mirar adentro o no.
class GroupFolderPickerScreen extends StatefulWidget {
  final Set<String> initialSelected;
  const GroupFolderPickerScreen({super.key, required this.initialSelected});

  @override
  State<GroupFolderPickerScreen> createState() => _GroupFolderPickerScreenState();
}

class _GroupFolderPickerScreenState extends State<GroupFolderPickerScreen> {
  late Set<String> _selected;
  // Arranca con el almacenamiento interno ya cargado, sin esperar nada
  // asíncrono: así la pantalla nunca se ve en blanco mientras se detecta
  // si hay tarjeta SD (eso llega un instante después, si corresponde).
  List<StorageRoot> _roots = const [
    StorageRoot(label: 'Almacenamiento interno', path: rootStoragePath),
  ];
  String? _current;
  List<Directory> _folders = [];
  bool _loading = true;
  final List<String> _stack = [];

  @override
  void initState() {
    super.initState();
    _selected = Set.of(widget.initialSelected);
    _init();
  }

  Future<void> _init() async {
    try {
      // Límite de tiempo por las dudas: en algún dispositivo la detección de
      // la tarjeta SD podría demorarse más de la cuenta; así nunca se queda
      // esperando para siempre.
      final detected = await StorageRoots.detect().timeout(
        const Duration(seconds: 4),
        onTimeout: () => _roots,
      );
      if (!mounted) return;
      setState(() => _roots = detected);
    } catch (_) {
      // Si algo falla, se queda con el almacenamiento interno que ya se
      // mostraba desde el principio.
    }
  }

  Future<void> _open(String path) async {
    setState(() {
      _current = path;
      _loading = true;
    });
    try {
      final entities = await Directory(path).list().toList();
      final folders = entities
          .whereType<Directory>()
          .where((d) => !folderName(d.path).startsWith('.'))
          .toList()
        ..sort((a, b) => folderName(a.path).toLowerCase().compareTo(folderName(b.path).toLowerCase()));
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _folders = [];
        _loading = false;
      });
    }
  }

  void _enter(String path) {
    if (_current != null) _stack.add(_current!);
    _open(path);
  }

  bool _goBack() {
    if (_stack.isEmpty) {
      setState(() {
        _current = null;
        _folders = [];
      });
      return true;
    }
    _open(_stack.removeLast());
    return true;
  }

  void _toggle(String path) {
    setState(() {
      if (_selected.contains(path)) {
        _selected.remove(path);
      } else {
        _selected.add(path);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _current == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_current == null ? 'Elegir carpetas' : folderName(_current!)),
          leading: _current == null
              ? null
              : IconButton(icon: const Icon(Icons.arrow_back), onPressed: _goBack),
        ),
        body: _current == null ? _buildRoots() : _buildFolderList(),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Text('${_selected.length} seleccionada(s)'),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.pop(context, _selected),
                  child: const Text('Guardar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRoots() {
    if (_roots.isEmpty) {
      return const Center(child: Text('No se encontró almacenamiento accesible.'));
    }
    return ListView(
      children: [
        for (final root in _roots)
          ListTile(
            leading: Icon(root.path == rootStoragePath ? Icons.smartphone : Icons.sd_card),
            title: Text(root.label),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _enter(root.path),
          ),
      ],
    );
  }

  Widget _buildFolderList() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_folders.isEmpty) return const Center(child: Text('Sin subcarpetas aquí'));
    return ListView.builder(
      itemCount: _folders.length,
      itemBuilder: (ctx, i) {
        final dir = _folders[i];
        final checked = _selected.contains(dir.path);
        return ListTile(
          leading: Checkbox(value: checked, onChanged: (_) => _toggle(dir.path)),
          title: Text(folderName(dir.path)),
          trailing: IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Ver subcarpetas',
            onPressed: () => _enter(dir.path),
          ),
          onTap: () => _toggle(dir.path),
        );
      },
    );
  }
}
