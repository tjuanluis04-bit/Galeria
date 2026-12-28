// ignore_for_file: invalid_use_of_protected_member
part of '../gallery_screen.dart';

const double _edgeMaxSpeed = 16; // píxeles por "tick" (~60 veces/seg)

// Si el dedo se acerca al borde superior o inferior de la lista mientras se
// está seleccionando por arrastre, la desplaza sola en esa dirección hasta
// que el dedo se aleje del borde o se suelte.
const double _edgeZone = 90;

extension _GallerySelection on _GalleryScreenState {
  // ---------- Selección ----------

  void _toggleSelectFile(String path) {
    setState(() {
      if (_selectedFiles.contains(path)) {
        _selectedFiles.remove(path);
      } else {
        _selectedFiles.add(path);
      }
    });
  }

  void _toggleSelectFolder(String path) {
    setState(() {
      if (_selectedFolders.contains(path)) {
        _selectedFolders.remove(path);
      } else {
        _selectedFolders.add(path);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedFiles
        ..clear()
        ..addAll(_filteredMedia.map((f) => f.path));
      _selectedFolders
        ..clear()
        ..addAll(_folders.map((d) => d.path));
    });
  }

  void _clearSelection() => setState(() {
        _selectedFiles.clear();
        _selectedFolders.clear();
      });

  void _onPointerDown(PointerDownEvent event) {
    _pointerDownPos = event.position;
    _longPressTimer?.cancel();
    _longPressTimer = Timer(kLongPressTimeout, () {
      final pos = _pointerDownPos;
      if (pos == null) return;
      _startDragSelect(pos);
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    _lastPointerPos = event.position;
    if (_dragSelecting) {
      _updateDragSelect(event.position);
      _updateEdgeAutoScroll(event.position);
      return;
    }
    final start = _pointerDownPos;
    if (start != null && (event.position - start).distance > kTouchSlop) {
      // Se movió antes de completarse el toque largo: es un scroll normal.
      _longPressTimer?.cancel();
      _pointerDownPos = null;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _longPressTimer?.cancel();
    _pointerDownPos = null;
    _stopEdgeAutoScroll();
    if (_dragSelecting) {
      setState(() => _dragSelecting = false);
      _dragSelectLastPath = null;
      // Evita que el "tap" que llega justo al soltar el dedo desmarque el
      // elemento que se acaba de seleccionar con el toque largo.
      _suppressNextTap = true;
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _longPressTimer?.cancel();
    _pointerDownPos = null;
    _stopEdgeAutoScroll();
    if (_dragSelecting) setState(() => _dragSelecting = false);
    _dragSelectLastPath = null;
  } // píxeles por "tick" (~60 veces/seg)

  void _updateEdgeAutoScroll(Offset globalPosition) {
    final box = _scrollAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) {
      _stopEdgeAutoScroll();
      return;
    }
    final local = box.globalToLocal(globalPosition);
    final height = box.size.height;
    double speed = 0;
    if (local.dy >= 0 && local.dy < _edgeZone) {
      speed = -_edgeMaxSpeed * ((_edgeZone - local.dy) / _edgeZone);
    } else if (local.dy <= height && local.dy > height - _edgeZone) {
      speed = _edgeMaxSpeed * ((local.dy - (height - _edgeZone)) / _edgeZone);
    }
    if (speed == 0) {
      _stopEdgeAutoScroll();
      return;
    }
    _edgeScrollSpeed = speed;
    _edgeScrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _tickEdgeAutoScroll());
  }

  void _tickEdgeAutoScroll() {
    if (!_dragSelecting || _edgeScrollSpeed == 0 || !_scrollController.hasClients) {
      _stopEdgeAutoScroll();
      return;
    }
    final position = _scrollController.position;
    final target =
        (position.pixels + _edgeScrollSpeed).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target == position.pixels) return; // ya llegó al principio/final de la lista
    _scrollController.jumpTo(target);
    // Con la lista ya movida, el dedo (quieto en la pantalla) ahora "toca"
    // una miniatura distinta: se revisa de nuevo para seguir marcando.
    final lastPos = _lastPointerPos;
    if (lastPos != null) _updateDragSelect(lastPos);
  }

  void _stopEdgeAutoScroll() {
    _edgeScrollTimer?.cancel();
    _edgeScrollTimer = null;
    _edgeScrollSpeed = 0;
  }

  void _startDragSelect(Offset globalPosition) {
    final hit = _tileAt(globalPosition);
    if (hit == null) return;
    final (path, isFolder) = hit;
    _dragSelectLastPath = path;
    HapticFeedback.mediumImpact();
    setState(() {
      _dragSelecting = true;
      if (isFolder) {
        _selectedFolders.add(path);
      } else {
        _selectedFiles.add(path);
      }
    });
  }

  void _updateDragSelect(Offset globalPosition) {
    final hit = _tileAt(globalPosition);
    if (hit == null || hit.$1 == _dragSelectLastPath) return;
    final (path, isFolder) = hit;
    _dragSelectLastPath = path;
    final already = isFolder ? _selectedFolders.contains(path) : _selectedFiles.contains(path);
    if (!already) {
      HapticFeedback.selectionClick();
      setState(() {
        if (isFolder) {
          _selectedFolders.add(path);
        } else {
          _selectedFiles.add(path);
        }
      });
    }
  }
}
