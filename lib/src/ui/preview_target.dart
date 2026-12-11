import '../models/file_node.dart';
import '../models/large_file.dart';
import '../paths.dart';

/// The file or package a Preview command should open.
///
/// A plain folder is left out. Showing it in the file manager is the clearer
/// action, and a Preview button on every folder crowds the bar.
String? previewTarget({
  required bool listing,
  LargeFile? listed,
  FileNode? displayed,
}) {
  if (listing && listed != null && !isDiskRoot(listed.path)) {
    return listed.path;
  }
  final node = displayed;
  if (node == null || node.synthetic) return null;
  if (node.isDirectory && !node.grouped) return null;
  final path = actionablePath(node);
  if (isDiskRoot(path)) return null;
  return path;
}
