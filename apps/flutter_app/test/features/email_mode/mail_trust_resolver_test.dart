import 'package:flutter_app/features/email_mode/data/mail_trust_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('local dev resolver reports localDevOnly and untrusted states',
      () async {
    const resolver = LocalDevMailTrustResolver();

    final key = await resolver.resolveConversationMailKey(
      conversationId: 'conv_1',
      keyVersion: 1,
    );
    final sender = await resolver.verifySenderTrust(
      senderUserId: 'peer',
      senderDeviceId: 'device',
      identityPublicKey: 'ed25519:test',
    );
    final rotated = await resolver.rotateMailKey(conversationId: 'conv_1');

    expect(key.state, MailTrustState.localDevOnly);
    expect(sender.state, MailTrustState.untrusted);
    expect(rotated.state, MailTrustState.keyChanged);
  });
}
