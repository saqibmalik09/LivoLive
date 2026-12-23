import 'dart:convert';
import 'dart:io';

import 'package:sk_live/core/util/media_url_util.dart';

/// Rewrites Dart HTTP GETs for public media onto the Spaces CDN.
///
/// Most [CachedNetworkImage] call sites still pass the historical storage URL
/// and use the default cache manager, so this is the shared load switch.
/// KYC, signed URLs, REST, and uploads are left on their original host.
/// A missing CDN object retries the Hostinger public object once.
class MediaCdnHttp {
  MediaCdnHttp._();

  static bool _installed = false;

  static void install() {
    if (_installed) return;
    _installed = true;
    HttpOverrides.global = _MediaCdnHttpOverrides(HttpOverrides.current);
  }
}

class _MediaCdnHttpOverrides extends HttpOverrides {
  _MediaCdnHttpOverrides(this._previous);

  final HttpOverrides? _previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner =
        _previous?.createHttpClient(context) ?? super.createHttpClient(context);
    return _CdnHttpClient(inner);
  }
}

class _CdnHttpClient implements HttpClient {
  _CdnHttpClient(this._inner);

  final HttpClient _inner;

  Future<HttpClientRequest> _open(String method, Uri uri) async {
    final original = uri.toString();
    final cdn = MediaUrlUtil.cdnFetchUrl(original);
    final target = Uri.parse(cdn);
    final request = await _inner.openUrl(method, target);
    if (cdn == original) return request;
    final fallback = MediaUrlUtil.storageOriginUrl(original);
    if (fallback == null || fallback == cdn) return request;
    return _CdnFallbackRequest(
      request,
      retry: () => _inner.openUrl(method, Uri.parse(fallback)),
    );
  }

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (method == 'GET' || method == 'HEAD') return _open(method, url);
    return _inner.openUrl(method, url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _open('GET', url);

  @override
  Future<HttpClientRequest> headUrl(Uri url) => _open('HEAD', url);

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) =>
      openUrl(method, Uri(scheme: 'http', host: host, port: port, path: path));

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      getUrl(Uri(scheme: 'http', host: host, port: port, path: path));

  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      headUrl(Uri(scheme: 'http', host: host, port: port, path: path));

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _inner.delete(host, port, path);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _inner.deleteUrl(url);

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _inner.patch(host, port, path);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _inner.patchUrl(url);

  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _inner.post(host, port, path);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => _inner.postUrl(url);

  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _inner.put(host, port, path);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => _inner.putUrl(url);

  @override
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? f,
  ) =>
      _inner.authenticate = f;

  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
        f,
  ) =>
      _inner.authenticateProxy = f;

  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) =>
      _inner.badCertificateCallback = callback;

  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )? f,
  ) =>
      _inner.connectionFactory = f;

  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;

  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;

  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) =>
      _inner.addCredentials(url, realm, credentials);

  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) =>
      _inner.addProxyCredentials(host, port, realm, credentials);

  @override
  void close({bool force = false}) => _inner.close(force: force);

  @override
  bool get autoUncompress => _inner.autoUncompress;

  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;

  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;

  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;

  @override
  Duration get idleTimeout => _inner.idleTimeout;

  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;

  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;

  @override
  set maxConnectionsPerHost(int? value) => _inner.maxConnectionsPerHost = value;

  @override
  String? get userAgent => _inner.userAgent;

  @override
  set userAgent(String? value) => _inner.userAgent = value;
}

class _CdnFallbackRequest implements HttpClientRequest {
  _CdnFallbackRequest(this._inner, {required this.retry});

  final HttpClientRequest _inner;
  final Future<HttpClientRequest> Function() retry;

  Future<HttpClientResponse> _closeWithFallback() async {
    final response = await _inner.close();
    if (response.statusCode != HttpStatus.notFound &&
        response.statusCode != HttpStatus.forbidden) {
      return response;
    }
    await response.drain<void>();
    final retryRequest = await retry();
    return retryRequest.close();
  }

  @override
  Future<HttpClientResponse> close() => _closeWithFallback();

  @override
  Future<HttpClientResponse> get done => _closeWithFallback();

  @override
  HttpHeaders get headers => _inner.headers;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) =>
      _inner.abort(exception, stackTrace);

  @override
  void add(List<int> data) => _inner.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);

  @override
  Future addStream(Stream<List<int>> stream) => _inner.addStream(stream);

  @override
  Future flush() => _inner.flush();

  @override
  void write(Object? object) => _inner.write(object);

  @override
  void writeAll(Iterable objects, [String separator = '']) =>
      _inner.writeAll(objects, separator);

  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);

  @override
  void writeln([Object? object = '']) => _inner.writeln(object);

  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;

  @override
  bool get bufferOutput => _inner.bufferOutput;

  @override
  int get contentLength => _inner.contentLength;

  @override
  set contentLength(int value) => _inner.contentLength = value;

  @override
  Encoding get encoding => _inner.encoding;

  @override
  set encoding(Encoding value) => _inner.encoding = value;

  @override
  bool get followRedirects => _inner.followRedirects;

  @override
  set followRedirects(bool value) => _inner.followRedirects = value;

  @override
  int get maxRedirects => _inner.maxRedirects;

  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;

  @override
  bool get persistentConnection => _inner.persistentConnection;

  @override
  set persistentConnection(bool value) => _inner.persistentConnection = value;

  @override
  String get method => _inner.method;

  @override
  Uri get uri => _inner.uri;

  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;

  @override
  List<Cookie> get cookies => _inner.cookies;
}
