import 'design_file_saver_stub.dart'
    if (dart.library.html) 'design_file_saver_web.dart'
    as platform;

Future<bool> saveDesignFile(String fileName, List<int> bytes) =>
    platform.saveDesignFile(fileName, bytes);
