import '../../core/navigation/refresh_navigation.dart';

/// One authorized first-page GET, owned by a single screen load. The saved ID
/// is only a request hint. Rows must also match a freshly listed version.
final class DatasetPreviewRead {
  DatasetPreviewRead._(this.id, this.scope, this.workspace, this._result);

  final String id;
  final String scope;
  final String workspace;
  final Future<({Object? page, Object? error})> _result;

  static DatasetPreviewRead? start({
    required String? id,
    required String? scope,
    required String workspace,
    required bool canViewOriginal,
    required Future<dynamic> Function(String) fetch,
  }) {
    if (!canViewOriginal || scope == null || scope.isEmpty || workspace.isEmpty ||
        id == null || !RefreshNavigation.isValidValue('dataset_selection', id)) {
      return null;
    }
    // A failed catalogue or navigation away can leave this read unconsumed.
    // Attach the error handler before waiting for either of the other requests.
    Future<({Object? page, Object? error})> capture(String key) async {
      try {
        return (page: await fetch(key), error: null);
      } catch (error) {
        return (page: null, error: error);
      }
    }
    return DatasetPreviewRead._(id, scope, workspace, capture(id));
  }

  /// Return null only when a different selection or version needs a fresh GET.
  /// A denied read is never retried here.
  Future<Map?> pageFor({
    required String datasetId,
    required String? currentVersion,
    required bool Function() stillAuthorized,
  }) async {
    if (datasetId != id || currentVersion == null || currentVersion.isEmpty) {
      return null;
    }
    final result = await _result;
    if (!stillAuthorized()) throw StateError('Dataset selection changed.');
    final error = result.error;
    if (error != null) throw error;
    final page = result.page;
    if (page is! Map || page['dataset_id'] != id || page['offset'] != 0 ||
        page['rows'] is! List || page['version_id'] == null) {
      throw StateError('Invalid dataset preview. Please reopen the dataset.');
    }
    return page['version_id'].toString() == currentVersion ? page : null;
  }
}
