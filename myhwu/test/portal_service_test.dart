import 'package:flutter_test/flutter_test.dart';
import 'package:myhwu/services/portal_service.dart';

void main() {
  group('Self Service sign-in', () {
    const s = PortalService.selfService;

    test('lives on banner.hw.ac.uk (myhwu.hw.ac.uk only forwards there)', () {
      expect(Uri.parse(s.loginUrl).host, 'banner.hw.ac.uk');
      expect(s.host, 'banner.hw.ac.uk');
    });

    test('counts once back on Banner after the Microsoft page', () {
      final after = Uri.parse('https://banner.hw.ac.uk/StudentSelfService/ssb/studentProfile');
      expect(s.isSignedInUrl(after, passedLogin: true), isTrue);
    });

    test('not before signing in, and not on other sites', () {
      final start = Uri.parse('https://banner.hw.ac.uk/ssomanager/c/SSB');
      expect(s.isSignedInUrl(start, passedLogin: false), isFalse);
      expect(s.isSignedInUrl(Uri.parse('https://myhwu.hw.ac.uk/'), passedLogin: true), isFalse);
      expect(s.isSignedInUrl(Uri.parse('https://login.microsoftonline.com/x'), passedLogin: true), isFalse);
    });
  });
}
