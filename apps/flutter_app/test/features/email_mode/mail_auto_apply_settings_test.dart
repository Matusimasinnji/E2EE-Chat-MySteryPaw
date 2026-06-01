import 'package:flutter_app/features/email_mode/data/mail_auto_apply_settings.dart';
import 'package:flutter_app/features/email_mode/data/mail_trust_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('local-dev-only and keyChanged never auto apply', () {
    const evaluator = MailAutoApplyPolicyEvaluator();
    const settings = MailAutoApplySettings(
      messagePolicy: MailMessageAutoApplyPolicy.trustedSenderAutoWrite,
      receiptPolicy: MailSimpleAutoApplyPolicy.trustedSenderAutoApply,
      revokePolicy: MailSimpleAutoApplyPolicy.trustedSenderAutoApply,
      resendRequestPolicy: MailSimpleAutoApplyPolicy.trustedSenderAutoApply,
      attachmentPolicy: MailAttachmentAutoApplyPolicy.trustedSenderAutoWrite,
    );

    final localDev = evaluator.canAutoApplyMessage(
      settings,
      const MailTrustResult(
        state: MailTrustState.localDevOnly,
        label: 'local',
      ),
    );
    final keyChanged = evaluator.canAutoApplyMessage(
      settings,
      const MailTrustResult(
        state: MailTrustState.keyChanged,
        label: 'changed',
      ),
    );

    expect(localDev.allowed, isFalse);
    expect(keyChanged.allowed, isFalse);
  });

  test('trusted sender follows policy', () {
    const evaluator = MailAutoApplyPolicyEvaluator();
    const trust = MailTrustResult(
      state: MailTrustState.trusted,
      label: 'trusted',
    );

    expect(
      evaluator
          .canAutoApplyMessage(
            const MailAutoApplySettings(),
            trust,
          )
          .allowed,
      isFalse,
    );
    expect(
      evaluator
          .canAutoApplyMessage(
            const MailAutoApplySettings(
              messagePolicy: MailMessageAutoApplyPolicy.trustedSenderAutoWrite,
            ),
            trust,
          )
          .allowed,
      isTrue,
    );
  });
}
