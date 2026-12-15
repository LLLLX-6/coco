import 'package:sembast_web/sembast_web.dart';

Future<Database> openMobileDatabase() =>
    databaseFactoryWeb.openDatabase('coco_mobile_v1.db');
