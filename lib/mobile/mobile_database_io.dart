import 'package:path_provider/path_provider.dart';
import 'package:sembast/sembast_io.dart';

Future<Database> openMobileDatabase() async {
  final support = await getApplicationSupportDirectory();
  return databaseFactoryIo.openDatabase('${support.path}/coco_mobile_v1.db');
}
