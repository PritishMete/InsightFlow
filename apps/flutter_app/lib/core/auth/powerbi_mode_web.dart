import 'package:web/web.dart' as web;
import '../config/backend_origin.dart';

const _site = 'https://insightflow-3e8.pages.dev';
final powerBiReport =
    !insightFlowStagingBuild &&
    web.window.origin == 'null' &&
    web.window.top != web.window &&
    {
      '$_site/powerbi',
      '$_site/powerbi.html',
    }.contains(web.window.location.href);
final powerBiConnect =
    !insightFlowStagingBuild &&
    web.window.origin == _site &&
    web.window.top == web.window &&
    Uri.base.path == '/' &&
    Uri.base.queryParameters['powerbi'] == 'connect';
