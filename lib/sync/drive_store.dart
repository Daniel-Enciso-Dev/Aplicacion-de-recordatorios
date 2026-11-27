import 'dart:async';
import 'dart:convert';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

/// Un archivo de la carpeta oculta de la app en Drive.
class RemoteFile {
  const RemoteFile({required this.id, required this.name, required this.modifiedTime});
  final String id;
  final String name;
  final DateTime modifiedTime;
}

/// Acceso mínimo a Drive que necesita la sincronización. Es una interfaz para
/// poder probar la sincronización sin internet.
abstract class RemoteStore {
  Future<List<RemoteFile>> list();
  Future<String> download(String id);

  /// Crea o reemplaza el archivo con ese nombre.
  Future<void> upload(String name, String content, {String? existingId});

  /// Lee un archivo compartido por nombre (por ejemplo `calendar.json`), o null.
  Future<String?> readNamed(String name);

  /// Crea o reemplaza un archivo compartido por nombre.
  Future<void> writeNamed(String name, String content);
}

/// Implementación real sobre la carpeta `appDataFolder` de Google Drive.
class DriveStore implements RemoteStore {
  DriveStore(http.Client client) : _api = drive.DriveApi(client);

  final drive.DriveApi _api;

  @override
  Future<List<RemoteFile>> list() async {
    final result = <RemoteFile>[];
    String? page;
    do {
      final res = await _api.files.list(
        spaces: 'appDataFolder',
        q: "name contains 'device-' and trashed = false",
        $fields: 'nextPageToken, files(id, name, modifiedTime)',
        pageSize: 100,
        pageToken: page,
      );
      for (final f in res.files ?? const <drive.File>[]) {
        if (f.id == null || f.name == null) continue;
        result.add(RemoteFile(id: f.id!, name: f.name!, modifiedTime: f.modifiedTime ?? DateTime(2000)));
      }
      page = res.nextPageToken;
    } while (page != null);
    return result;
  }

  Future<String?> _idOf(String name) async {
    final res = await _api.files.list(
      spaces: 'appDataFolder',
      q: "name = '$name' and trashed = false",
      $fields: 'files(id)',
      pageSize: 1,
    );
    final files = res.files ?? const <drive.File>[];
    return files.isEmpty ? null : files.first.id;
  }

  @override
  Future<String?> readNamed(String name) async {
    final id = await _idOf(name);
    return id == null ? null : download(id);
  }

  @override
  Future<void> writeNamed(String name, String content) async => upload(name, content, existingId: await _idOf(name));

  @override
  Future<String> download(String id) async {
    final media = await _api.files.get(id, downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    return utf8.decode(await media.stream.expand((chunk) => chunk).toList());
  }

  @override
  Future<void> upload(String name, String content, {String? existingId}) async {
    final bytes = utf8.encode(content);
    final media = drive.Media(Stream.value(bytes), bytes.length, contentType: 'application/json');
    if (existingId != null) {
      await _api.files.update(drive.File(), existingId, uploadMedia: media);
    } else {
      await _api.files.create(
        drive.File(name: name, parents: ['appDataFolder'], mimeType: 'application/json'),
        uploadMedia: media,
      );
    }
  }
}
