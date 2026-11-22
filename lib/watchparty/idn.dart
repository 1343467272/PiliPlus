/// Minimal IDN (internationalized domain name) support.
///
/// Dart's [Uri] percent-encodes non-ASCII host characters, and the socket
/// layer then rejects the resulting host (for example
/// `livekit.%E9%98%9A...fun`). Watch-party server addresses and the LiveKit
/// URL returned by the room server may use such domains, so they are converted
/// to their ASCII/Punycode form (RFC 3492) before use.
library;

const int _base = 36;
const int _tmin = 1;
const int _tmax = 26;
const int _skew = 38;
const int _damp = 700;
const int _initialBias = 72;
const int _initialN = 128;

int _adapt(int delta, int numPoints, bool firstTime) {
  delta = firstTime ? delta ~/ _damp : delta ~/ 2;
  delta += delta ~/ numPoints;
  var k = 0;
  while (delta > ((_base - _tmin) * _tmax) ~/ 2) {
    delta ~/= (_base - _tmin);
    k += _base;
  }
  return k + (((_base - _tmin + 1) * delta) ~/ (delta + _skew));
}

int _encodeDigit(int d) => d < 26 ? d + 97 : d - 26 + 48;

String _encodeLabel(String label) {
  final codePoints = label.runes.toList();
  final output = StringBuffer();
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  final basic = <int>[];
  for (final c in codePoints) {
    if (c < 0x80) basic.add(c);
  }
  var h = basic.length;
  final b = h;
  for (final c in basic) {
    output.writeCharCode(c);
  }
  if (b > 0) output.write('-');
  while (h < codePoints.length) {
    var m = 0x7fffffff;
    for (final c in codePoints) {
      if (c >= n && c < m) m = c;
    }
    delta += (m - n) * (h + 1);
    n = m;
    for (final c in codePoints) {
      if (c < n) delta++;
      if (c == n) {
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = k <= bias ? _tmin : (k >= bias + _tmax ? _tmax : k - bias);
          if (q < t) break;
          output.writeCharCode(_encodeDigit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        output.writeCharCode(_encodeDigit(q));
        bias = _adapt(delta, h + 1, h == b);
        delta = 0;
        h++;
      }
    }
    delta++;
    n++;
  }
  return output.toString();
}

/// Converts an IDN host name to its ASCII/Punycode form.
String toAsciiHost(String host) => host
    .split('.')
    .map((label) {
      if (label.isEmpty) return label;
      for (final c in label.codeUnits) {
        if (c > 0x7f) return 'xn--${_encodeLabel(label)}';
      }
      return label;
    })
    .join('.');

/// Rewrites [url] so that a non-ASCII host is expressed in Punycode.
///
/// Returns [url] unchanged when it cannot be parsed or already has an ASCII
/// host, so it is safe to call on any server/LiveKit URL.
String normalizeUrlHost(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return url;
  String decoded;
  try {
    decoded = Uri.decodeComponent(uri.host);
  } catch (_) {
    decoded = uri.host;
  }
  final ascii = toAsciiHost(decoded);
  if (ascii == uri.host) return url;
  try {
    return uri.replace(host: ascii).toString();
  } catch (_) {
    return url;
  }
}
