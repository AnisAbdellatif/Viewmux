/// Cookie names that mean a Google sign-in; a jar without any of them is a
/// logged-out one (the same test `YoutubeSessionService.save` applies).
const _loginCookies = {'SID', '__Secure-3PSID', 'SAPISID'};

final _row = RegExp(
  r'((?:#HttpOnly_)?\.?[A-Za-z0-9.-]*(?:google|youtube)\.com)'
  r'\t(TRUE|FALSE)\t([^\t]*)\t(TRUE|FALSE)\t(\d+)\t([^\t]*)\t(\S*)',
);

/// A clean Netscape cookie jar built from [raw], or null when it holds no
/// sign-in cookie.
///
/// Pasting a jar into a single-line field turns every newline into a space (or
/// drops it); the tabs survive. So rows are found by their seven tab-separated
/// fields rather than by line, which reads a proper file just as well. Only
/// google and youtube rows are kept. A leading-dot domain is written with the
/// include-subdomains flag set, because Python's cookie jar (yt-dlp's) refuses
/// a file where the two disagree.
String? repairNetscapeJar(String raw) {
  final rows = _row.allMatches(raw).toList();
  if (!rows.any((m) => _loginCookies.contains(m[6]))) return null;
  final out = StringBuffer('# Netscape HTTP Cookie File\n');
  for (final m in rows) {
    final domain = m[1]!;
    final subdomains = domain.replaceFirst('#HttpOnly_', '').startsWith('.')
        ? 'TRUE'
        : m[2]!;
    out.writeln([domain, subdomains, m[3], m[4], m[5], m[6], m[7]].join('\t'));
  }
  return out.toString();
}
