import 'package:creative_scan/features/image_enhancement/domain/enhancement_options.dart';

/// Editable page entry inside the Multi-Page Document Editor.
class EditorPageItem {
  const EditorPageItem({
    required this.id,
    required this.label,
    required this.originalPath,
    this.rotationDegrees = 0,
    this.flipHorizontal = false,
    this.filter = EnhancementFilter.original,
  });

  final String id;
  final String label;
  final String originalPath;
  final int rotationDegrees;
  final bool flipHorizontal;
  final EnhancementFilter filter;

  EditorPageItem copyWith({
    String? id,
    String? label,
    String? originalPath,
    int? rotationDegrees,
    bool? flipHorizontal,
    EnhancementFilter? filter,
  }) {
    return EditorPageItem(
      id: id ?? this.id,
      label: label ?? this.label,
      originalPath: originalPath ?? this.originalPath,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      filter: filter ?? this.filter,
    );
  }
}

/// Snapshot of a multi-page document session supporting Undo/Redo, Split & Merge.
class DocumentEditorSnapshot {
  const DocumentEditorSnapshot({
    required this.title,
    required this.pages,
    this.isDraft = true,
  });

  final String title;
  final List<EditorPageItem> pages;
  final bool isDraft;
}

/// Bounded Undo/Redo controller for multi-page document editing.
class DocumentEditorHistory {
  DocumentEditorHistory(DocumentEditorSnapshot initial, {this.maxHistory = 25})
    : _current = initial;

  final int maxHistory;
  DocumentEditorSnapshot _current;
  final List<DocumentEditorSnapshot> _undoStack = <DocumentEditorSnapshot>[];
  final List<DocumentEditorSnapshot> _redoStack = <DocumentEditorSnapshot>[];

  DocumentEditorSnapshot get current => _current;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  void _commit(DocumentEditorSnapshot next) {
    _undoStack.add(_current);
    if (_undoStack.length > maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _current = next;
  }

  void rename(String title) {
    _commit(
      DocumentEditorSnapshot(
        title: title,
        pages: List<EditorPageItem>.of(_current.pages),
        isDraft: _current.isDraft,
      ),
    );
  }

  void addPage(EditorPageItem page) {
    _commit(
      DocumentEditorSnapshot(
        title: _current.title,
        pages: [..._current.pages, page],
      ),
    );
  }

  void deletePage(String pageId) {
    _commit(
      DocumentEditorSnapshot(
        title: _current.title,
        pages: _current.pages.where((p) => p.id != pageId).toList(),
      ),
    );
  }

  void duplicatePage(String pageId, String newId) {
    final index = _current.pages.indexWhere((p) => p.id == pageId);
    if (index == -1) return;
    final copy = _current.pages[index].copyWith(id: newId);
    final updated = List<EditorPageItem>.of(_current.pages)
      ..insert(index + 1, copy);
    _commit(DocumentEditorSnapshot(title: _current.title, pages: updated));
  }

  void reorder(int oldIndex, int newIndex) {
    final updated = List<EditorPageItem>.of(_current.pages);
    if (oldIndex < 0 || oldIndex >= updated.length) return;
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    final item = updated.removeAt(oldIndex);
    updated.insert(target.clamp(0, updated.length), item);
    _commit(DocumentEditorSnapshot(title: _current.title, pages: updated));
  }

  void rotatePage(String pageId, int deltaDegrees) {
    final updated = _current.pages.map((p) {
      if (p.id != pageId) return p;
      final next = ((p.rotationDegrees + deltaDegrees) % 360 + 360) % 360;
      return p.copyWith(rotationDegrees: next);
    }).toList();
    _commit(DocumentEditorSnapshot(title: _current.title, pages: updated));
  }

  void setPageFilter(String pageId, EnhancementFilter filter) {
    final updated = _current.pages.map((p) {
      if (p.id != pageId) return p;
      return p.copyWith(filter: filter);
    }).toList();
    _commit(DocumentEditorSnapshot(title: _current.title, pages: updated));
  }

  /// Splits the document at [splitIndex] (exclusive) into two page lists.
  (List<EditorPageItem>, List<EditorPageItem>) splitAt(int splitIndex) {
    final clamped = splitIndex.clamp(1, _current.pages.length);
    return (
      _current.pages.sublist(0, clamped),
      _current.pages.sublist(clamped),
    );
  }

  /// Merges pages from another document onto the end of this document.
  void mergePages(List<EditorPageItem> incoming) {
    _commit(
      DocumentEditorSnapshot(
        title: _current.title,
        pages: [..._current.pages, ...incoming],
      ),
    );
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    _redoStack.add(_current);
    _current = _undoStack.removeLast();
    return true;
  }

  bool redo() {
    if (_redoStack.isEmpty) return false;
    _undoStack.add(_current);
    _current = _redoStack.removeLast();
    return true;
  }
}
