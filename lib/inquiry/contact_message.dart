import 'dart:math';

const contactSupportEmail = 'setkeep.app@gmail.com';

String createContactCaseId() {
  // Eight unambiguous characters carry 40 bits without exposing metadata.
  const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  final random = Random.secure();
  return List.generate(
    8,
    (_) => alphabet[random.nextInt(alphabet.length)],
  ).join();
}

Uri contactMailUri({required String subject, required String body}) => Uri(
  scheme: 'mailto',
  path: contactSupportEmail,
  // mailto requires percent-encoded spaces, rather than queryParameters' '+'.
  query:
      'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
);
